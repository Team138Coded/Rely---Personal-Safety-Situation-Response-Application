import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final items = [
      (
        icon: Icons.call,
        title: 'Uncertainty Mode',
        body:
            'Select a situation type (Meeting, Unwanted conversation, Family gathering, Unwanted visitor, or Custom) and format (Fake Call, Message, or Reminder) to generate a believable exit excuse via Gemini AI with instant offline fallback.',
      ),
      (
        icon: Icons.timer,
        title: 'Check-In Safety Timer',
        body:
            'Set a timer and optional note before entering an uncertain situation. Confirm you are safe before expiry; otherwise Rely prompts a grace period and automatically escalates to Emergency SOS.',
      ),
      (
        icon: Icons.emergency_share,
        title: 'Emergency SOS',
        body:
            'Reachable from every screen. Starts a cancellable countdown before sharing your GPS location with emergency contacts and offering direct call or SMS fallback.',
      ),
      (
        icon: Icons.lock_person,
        title: 'Duress PIN',
        body:
            'Configure a secondary Duress PIN in Settings. Entering it on the lock screen opens Rely normally as a decoy while silently alerting your contacts in the background.',
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161616),
        foregroundColor: Colors.white,
        title: Text(
          'Help & Safety Guide',
          style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return Card(
            color: const Color(0xFF161616),
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    backgroundColor:
                        const Color(0xFFFF1E00).withValues(alpha: 0.2),
                    child: Icon(item.icon, color: const Color(0xFFFF1E00)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          item.body,
                          style: GoogleFonts.montserrat(
                            color: Colors.white70,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
