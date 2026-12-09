import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_show_when_locked/flutter_show_when_locked.dart';
import 'package:relyapp/services/checkin_notification_service.dart';
import 'package:relyapp/services/emergency_service.dart';
import 'package:relyapp/services/history_service.dart';
import 'package:relyapp/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

enum CheckInPhase { idle, active, gracePeriod, escalated }

/// Singleton state manager and persistence service for Check-In Safety Timers.
/// Survives tab switches and automatically escalates if the user fails to confirm safety.
class CheckInService extends ChangeNotifier {
  CheckInService._internal();
  static final CheckInService instance = CheckInService._internal();

  static const _kActiveCheckInKey = 'rely_active_checkin';
  static const int graceDurationSeconds = 15;

  final HistoryService _historyService = HistoryService();
  final CheckInNotificationService _notifications =
      CheckInNotificationService.instance;

  Timer? _ticker;
  CheckInPhase _phase = CheckInPhase.idle;
  String? _activeId;
  String _note = '';
  int _totalSeconds = 0;
  int _remainingSeconds = 0;
  int _graceRemainingSeconds = 0;
  DateTime? _expiresAt;
  bool _lockScreenEngaged = false;
  EmergencyDispatchResult? _lastEscalationResult;

  /// Registered by the root Home shell to show the escalation SOS flow.
  VoidCallback? onEscalationTriggered;

  CheckInPhase get phase => _phase;
  bool get isActive => _phase == CheckInPhase.active;
  bool get isInGracePeriod => _phase == CheckInPhase.gracePeriod;
  bool get hasRunningSession =>
      _phase == CheckInPhase.active || _phase == CheckInPhase.gracePeriod;
  String get note => _note;
  int get totalSeconds => _totalSeconds;
  int get remainingSeconds => _remainingSeconds;
  int get graceRemainingSeconds => _graceRemainingSeconds;
  DateTime? get expiresAt => _expiresAt;

