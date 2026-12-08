import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:relyapp/services/contacts_service.dart';
import 'package:relyapp/services/history_service.dart';
import 'package:relyapp/services/location_service.dart';
import 'package:relyapp/services/settings_service.dart';
import 'package:relyapp/services/sms_sender_background.dart';
import 'package:relyapp/utils/app_messenger.dart';
import 'package:relyapp/utils/env_utils.dart';
import 'package:relyapp/utils/platform_utils.dart' as platform;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class EmergencyDispatchResult {
  const EmergencyDispatchResult({
    required this.location,
    required this.contacts,
    required this.eventType,
    required this.dispatchedAt,
    required this.emergencyNumber,
    required this.persistedToBackend,
    this.requestedNumber = '',
    this.demoRedirected = false,
    this.smsTarget = '',
  });

  final LocationResult location;
  final List<Map<String, dynamic>> contacts;
  final String eventType;
  final DateTime dispatchedAt;
  final String emergencyNumber;
  final bool persistedToBackend;

  /// The number the user settings asked to dial (e.g. `1122`), before any
  /// Demo Mode redirect.
  final String requestedNumber;
  final bool demoRedirected;

  /// Primary contact / demo number that received the location SMS.
  final String smsTarget;
}

class EmergencyService {
  EmergencyService({
    LocationService? locationService,
    ContactsService? contactsService,
    SettingsService? settingsService,
    HistoryService? historyService,
  })  : _locationService = locationService ?? LocationService(),
        _contactsService = contactsService ?? ContactsService(),
        _settingsService = settingsService ?? SettingsService(),
        _historyService = historyService ?? HistoryService();

  final LocationService _locationService;
  final ContactsService _contactsService;
  final SettingsService _settingsService;
  final HistoryService _historyService;

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Emergency short codes that Demo Mode is allowed to intercept. Contact
  /// numbers and safe-point numbers are never rewritten.
  static const Set<String> _emergencyShortCodes = {
    '112',
    '1122',
    '911',
    '15',
    '16',
    '115',
    '130',
    '128',
    '102',
    '108',
    '100',
    '101',
    '199',
    '1091',
    '1093',
    '1098',
    '1033',
  };

  static String _cleanNumber(String raw) =>
      raw.replaceAll(RegExp(r'[^0-9+]'), '');

  /// Strips international dialling prefixes so `+92 15` and `0092 1122` are
  /// still recognised as emergency helplines.
  static String _normalizeEmergencyNumber(String cleaned) {
    var value = cleaned;
    if (value.startsWith('+')) value = value.substring(1);
    if (value.startsWith('00')) value = value.substring(2);
    if (value.startsWith('92') && value.length <= 6) {
      value = value.substring(2);
    }
    return value;
  }

  static bool isEmergencyNumber(String rawNumber) {
    final cleaned = _cleanNumber(rawNumber);
    if (cleaned.isEmpty) return false;
    final normalized = _normalizeEmergencyNumber(cleaned);
    if (_emergencyShortCodes.contains(normalized)) return true;
    // Helpline numbers with extensions/suffixes (e.g. 1122-123).
    return normalized.startsWith('1122') ||
        (normalized.startsWith('112') && normalized.length <= 5) ||
        (normalized.startsWith('911') && normalized.length <= 5);
  }

  /// The single source of truth for every emergency dial target.
  ///
  /// When Demo/Test Mode is on (the default), real emergency short codes such
  /// as `1122`, `15`, or `911` are replaced with `DEMO_CONTACT` from `.env`
  /// (or the Settings demo number when the env value is empty). Normal contact
  /// numbers pass through unchanged.
  static Future<String> resolveDialNumber(String rawNumber) async {
    final cleaned = _cleanNumber(rawNumber);
    final requested = cleaned.isEmpty ? rawNumber.trim() : cleaned;

    final settings = await SettingsService().load();
    final configuredEmergency = _cleanNumber(settings.emergencyNumber);
    final matchesConfiguredEmergency = configuredEmergency.isNotEmpty &&
        _normalizeEmergencyNumber(configuredEmergency) ==
            _normalizeEmergencyNumber(requested);
    if (!isEmergencyNumber(requested) && !matchesConfiguredEmergency) {
      return requested;
    }

    if (!settings.demoModeEnabled) return requested;

    final demoNumber = resolveDemoContact(settings: settings);
    if (demoNumber.isEmpty || isEmergencyNumber(demoNumber)) {
      // Strict Demo Mode safety: never fall through to a live emergency line,
      // and never route a "demo" call to another emergency helpline.
      showGlobalSnackBar(
        'DEMO MODE: No valid DEMO_CONTACT configured — emergency dialing blocked.',
      );
      return '';
    }

    if (demoNumber != requested) {
      showGlobalSnackBar(
        'DEMO MODE: Routed emergency alert to DEMO_CONTACT ($demoNumber)',
      );
    }
    return demoNumber;
  }

