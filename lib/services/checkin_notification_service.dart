import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:relyapp/services/checkin_service.dart';
import 'package:relyapp/utils/platform_utils.dart' as platform;
import 'package:wakelock_plus/wakelock_plus.dart';

/// Posts the live Check-In lock-screen notification and the final
/// high-priority full-screen alert, and routes the "I'm Safe" /
/// "Escalate Emergency" notification actions back into [CheckInService].
///
/// Everything is Android-only; calls become no-ops on other targets (including
/// unit/widget tests running on the host).
class CheckInNotificationService {
  CheckInNotificationService._();

  static final CheckInNotificationService instance =
      CheckInNotificationService._();

  static const String safeActionId = 'safe_action';
  static const String escalateActionId = 'escalate_action';

  static const int ongoingNotificationId = 7301;
  static const int criticalNotificationId = 7302;
  static const int expiredNotificationId = 7303;

  static const String _ongoingChannelId = 'rely_checkin_ongoing';
  static const String _criticalChannelId = 'rely_checkin_emergency';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _criticalShown = false;
  String? _lastOngoingBody;

  /// Lets the Home shell jump to the Check-In tab when the alert is opened.
  void Function()? onOpenCheckIn;

  bool get isSupported => !kIsWeb && platform.isAndroid;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<void> initialize() async {
    if (!isSupported || _initialized) return;

    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );

    try {
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _handleForegroundResponse,
      );

