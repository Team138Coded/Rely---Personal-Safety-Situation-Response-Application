import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:relyapp/utils/platform_utils.dart' as platform;

/// Bridges to the native Android `AudioManager` so the fake-call voiceover can
/// be forced through the hardware earpiece (or the loudspeaker on demand).
///
/// The Kotlin side lives in `android/app/src/main/kotlin/.../MainActivity.kt`
/// and sets `MODE_IN_COMMUNICATION` + `isSpeakerphoneOn`. On every other
/// platform this is a harmless no-op.
class AudioRoutingService {
  AudioRoutingService._();

  static final AudioRoutingService instance = AudioRoutingService._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.relyapp/audio_routing',
  );

  static bool get _isAndroid => !kIsWeb && platform.isAndroid;

  Future<bool> routeToEarpiece() => _invoke('routeToEarpiece');

  Future<bool> routeToSpeaker() => _invoke('routeToSpeaker');

  Future<bool> reset() => _invoke('resetRouting');

  /// Switches the active call between earpiece (`false`) and loudspeaker
  /// (`true`). Returns `false` when the platform has no such route.
  Future<bool> setSpeaker(bool enabled) {
    if (!_isAndroid) return Future<bool>.value(false);
    return _invoke(enabled ? 'routeToSpeaker' : 'routeToEarpiece');
  }

  Future<bool> _invoke(String method) async {
    if (!_isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>(method);
      return result ?? true;
    } on PlatformException catch (e) {
      debugPrint('AudioRoutingService: $method failed: ${e.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
