import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:relyapp/utils/platform_utils.dart' as platform;
import 'package:sms_sender_background/sms_sender.dart';

/// Sends SOS / Check-In location SMS messages directly in the background on
/// Android, without opening the SMS composer or waiting for the user to tap
/// Send. On every other platform, or when SMS permission is denied, callers
/// fall back to the `sms:` intent.
class SmsSenderBackground {
  SmsSenderBackground._();

  static final SmsSenderBackground instance = SmsSenderBackground._();

  final SmsSender _sender = SmsSender();

  static bool get _isAndroid => !kIsWeb && platform.isAndroid;

  /// Requests the SMS permission (and optional phone-state permission used by
  /// dual-SIM senders) when the user enables SOS / Check-In or signs in.
  Future<bool> requestPermissions() async {
    if (!_isAndroid) return false;
    final smsGranted = await _ensureSmsPermission();
    try {
      final phoneState = await _sender.checkPhoneStatePermission();
      if (!phoneState) {
        await _sender.requestPhoneStatePermission();
      }
    } catch (_) {
      // READ_PHONE_STATE is optional; the default SIM still works.
    }
    return smsGranted;
  }

  Future<bool> hasSmsPermission() async {
    if (!_isAndroid) return false;
    try {
      final status = await Permission.sms.status;
      if (status.isGranted) return true;
    } catch (_) {
      // Fall through to the plugin's own permission check.
    }
    try {
      return await _sender.checkSmsPermission();
    } catch (_) {
      return false;
    }
  }

  /// Sends [message] to [phoneNumber] in the background. Returns true only when
  /// the platform confirms the SMS was sent.
  Future<bool> sendSms({
    required String phoneNumber,
    required String message,
  }) async {
    if (!_isAndroid) return false;
    final cleaned = phoneNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty || message.trim().isEmpty) return false;

    if (!await _ensureSmsPermission()) return false;

    try {
      return await _sender.sendSms(
        phoneNumber: cleaned,
        message: message,
      );
    } catch (e) {
      debugPrint('SmsSenderBackground: send failed: $e');
      return false;
    }
  }

  Future<bool> _ensureSmsPermission() async {
    try {
      var status = await Permission.sms.status;
      if (!status.isGranted) {
        status = await Permission.sms.request();
      }
      if (status.isGranted) return true;
    } catch (e) {
      debugPrint('SmsSenderBackground: permission_handler unavailable: $e');
    }

    try {
      if (await _sender.checkSmsPermission()) return true;
      return await _sender.requestSmsPermission();
    } catch (e) {
      debugPrint('SmsSenderBackground: plugin permission failed: $e');
      return false;
    }
  }
}
