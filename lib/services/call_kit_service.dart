import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';

/// Result of trying to present the native incoming-call experience.
class CallKitLaunchResult {
  const CallKitLaunchResult({required this.id, required this.shown});

  final String id;
  final bool shown;
}

/// Thin wrapper around flutter_callkit_incoming.
///
/// The native ConnectionService/CallKit UI is only available on Android and
/// iOS. Every call is guarded so desktop builds can still use the in-app
/// fallback dialer without throwing MissingPluginException.
class CallKitService {
  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Stream<CallEvent?> get events => FlutterCallkitIncoming.onEvent;

  String createCallId() => _uuidV4();

  Future<CallKitLaunchResult> showIncomingCall({
    required String id,
    required String callerName,
    required String? handle,
  }) async {
    if (!isSupported) {
      return CallKitLaunchResult(id: id, shown: false);
    }

    try {
      await _requestPermissions();

      final params = CallKitParams(
        id: id,
        nameCaller: callerName,
        appName: 'Rely',
        handle: handle,
        type: 0,
        duration: 45000,
        extra: const <String, dynamic>{'relyFakeCall': true},
        missedCallNotification: const NotificationParams(
          showNotification: false,
          isShowCallback: false,
        ),
        android: const AndroidParams(
          isCustomNotification: true,
          isCustomSmallExNotification: true,
          isShowLogo: false,
          isShowCallID: false,
          ringtonePath: 'system_ringtone_default',
          backgroundColor: '#0D1117',
          actionColor: '#2ECC71',
          textColor: '#FFFFFF',
          incomingCallNotificationChannelName: 'Incoming calls',
          missedCallNotificationChannelName: 'Missed calls',
          isShowFullLockedScreen: true,
          isImportant: true,
          isBot: false,
          isFullScreen: true,
          textAccept: 'Answer',
          textDecline: 'Decline',
        ),
        ios: const IOSParams(
          iconName: 'AppIcon',
          handleType: 'number',
          supportsVideo: false,
          maximumCallGroups: 2,
          maximumCallsPerCallGroup: 1,
          audioSessionMode: 'voiceChat',
          audioSessionActive: true,
          ringtonePath: 'system_ringtone_default',
        ),
      );

      await FlutterCallkitIncoming.showCallkitIncoming(params);
      return CallKitLaunchResult(id: id, shown: true);
    } catch (e) {
      debugPrint('CallKitService: native call UI unavailable: $e');
      return CallKitLaunchResult(id: id, shown: false);
    }
  }

  Future<void> setConnected(String id) async {
    if (!isSupported) return;
    try {
      await FlutterCallkitIncoming.setCallConnected(id);
    } catch (_) {
      // Native call state is cosmetic for the fake-call flow.
    }
  }

  Future<void> setMuted(String id, bool muted) async {
    if (!isSupported) return;
    try {
      await FlutterCallkitIncoming.muteCall(id, isMuted: muted);
    } catch (_) {
      // iOS-only cosmetic update.
    }
  }

  Future<void> endCall(String id) async {
    if (!isSupported) return;
    try {
      await FlutterCallkitIncoming.endCall(id);
    } catch (_) {
      // The in-app screen still handles teardown.
    }
  }

  Future<void> _requestPermissions() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;

    try {
      await FlutterCallkitIncoming.requestNotificationPermission(
        <String, dynamic>{
          'title': 'Allow call notifications',
          'rationaleMessagePermission': 'Rely needs notification permission to show a realistic incoming call, including on the lock screen.',
          'postNotificationMessageRequired':
              'Allow notifications to see incoming calls.',
        },
      );
    } catch (_) {
      // Older Android versions do not need runtime notification permission.
    }

    try {
      final canUseFullScreen =
          await FlutterCallkitIncoming.canUseFullScreenIntent();
      if (canUseFullScreen != true) {
        await FlutterCallkitIncoming.requestFullIntentPermission();
      }
    } catch (_) {
      // Full-screen intent settings are not available on every OEM build.
    }
  }

  static String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;

    String hex(int byte) => byte.toRadixString(16).padLeft(2, '0');
    final value = bytes.map(hex).join();
    return '${value.substring(0, 8)}-${value.substring(8, 12)}-'
        '${value.substring(12, 16)}-${value.substring(16, 20)}-'
        '${value.substring(20)}';
  }
}
