import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:relyapp/utils/platform_utils.dart' as platform;

/// Plays the phone's **actual** Android system sounds through
/// `RingtoneManager`, so fake calls, messages and reminders sound exactly like
/// real ones instead of using bundled audio.
///
/// A looping ringtone/alarm can be stopped immediately from Dart, which is
/// what Answer / Decline / Dismiss need. Every method is a harmless no-op on
/// Web, iOS and desktop where the native channel is absent.
class SystemSoundService {
  SystemSoundService._();

  static final SystemSoundService instance = SystemSoundService._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.relyapp/system_sounds',
  );

  static bool get _isAndroid => !kIsWeb && platform.isAndroid;

  /// Device's default incoming-call ringtone (`TYPE_RINGTONE`), looping.
  Future<bool> playRingtone() => _invoke('playRingtone');

  /// Device's default SMS/notification tone (`TYPE_NOTIFICATION`), once.
  Future<bool> playNotification() => _invoke('playNotification');

  /// Device's default alarm tone (`TYPE_ALARM`), looping.
  Future<bool> playAlarm() => _invoke('playAlarm');

  /// Stops whichever system sound is currently playing.
  Future<void> stop() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException catch (e) {
      debugPrint('SystemSoundService: stop failed: ${e.message}');
    } on MissingPluginException {
      // Channel not registered (e.g. a non-Android host).
    }
  }

  Future<bool> _invoke(String method) async {
    if (!_isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>(method);
      return result ?? true;
    } on PlatformException catch (e) {
      debugPrint('SystemSoundService: $method failed: ${e.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
