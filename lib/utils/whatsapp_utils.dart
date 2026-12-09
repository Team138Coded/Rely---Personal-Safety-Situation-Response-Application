import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Converts any user-entered Pakistani phone number into the international
/// digits-only form WhatsApp expects.
///
/// Examples:
/// * `+92 300-1234567` -> `923001234567`
/// * `0092 300 1234567` -> `923001234567`
/// * `0300 1234567` -> `923001234567`
String formatWhatsAppNumber(String raw) {
  var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return '';

  if (digits.startsWith('00')) {
    digits = digits.substring(2);
  }
  if (digits.startsWith('0')) {
    digits = '92${digits.substring(1)}';
  } else if (digits.length == 10 && digits.startsWith('3')) {
    // Tolerate a missing trunk zero: 3001234567 -> 923001234567.
    digits = '92$digits';
  }
  return digits;
}

/// Opens a WhatsApp chat with [rawNumber], pre-filled with [message].
///
/// Tries the universal `https://wa.me` deep link first (which works with both
/// WhatsApp and WhatsApp Business) and falls back to the `whatsapp://` scheme
/// if the browser/association is unavailable.
Future<bool> launchWhatsAppChat({
  required String rawNumber,
  required String message,
}) async {
  final cleanNumber = formatWhatsAppNumber(rawNumber);
  if (cleanNumber.isEmpty) return false;

  final encodedMessage = Uri.encodeComponent(message);
  final webUri = Uri.parse(
    'https://wa.me/$cleanNumber?text=$encodedMessage',
  );

  try {
    final launched = await launchUrl(
      webUri,
      mode: LaunchMode.externalApplication,
    );
    if (launched) return true;
  } catch (e) {
    debugPrint('WhatsApp web launch failed: $e');
  }

  final appUri = Uri.parse(
    'whatsapp://send?phone=$cleanNumber&text=$encodedMessage',
  );
  try {
    return await launchUrl(appUri, mode: LaunchMode.externalApplication);
  } catch (e) {
    debugPrint('WhatsApp app launch failed: $e');
    return false;
  }
}