  /// Result of the most recent automatic escalation, so the Home shell can
  /// display the Emergency screen without dispatching the alert a second time.
  EmergencyDispatchResult? get lastEscalationResult => _lastEscalationResult;

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Restores any active timer saved locally or in Supabase.
  Future<void> restoreActiveTimer() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kActiveCheckInKey);
      if (raw != null && raw.isNotEmpty) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final expiresAt = DateTime.tryParse(
          (map['expires_at'] ?? '').toString(),
        );
        if (expiresAt != null) {
          final diff = expiresAt.difference(DateTime.now()).inSeconds;
          if (diff > -graceDurationSeconds) {
            _activeId = map['id']?.toString();
            _note = (map['note'] ?? '').toString();
            _totalSeconds = (map['duration'] as num?)?.toInt() ?? 300;
            _expiresAt = expiresAt;
            if (diff > 0) {
              _phase = CheckInPhase.active;
              _remainingSeconds = diff;
            } else {
              _phase = CheckInPhase.gracePeriod;
              _remainingSeconds = 0;
              _graceRemainingSeconds = graceDurationSeconds + diff;
            }
            _startTicker();
            notifyListeners();
            return;
          }
        }
      }
    } catch (_) {}
  }

  /// Starts a check-in timer with [duration] in seconds and an optional [note].
  Future<Map<String, dynamic>> startTimer({
    required int duration,
    required String note,
  }) async {
    if (duration <= 0) {
      throw Exception('Timer duration must be greater than 0 seconds');
    }

    final trimmedNote = note.trim();
    final now = DateTime.now();
    final expiresAt = now.add(Duration(seconds: duration));
    String recordId = 'local_${now.millisecondsSinceEpoch}';

    final client = _client;
    final user = client?.auth.currentUser;
    if (client != null && user != null) {
      try {
        final result = await client
            .from('check_ins')
            .insert({
              'user_id': user.id,
              'note': trimmedNote,
              'start_time': now.toUtc().toIso8601String(),
              'duration': duration,
              'status': 'active',
              'expires_at': expiresAt.toUtc().toIso8601String(),
            })
            .select()
            .single();
        recordId = (result['id'] ?? recordId).toString();
      } catch (_) {
        // Allow local timer execution even if network/RLS fails transiently.
      }
    }

    _activeId = recordId;
    _note = trimmedNote;
    _totalSeconds = duration;
    _remainingSeconds = duration;
    _graceRemainingSeconds = graceDurationSeconds;
    _expiresAt = expiresAt;
    _phase = CheckInPhase.active;
    _lastEscalationResult = null;
    await _notifications.cancelAll();

    await _saveLocalState();
    await _historyService.recordLocal(
      category: 'check_in',
      title: trimmedNote.isEmpty
          ? 'Check-In Started ($duration s)'
          : 'Check-In: $trimmedNote',
      subtitle: 'Timer set for ${_formatDuration(duration)}',
      status: 'active',
    );

    _startTicker();
    unawaited(
      _notifications.showOngoing(remainingSeconds: duration, isGrace: false),
    );
    notifyListeners();

    return {
      'id': recordId,
      'note': trimmedNote,
      'duration': duration,
      'status': 'active',
      'expires_at': expiresAt.toIso8601String(),
    };
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _syncWithClock(),
    );
    // Recompute immediately so a restored timer is accurate before the first
    // one-second tick, even after the screen was asleep.
    _syncWithClock();
  }

  /// Re-reads the wall clock immediately (e.g. when the app resumes).
  void refreshFromClock() => _syncWithClock();

  /// Derives every countdown value from the absolute [expiresAt] timestamp.
  /// Sleep, background throttling, or frame drops can therefore never make the
  /// timer drift; on wake it simply re-reads the wall clock.
  void _syncWithClock() {
    if (_phase == CheckInPhase.idle || _phase == CheckInPhase.escalated) {
      return;
    }
    final expires = _expiresAt;
    if (expires == null) return;

    final now = DateTime.now();

    if (_phase == CheckInPhase.active) {
      final remainingMs = expires.difference(now).inMilliseconds;
      if (remainingMs <= 0) {
        _remainingSeconds = 0;
        unawaited(
          _notifications.showCriticalAlert(remainingSeconds: 0, force: true),
        );
        notifyListeners();
        unawaited(escalateToEmergency());
        return;
      }

      final seconds = (remainingMs / 1000).ceil();
      final changed = seconds != _remainingSeconds;
      _remainingSeconds = seconds;

      // Ongoing lock-screen countdown, refreshed once per second.
      unawaited(
        _notifications.showOngoing(remainingSeconds: seconds, isGrace: false),
      );

      if (seconds <= 15) {
        unawaited(_engageLockScreen());
        unawaited(_notifications.showCriticalAlert(remainingSeconds: seconds));
      }
      if (changed) notifyListeners();
      return;
    }

    if (_phase == CheckInPhase.gracePeriod) {
      final graceDeadline = expires.add(
        const Duration(seconds: graceDurationSeconds),
      );
      final graceMs = graceDeadline.difference(now).inMilliseconds;
      if (graceMs <= 0) {
        _graceRemainingSeconds = 0;
        unawaited(
          _notifications.showCriticalAlert(remainingSeconds: 0, force: true),
        );
        notifyListeners();
        unawaited(escalateToEmergency());
        return;
      }

      final seconds = (graceMs / 1000).ceil();
      unawaited(
        _notifications.showOngoing(remainingSeconds: seconds, isGrace: true),
      );
      if (seconds != _graceRemainingSeconds) {
        _graceRemainingSeconds = seconds;
        notifyListeners();
      }
      // A restored/visible grace period is always a lock-screen alert window.
      unawaited(_engageLockScreen());
      unawaited(_notifications.showCriticalAlert(remainingSeconds: seconds));
    }
  }

  /// Wakes the screen and keeps it on over the lock screen so the emergency
  /// prompt is visible without the user unlocking the phone.
  Future<void> _engageLockScreen() async {
    if (_lockScreenEngaged) return;
    _lockScreenEngaged = true;
    try {
      await WakelockPlus.enable();
    } catch (e) {
      debugPrint('CheckInService: wakelock unavailable: $e');
    }
    try {
      await FlutterShowWhenLocked().show();
    } catch (e) {
      debugPrint('CheckInService: show-when-locked unavailable: $e');
    }
  }

  /// Restores normal screen sleep / lock-screen behaviour.
  Future<void> releaseWakeLock() async {
    _lockScreenEngaged = false;
    try {
      await WakelockPlus.disable();
    } catch (e) {
      debugPrint('CheckInService: wakelock disable failed: $e');
    }
    try {
      await FlutterShowWhenLocked().hide();
    } catch (e) {
      debugPrint('CheckInService: hide-when-locked failed: $e');
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    // Never leave the screen pinned awake if the service is torn down.
    unawaited(releaseWakeLock());
    super.dispose();
  }

  /// Confirms that the user is safe and ends the active check-in cleanly.
  Future<void> confirmSafe() async {
    _ticker?.cancel();
    final noteCopy = _note;
    final durationCopy = _totalSeconds;

    await _updateRemoteStatus('confirmed', timestampField: 'confirmed_at');
    await _clearLocalState();
    await _notifications.cancelAll();
    await releaseWakeLock();

    _phase = CheckInPhase.idle;
    _activeId = null;
    _note = '';
    _remainingSeconds = 0;
    _graceRemainingSeconds = 0;
    _expiresAt = null;
    notifyListeners();

    await _historyService.recordLocal(
      category: 'check_in',
      title: noteCopy.isEmpty ? 'Check-In Confirmed Safe' : 'Safe: $noteCopy',
      subtitle: 'Confirmed within ${_formatDuration(durationCopy)}',
      status: 'confirmed',
    );
  }

  /// Cancels an active check-in without marking safe or escalating.
  Future<void> cancelTimer() async {
    _ticker?.cancel();
    await _updateRemoteStatus('confirmed', timestampField: 'confirmed_at');
    await _clearLocalState();
    await _notifications.cancelAll();
    await releaseWakeLock();

    _phase = CheckInPhase.idle;
    _activeId = null;
    _note = '';
    _remainingSeconds = 0;
    _graceRemainingSeconds = 0;
    _expiresAt = null;
    notifyListeners();
  }

  /// Escalates an expired check-in directly into the Emergency SOS workflow.
  ///
  /// The silent background SMS and the direct emergency call are dispatched
  /// here (not from the UI) so escalation still runs when the app was in the
  /// background, launched from a notification action, or the screen is locked.
  Future<void> escalateToEmergency() async {
    if (_phase == CheckInPhase.escalated) return;
    _ticker?.cancel();
    final noteCopy = _note;
    _phase = CheckInPhase.escalated;

    // Keep the full-screen critical alert on the lock screen, but stop the
    // per-second ongoing countdown.
    await _notifications.cancelOngoing();

    // Wake the raised check-in alert over the lock screen so escalation runs
    // even when the phone was asleep and the user never touched it.
    await _engageLockScreen();
    notifyListeners();

    await _updateRemoteStatus('escalated', timestampField: 'escalated_at');
    await _clearLocalState();

    await _historyService.recordLocal(
      category: 'check_in',
      title: noteCopy.isEmpty
          ? 'Missed Check-In Escalated'
          : 'Escalated: $noteCopy',
      subtitle: 'No confirmation within grace period — SOS triggered',
      status: 'escalated',
    );

    _lastEscalationResult = await _dispatchSilentEmergency();

    onEscalationTriggered?.call();
  }

  /// Upgrade 2 escalation path: silent background SMS to the primary/demo
  /// contact followed by a direct call, without requiring the user to unlock.
  Future<EmergencyDispatchResult?> _dispatchSilentEmergency() async {
    final emergencyService = EmergencyService();
    EmergencyDispatchResult? result;
    try {
      result = await emergencyService.dispatchEmergencyAlert(
        eventType: 'check_in',
      );
    } catch (e) {
      debugPrint('CheckInService: silent escalation SMS failed: $e');
    }
    try {
      final settings = await SettingsService().load();
      final number = settings.emergencyNumber.trim();
      if (number.isNotEmpty) {
        await emergencyService.callPhoneNumber(number);
      }
    } catch (e) {
      debugPrint('CheckInService: escalation call failed: $e');
    }
    return result;
  }

  void acknowledgeEscalation() {
    if (_phase == CheckInPhase.escalated) {
      _phase = CheckInPhase.idle;
      _activeId = null;
      _note = '';
      _remainingSeconds = 0;
      _graceRemainingSeconds = 0;
      _expiresAt = null;
      unawaited(_notifications.cancelAll());
      unawaited(releaseWakeLock());
      notifyListeners();
    }
  }

  Future<void> _updateRemoteStatus(
    String status, {
    required String timestampField,
  }) async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return;
    try {
      final query = client.from('check_ins').update({
        'status': status,
        timestampField: DateTime.now().toUtc().toIso8601String(),
      });
      if (_activeId != null && !_activeId!.startsWith('local_')) {
        await query.eq('id', _activeId!);
      } else {
        await query.eq('user_id', user.id).eq('status', 'active');
      }
    } catch (_) {}
  }

  Future<void> _saveLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kActiveCheckInKey,
        jsonEncode({
          'id': _activeId,
          'note': _note,
          'duration': _totalSeconds,
          'expires_at': _expiresAt?.toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  Future<void> _clearLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kActiveCheckInKey);
    } catch (_) {}
  }

  String _formatDuration(int seconds) {
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    if (mins == 0) return '${secs}s';
    if (secs == 0) return '${mins}m';
    return '${mins}m ${secs}s';
  }
}
