import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/services/checkin_service.dart';
import 'package:relyapp/services/emergency_service.dart';
import 'package:relyapp/utils/whatsapp_utils.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Active Emergency Mode screen shown after SOS dispatch or check-in escalation.
/// Supports live location sharing, direct emergency calling, and SMS fallback (FR 5, FR 6).
class EmergencyActiveScreen extends StatefulWidget {
  const EmergencyActiveScreen({super.key, required this.result});

  final EmergencyDispatchResult result;

  @override
  State<EmergencyActiveScreen> createState() => _EmergencyActiveScreenState();
}

class _EmergencyActiveScreenState extends State<EmergencyActiveScreen> {
  @override
  void initState() {
    super.initState();
    // Active SOS escalation only: keep the screen awake so the emergency
    // controls stay reachable. Released on "I'm Safe", back, or dispose.
    unawaited(_setWakelock(true));
  }

  @override
  void dispose() {
    unawaited(_setWakelock(false));
    super.dispose();
  }

  Future<void> _setWakelock(bool enabled) async {
    try {
      if (enabled) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (e) {
      debugPrint('EmergencyActiveScreen: wakelock unavailable: $e');
    }
  }

  Future<void> _resolveEmergency() async {
    // confirmSafe-style teardown also releases the check-in wakelock.
    CheckInService.instance.acknowledgeEscalation();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final emergencyService = EmergencyService();
    final loc = result.location;

    final alertMessage =
        'RELY EMERGENCY ALERT: I need help.\n'
        'My current location: ${loc.googleMapsUrl}\n'
        '(${loc.formattedCoords})';

    String primaryShareTarget() {
      if (result.smsTarget.isNotEmpty) return result.smsTarget;
      if (result.contacts.isNotEmpty) {
        return (result.contacts.first['phone_number'] ?? '').toString();
      }
      return result.emergencyNumber;
    }

    Future<void> shareOnWhatsApp(String phone) async {
      final launched = await launchWhatsAppChat(
        rawNumber: phone,
        message: alertMessage,
      );
      if (!launched && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to open WhatsApp for $phone')),
        );
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161616),
        foregroundColor: Colors.white,
        title: Text(
          'Emergency Active',
          style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (result.demoRedirected) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF2A1A05),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFFFB020)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.science_outlined,
                    color: Color(0xFFFFB020),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'DEMO MODE: Redirected ${result.requestedNumber} -> ${result.emergencyNumber}',
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF1A0907),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFFF1E00), width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.emergency_share,
                      color: Color(0xFFFF1E00),
                      size: 28,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        result.eventType == 'check_in'
                            ? 'CHECK-IN ESCALATED TO SOS'
                            : 'SOS LOCATION SHARED',
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  loc.statusLabel,
                  style: GoogleFonts.montserrat(
                    color: Colors.white70,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Coordinates: ${loc.formattedCoords}',
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: loc.openStreetMapUrl),
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Location link copied to clipboard'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('Copy Map Link'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await launchUrl(
                          Uri.parse(loc.openStreetMapUrl),
                          mode: LaunchMode.externalApplication,
                        );
                      },
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: const Text('View on Map'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white24),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => shareOnWhatsApp(primaryShareTarget()),
                      icon: const Icon(Icons.chat, size: 16),
                      label: const Text('Share on WhatsApp'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.greenAccent,
                        side: const BorderSide(color: Colors.greenAccent),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'ESCALATE TO DIRECT CALL',
            style: GoogleFonts.montserrat(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              onPressed: () async {
                final launched = await emergencyService.callPhoneNumber(
                  result.emergencyNumber,
                );
                if (!launched && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Unable to open dialer for ${result.emergencyNumber}',
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.call),
              label: Text(
                'CALL EMERGENCY SERVICES (${result.emergencyNumber})',
                style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF1E00),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'ALERTED CONTACTS (${result.contacts.length})',
            style: GoogleFonts.montserrat(
              color: Colors.white70,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 10),
          if (result.contacts.isEmpty)
            Card(
              color: const Color(0xFF161616),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No emergency contacts saved yet. Add contacts in the Contacts tab so alerts and SMS fallbacks reach your trusted circle.',
                  style: GoogleFonts.montserrat(
                    color: Colors.white70,
                    fontSize: 13,
                  ),
                ),
              ),
            )
          else
            ...result.contacts.map((contact) {
              final name = (contact['name'] ?? 'Contact').toString();
              final phone = (contact['phone_number'] ?? '').toString();
              return Card(
                color: const Color(0xFF161616),
                margin: const EdgeInsets.only(bottom: 10),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFFF1E00),
                    child: Icon(Icons.person, color: Colors.white),
                  ),
                  title: Text(
                    name,
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    '$phone • Location Dispatched',
                    style: GoogleFonts.montserrat(
                      color: Colors.white60,
                      fontSize: 12,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Share on WhatsApp',
                        icon: const Icon(Icons.chat, color: Colors.greenAccent),
                        onPressed: () => shareOnWhatsApp(phone),
                      ),
                      IconButton(
                        tooltip: 'Send SMS Fallback',
                        icon: const Icon(Icons.sms, color: Colors.white70),
                        onPressed: () => emergencyService.sendSmsFallback(
                          phoneNumber: phone,
                          location: loc,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Call Contact',
                        icon: const Icon(Icons.call, color: Color(0xFFFF1E00)),
                        onPressed: () =>
                            emergencyService.callPhoneNumber(phone),
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: OutlinedButton.icon(
              onPressed: _resolveEmergency,
              icon: const Icon(Icons.verified_user),
              label: Text(
                'I AM SAFE — RESOLVE EMERGENCY',
                style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.greenAccent,
                side: const BorderSide(color: Colors.greenAccent),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