  /// Resolves the effective Demo Mode target: `.env` / `--dart-define`
  /// `DEMO_CONTACT` first, then the demo number saved in Settings.
  static String resolveDemoContact({AppSettings? settings}) {
    final envContact = _cleanNumber(Env.demoContact ?? '');
    if (envContact.isNotEmpty) return envContact;
    if (settings == null) return '';
    return _cleanNumber(settings.demoTestNumber);
  }

  static String _configuredDemoContact(AppSettings settings) =>
      resolveDemoContact(settings: settings);

  /// Chooses the number that receives the location SMS: `DEMO_CONTACT` /
  /// Settings demo number while Demo Mode is on, otherwise the primary
  /// emergency contact.
  Future<String> _resolveSmsTarget(
    List<Map<String, dynamic>> contacts,
    AppSettings settings,
  ) async {
    if (settings.demoModeEnabled) {
      final demoNumber = _configuredDemoContact(settings);
      if (demoNumber.isNotEmpty) return demoNumber;
    }
    if (contacts.isEmpty) return '';
    final primary = contacts.firstWhere(
      (contact) => contact['is_primary'] == true,
      orElse: () => contacts.first,
    );
    return _cleanNumber((primary['phone_number'] ?? '').toString());
  }

  /// Triggers emergency SOS with a cancellable countdown modal.
  /// Returns an [EmergencyDispatchResult] if sent, or null if cancelled.
  Future<EmergencyDispatchResult?> triggerSOS({
    required BuildContext context,
    String eventType = 'sos',
    bool skipCountdown = false,
  }) async {
    final settings = await _settingsService.load();

    if (!skipCountdown) {
      if (!context.mounted) return null;
      final confirmed = await _showCountdownDialog(
        context,
        seconds: settings.sosCountdownSeconds,
      );
      if (confirmed != true) return null;
    }

    final resolvedNumber = await resolveDialNumber(settings.emergencyNumber);
    if (context.mounted &&
        resolvedNumber.isNotEmpty &&
        resolvedNumber != _cleanNumber(settings.emergencyNumber)) {
      await _showDemoRedirectDialog(
        context,
        requested: settings.emergencyNumber,
        resolved: resolvedNumber,
      );
    }

    // Ask for SMS permission while the user is actively enabling SOS so the
    // alert can go out silently in the background.
    await SmsSenderBackground.instance.requestPermissions();

    // On Android, place the emergency call immediately instead of waiting for
    // the user to tap Call in the dialer.
    if (_isAndroid) {
      await callPhoneNumber(settings.emergencyNumber);
    }

    return dispatchEmergencyAlert(
      eventType: eventType,
      emergencyNumber: settings.emergencyNumber,
    );
  }

  /// Silently alerts emergency contacts during a Duress PIN unlock (FR 11).
  Future<EmergencyDispatchResult> triggerSilentDuressAlert() async {
    final settings = await _settingsService.load();
    return dispatchEmergencyAlert(
      eventType: 'duress',
      emergencyNumber: settings.emergencyNumber,
    );
  }