      final android = _android;
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _ongoingChannelId,
          'Check-In Safety Timer',
          description: 'Live countdown while a Check-In safeguard is active.',
          importance: Importance.low,
          playSound: false,
          enableVibration: false,
          showBadge: false,
        ),
      );
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _criticalChannelId,
          'Check-In Emergency Alert',
          description:
              'Urgent Check-In expiry alerts that appear over the lock screen.',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        ),
      );

      _initialized = true;

      // Android 13+ notification permission. Do not block app startup on the
      // system prompt; the Check-In start flow also requests it.
      unawaited(_requestNotificationPermission(android));
    } catch (e) {
      debugPrint('CheckInNotificationService: initialize failed: $e');
    }
  }

  Future<void> _requestNotificationPermission(
    AndroidFlutterLocalNotificationsPlugin? android,
  ) async {
    try {
      await android?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('CheckInNotificationService: notification permission: $e');
    }
  }

  /// Asks for notification + full-screen-intent permission when the user
  /// starts a Check-In timer (a clear user gesture).
  Future<void> requestPermissions() async {
    if (!isSupported) return;
    final android = _android;
    try {
      await android?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('CheckInNotificationService: notification permission: $e');
    }
    try {
      await android?.requestFullScreenIntentPermission();
    } catch (e) {
      debugPrint('CheckInNotificationService: full-screen permission: $e');
    }
  }

  /// Handles an action that launched the app from a terminated state.
  Future<void> handleLaunchDetails() async {
    if (!isSupported) return;
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details == null || !details.didNotificationLaunchApp) return;
      final response = details.notificationResponse;
      if (response == null) return;
      await _handleAction(response.actionId);
    } catch (e) {
      debugPrint('CheckInNotificationService: launch details failed: $e');
    }
  }

  void resetCriticalAlert() {
    _criticalShown = false;
    _lastOngoingBody = null;
  }

  /// Ongoing, public lock-screen notification updated every second.
  Future<void> showOngoing({
    required int remainingSeconds,
    required bool isGrace,
  }) async {
    if (!_initialized) return;

    final clock = _formatClock(remainingSeconds);
    final body = isGrace
        ? 'Check-In Grace: $clock remaining'
        : 'Check-In Active: $clock remaining';
    if (body == _lastOngoingBody) return;
    _lastOngoingBody = body;

    try {
      await _plugin.show(
        id: ongoingNotificationId,
        title: 'Rely Check-In',
        body: body,
        payload: 'check_in',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _ongoingChannelId,
            'Check-In Safety Timer',
            channelDescription:
                'Live countdown while a Check-In safeguard is active.',
            importance: Importance.low,
            priority: Priority.low,
            visibility: NotificationVisibility.public,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            playSound: false,
            enableVibration: false,
            showWhen: false,
            category: AndroidNotificationCategory.service,
            actions: _actions(),
          ),
        ),
      );
    } catch (e) {
      debugPrint('CheckInNotificationService: ongoing notification failed: $e');
    }
  }

  /// High-priority full-screen alert for the final 15 seconds and 00:00.
  Future<void> showCriticalAlert({
    required int remainingSeconds,
    bool force = false,
  }) async {
    if (!_initialized) return;
    if (_criticalShown && !force && remainingSeconds > 0) return;
    _criticalShown = true;

    final isExpired = remainingSeconds <= 0;
    final notificationId = isExpired
        ? expiredNotificationId
        : criticalNotificationId;
    if (isExpired) {
      // Replace the "final 15 seconds" alert with a fresh, separately alerted
      // notification at 00:00.
      try {
        await _plugin.cancel(id: criticalNotificationId);
      } catch (_) {}
    }

    // Explicitly wake and keep the screen on so the large green/red action
    // buttons are usable over the lock screen.
    try {
      await WakelockPlus.enable();
    } catch (e) {
      debugPrint('CheckInNotificationService: wakelock enable failed: $e');
    }

    final clock = _formatClock(remainingSeconds);
    final body = isExpired
        ? 'Check-In expired — Emergency SOS is triggering now.'
        : "Final $clock — tap I'M SAFE now or Emergency SOS will trigger automatically.";

    try {
      await _plugin.show(
        id: notificationId,
        title: isExpired ? 'CHECK-IN EXPIRED' : 'CHECK-IN EXPIRING',
        body: body,
        payload: 'check_in_critical',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _criticalChannelId,
            'Check-In Emergency Alert',
            channelDescription: 'Urgent Check-In expiry alerts that appear over the lock screen.',
            importance: Importance.max,
            priority: Priority.high,
            visibility: NotificationVisibility.public,
            ongoing: true,
            autoCancel: false,
            onlyAlertOnce: true,
            playSound: true,
            enableVibration: true,
            fullScreenIntent: true,
            category: AndroidNotificationCategory.alarm,
            shortCriticalText: 'Check-In expiring',
            actions: _actions(),
          ),
        ),
      );
    } catch (e) {
      debugPrint(
        'CheckInNotificationService: critical notification failed: $e',
      );
    }
  }

  Future<void> cancelOngoing() async {
    if (!_initialized) {
      _lastOngoingBody = null;
      return;
    }
    _lastOngoingBody = null;
    try {
      await _plugin.cancel(id: ongoingNotificationId);
    } catch (e) {
      debugPrint('CheckInNotificationService: cancel ongoing failed: $e');
    }
  }

  Future<void> cancelAll() async {
    resetCriticalAlert();
    if (!_initialized) return;
    try {
      await _plugin.cancel(id: ongoingNotificationId);
      await _plugin.cancel(id: criticalNotificationId);
      await _plugin.cancel(id: expiredNotificationId);
    } catch (e) {
      debugPrint('CheckInNotificationService: cancel failed: $e');
    }
  }

  List<AndroidNotificationAction> _actions() => const [
    AndroidNotificationAction(
      safeActionId,
      "I'm Safe",
      showsUserInterface: true,
      cancelNotification: true,
      titleColor: Color(0xFF1B9C4B),
    ),
    AndroidNotificationAction(
      escalateActionId,
      'Escalate Emergency',
      showsUserInterface: true,
      cancelNotification: true,
      titleColor: Color(0xFFFF1E00),
    ),
  ];

  void _handleForegroundResponse(NotificationResponse response) {
    unawaited(_handleAction(response.actionId));
  }

  Future<void> _handleAction(String? actionId) async {
    final service = CheckInService.instance;
    if (actionId == safeActionId) {
      await service.confirmSafe();
      await cancelAll();
      return;
    }
    if (actionId == escalateActionId) {
      await service.escalateToEmergency();
      return;
    }

    // Tapping the notification (including a full-screen intent launch) should
    // surface the large green/red Check-In buttons.
    onOpenCheckIn?.call();
  }

  String _formatClock(int seconds) {
    final clamped = seconds < 0 ? 0 : seconds;
    final m = (clamped ~/ 60).toString().padLeft(2, '0');
    final s = (clamped % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
