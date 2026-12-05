import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/services/contacts_service.dart';
import 'package:relyapp/services/history_service.dart';
import 'package:relyapp/services/location_service.dart';
import 'package:relyapp/services/settings_service.dart';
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
  });

  final LocationResult location;
  final List<Map<String, dynamic>> contacts;
  final String eventType;
  final DateTime dispatchedAt;
  final String emergencyNumber;
  final bool persistedToBackend;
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

  /// Dispatches the location + emergency alert records to Supabase and local history.
  Future<EmergencyDispatchResult> dispatchEmergencyAlert({
    required String eventType,
    String emergencyNumber = '1122',
  }) async {
    final location = await _locationService.getCurrentLocation();
    final contacts = await _contactsService.getContacts();
    final now = DateTime.now();

    var persisted = false;
    final client = _client;
    final user = client?.auth.currentUser;

    if (client != null && user != null) {
      try {
        if (contacts.isEmpty) {
          await client.from('emergency_events').insert({
            'user_id': user.id,
            'phone_number': emergencyNumber,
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
              'phone_number': contact['phone_number'] ?? emergencyNumber,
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
      emergencyNumber: emergencyNumber,
      persistedToBackend: persisted,
    );
  }

  /// Launches the native phone dialer for emergency escalation (FR 6).
  Future<bool> callPhoneNumber(String phoneNumber) async {
    final cleaned = phoneNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty) return false;
    final uri = Uri(scheme: 'tel', path: cleaned);
    return launchUrl(uri);
  }

  /// Opens SMS fallback pre-filled with the user's live location link (Section 3.3).
  Future<bool> sendSmsFallback({
    required String phoneNumber,
    required LocationResult location,
  }) async {
    final cleaned = phoneNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty) return false;
    final message =
        'RELY EMERGENCY ALERT: I need help. My current location is ${location.openStreetMapUrl} (${location.formattedCoords}).';
    final uri = Uri(
      scheme: 'sms',
      path: cleaned,
      queryParameters: {'body': message},
    );
    return launchUrl(uri);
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