  /// Dispatches the location + emergency alert records to Supabase and local
  /// history, then opens the pre-filled location SMS to the primary contact
  /// (or the Demo Test Number while Demo Mode is on).
  Future<EmergencyDispatchResult> dispatchEmergencyAlert({
    required String eventType,
    String emergencyNumber = '1122',
  }) async {
    final settings = await _settingsService.load();
    final requestedNumber = _cleanNumber(emergencyNumber);
    final resolvedNumber = await resolveDialNumber(emergencyNumber);
    final location = await _locationService.getCurrentLocation();
    final contacts = await _contactsService.getContacts();
    final smsTarget = await _resolveSmsTarget(contacts, settings);
    final now = DateTime.now();

    var persisted = false;
    final client = _client;
    final user = client?.auth.currentUser;

    if (client != null && user != null) {
      try {
        if (contacts.isEmpty) {
          await client.from('emergency_events').insert({
            'user_id': user.id,
            'phone_number': resolvedNumber,
            'location_latitude': location.latitude,
            'location_longitude': location.longitude,
            'location_accuracy': location.accuracyMeters,
            'event_type': eventType,
            'status': 'sent',
            'sent_at': now.toUtc().toIso8601String(),
          });
          persisted = true;
        } else {
          for (final contact in contacts) {
            await client.from('emergency_events').insert({
              'user_id': user.id,
              if ((contact['id'] ?? '').toString().isNotEmpty)
                'contact_id': contact['id'],
              'phone_number': contact['phone_number'] ?? resolvedNumber,
              'location_latitude': location.latitude,
              'location_longitude': location.longitude,
              'location_accuracy': location.accuracyMeters,
              'event_type': eventType,
              'status': 'sent',
              'sent_at': now.toUtc().toIso8601String(),
            });
          }
          persisted = true;
        }
      } catch (_) {
        persisted = false;
      }
    }

    // Send the alert SMS silently in the background on Android. The `sms:`
    // composer is only a fallback when permission is denied or on Web.
    if (smsTarget.isNotEmpty) {
      await _sendOrOpenLocationSms(
        smsTarget,
        location,
        prefix: 'RELY EMERGENCY ALERT: I need help.',
      );
    }

    await _historyService.recordLocal(
      category: eventType == 'duress' ? 'duress' : 'sos',
      title: eventType == 'duress'
          ? 'Silent Duress Alert Triggered'
          : eventType == 'check_in'
              ? 'Check-In Escalated to SOS'
              : 'Emergency SOS Sent',
      subtitle:
          '${contacts.length} contact(s) • ${location.formattedCoords}',
      status: persisted ? 'sent' : 'offline_logged',
    );

    return EmergencyDispatchResult(
      location: location,
      contacts: contacts,
      eventType: eventType,
      dispatchedAt: now,
      emergencyNumber: resolvedNumber,
      persistedToBackend: persisted,
      requestedNumber: requestedNumber,
      demoRedirected:
          resolvedNumber.isNotEmpty && resolvedNumber != requestedNumber,
      smsTarget: smsTarget,
    );
  }

  /// Launches the native phone dialer for emergency escalation (FR 6).
  ///
  /// On Android the call is placed immediately through
  /// [FlutterPhoneDirectCaller] once `CALL_PHONE` is granted, so the user does
  /// not have to tap Call. Web, other platforms, and denied permission fall
  /// back to the `tel:` dialer.
  Future<bool> callPhoneNumber(String phoneNumber) async {
    final resolved = await resolveDialNumber(phoneNumber);
    if (resolved.isEmpty) return false;

    if (_isAndroid) {
      try {
        if (await _ensurePhonePermission()) {
          final dialed = await FlutterPhoneDirectCaller.callNumber(resolved);
          if (dialed == true) return true;
        }
      } catch (e) {
        debugPrint('EmergencyService: direct call failed: $e');
      }
    }

    final uri = Uri(scheme: 'tel', path: resolved);
    try {
      return await launchUrl(uri);
    } catch (_) {
      return false;
    }
  }

  static bool get _isAndroid => !kIsWeb && platform.isAndroid;

  /// Ensures `CALL_PHONE` is granted so [FlutterPhoneDirectCaller] can place
  /// the call without routing through the dialer app.
  Future<bool> _ensurePhonePermission() async {
    try {
      var status = await Permission.phone.status;
      if (!status.isGranted) {
        status = await Permission.phone.request();
      }
      return status.isGranted;
    } catch (e) {
      debugPrint('EmergencyService: phone permission unavailable: $e');
      return false;
    }
  }

  /// Opens SMS fallback pre-filled with the user's live location link.
  Future<bool> sendSmsFallback({
    required String phoneNumber,
    required LocationResult location,
  }) async {
    final resolved = await resolveDialNumber(phoneNumber);
    if (resolved.isEmpty) return false;
    return _openLocationSms(
      resolved,
      location,
      prefix: 'RELY EMERGENCY ALERT: I need help.',
    );
  }

  /// Demo panel helper: fetches GPS, logs the demo event, and opens a pre-filled
  /// location SMS to the Demo Test Number (or the primary contact). Returns the
  /// target number, or null when no target is configured.
  Future<String?> sendTestLocationSms() async {
    final settings = await _settingsService.load();
    final contacts = await _contactsService.getContacts();
    final target = await _resolveSmsTarget(contacts, settings);
    if (target.isEmpty) return null;

    final location = await _locationService.getCurrentLocation();

    final client = _client;
    final user = client?.auth.currentUser;
    if (client != null && user != null) {
      try {
        await client.from('emergency_events').insert({
          'user_id': user.id,
          'phone_number': target,
          'location_latitude': location.latitude,
          'location_longitude': location.longitude,
          'location_accuracy': location.accuracyMeters,
          'event_type': 'demo_test',
          'status': 'sent',
          'sent_at': DateTime.now().toUtc().toIso8601String(),
        });
      } catch (_) {
        // The SMS still opens even when the demo log cannot be persisted.
      }
    }

    await _sendOrOpenLocationSms(
      target,
      location,
      prefix: 'RELY TEST LOCATION (Demo Mode).',
    );
    return target;
  }

  /// Sends silently through Android's SMS service when permission allows, and
  /// falls back to the native `sms:` composer on Web / denied permission.
  Future<void> _sendOrOpenLocationSms(
    String phoneNumber,
    LocationResult location, {
    required String prefix,
  }) async {
    // Defense in depth: never message a live emergency helpline while Demo
    // Mode is active, even if an upstream caller passed the raw number.
    final cleaned = await resolveDialNumber(phoneNumber);
    if (cleaned.isEmpty) return;

    final message =
        '$prefix My current location: ${location.googleMapsUrl} (${location.formattedCoords}).';

    final sent = await SmsSenderBackground.instance.sendSms(
      phoneNumber: cleaned,
      message: message,
    );
    if (sent) {
      showGlobalSnackBar('Emergency SMS sent to $cleaned');
      return;
    }

    await _openLocationSms(cleaned, location, prefix: prefix);
  }

  Future<bool> _openLocationSms(
    String phoneNumber,
    LocationResult location, {
    required String prefix,
  }) async {
    final cleaned = _cleanNumber(phoneNumber);
    if (cleaned.isEmpty) return false;
    final message =
        '$prefix My current location: ${location.googleMapsUrl} (${location.formattedCoords}).';
    final uri = Uri(
      scheme: 'sms',
      path: cleaned,
      queryParameters: {'body': message},
    );
    try {
      return await launchUrl(uri);
    } catch (_) {
      return false;
    }
  }

  Future<void> _showDemoRedirectDialog(
    BuildContext context, {
    required String requested,
    required String resolved,
  }) async {
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF161616),
        title: Text(
          'DEMO MODE',
          style: GoogleFonts.montserrat(
            color: const Color(0xFFFF1E00),
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'Redirected $requested -> $resolved',
          style: GoogleFonts.montserrat(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(
              'OK',
              style: GoogleFonts.montserrat(
                color: const Color(0xFFFF1E00),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showCountdownDialog(
    BuildContext context, {
    required int seconds,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => _SosCountdownDialog(initialSeconds: seconds),
    );
  }
}

class _SosCountdownDialog extends StatefulWidget {
  const _SosCountdownDialog({required this.initialSeconds});

  final int initialSeconds;

  @override
  State<_SosCountdownDialog> createState() => _SosCountdownDialogState();
}

class _SosCountdownDialogState extends State<_SosCountdownDialog> {
  late int _remaining;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _remaining = widget.initialSeconds.clamp(1, 30);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_remaining > 1) {
        setState(() => _remaining--);
      } else {
        timer.cancel();
        Navigator.of(context).pop(true);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _remaining / widget.initialSeconds.clamp(1, 30);

    return AlertDialog(
      backgroundColor: const Color(0xFF161616),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: Color(0xFFFF1E00), width: 1.5),
      ),
      title: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: Color(0xFFFF1E00)),
          const SizedBox(width: 10),
          Text(
            'EMERGENCY SOS',
            style: GoogleFonts.montserrat(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Sharing live location with your emergency contacts in:',
            textAlign: TextAlign.center,
            style: GoogleFonts.montserrat(
              color: Colors.white70,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 20),
          Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 96,
                height: 96,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 7,
                  backgroundColor: const Color(0xFF2A2A2C),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFFFF1E00),
                  ),
                ),
              ),
              Text(
                '$_remaining',
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Tap Cancel if this was accidental.',
            style: GoogleFonts.montserrat(
              color: Colors.white54,
              fontSize: 12,
            ),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () {
            _timer?.cancel();
            Navigator.of(context).pop(false);
          },
          child: Text(
            'CANCEL',
            style: GoogleFonts.montserrat(
              color: Colors.white70,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        ElevatedButton(
          onPressed: () {
            _timer?.cancel();
            Navigator.of(context).pop(true);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFFF1E00),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            'SEND NOW',
            style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
