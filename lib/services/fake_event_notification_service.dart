import 'dart:async';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:relyapp/services/response_service.dart';
import 'package:relyapp/utils/platform_utils.dart' as platform;

/// Posts the maximum-priority full-screen alert for a scheduled fake call,
/// message, or reminder.
///
/// The alert is intentionally separate from [CheckInNotificationService] so a
/// Check-In expiry and a scheduled fake event can never cancel each other.
/// Android launches the Rely activity over the lock screen when the
/// full-screen intent is allowed; the native screen-wake bridge then keeps the
/// display on until the event is dismissed.
class FakeEventNotificationService {
  FakeEventNotificationService._();

  static final FakeEventNotificationService instance =
      FakeEventNotificationService._();

  static const int _callNotificationId = 7401;
  static const int _messageNotificationId = 7402;
  static const int _reminderNotificationId = 7403;

  static const String _callChannelId = 'rely_fake_call';
  static const String _messageChannelId = 'rely_fake_message';
  static const String _reminderChannelId = 'rely_fake_reminder';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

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
      await _plugin.initialize(settings: settings);

      final android = _android;
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _callChannelId,
          'Scheduled Fake Calls',
          description: 'Full-screen incoming fake calls over the lock screen.',
          importance: Importance.max,
          playSound: false,
          enableVibration: false,
        ),
      );
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _messageChannelId,
          'Scheduled Fake Messages',
          description: 'Full-screen fake message alerts over the lock screen.',
          importance: Importance.max,
          playSound: false,
          enableVibration: false,
        ),
      );
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _reminderChannelId,
          'Scheduled Fake Reminders',
          description: 'Full-screen fake reminder alerts over the lock screen.',
          importance: Importance.max,
          playSound: false,
          enableVibration: false,
        ),
      );

      _initialized = true;
      unawaited(_requestPermissions(android));
    } catch (e) {
      debugPrint('FakeEventNotificationService: initialize failed: $e');
    }
  }

  Future<void> _requestPermissions(
    AndroidFlutterLocalNotificationsPlugin? android,
  ) async {
    try {
      await android?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('FakeEventNotificationService: notification permission: $e');
    }
    try {
      await android?.requestFullScreenIntentPermission();
    } catch (e) {
      debugPrint(
        'FakeEventNotificationService: full-screen permission: $e',
      );
    }
  }

  /// Shows the alert that wakes the lock screen for a triggered event.
  ///
  /// The system ringtone/notification/alarm is played by SystemSoundService
  /// (or CallAudioService) so the notification channel itself stays silent.
  Future<void> showTriggeredEvent({
    required UncertaintyFormat format,
    required String callerName,
    required String body,
  }) async {
    if (!isSupported) return;
    if (!_initialized) await initialize();
    if (!_initialized) return;

    final (int id, String channelId, String channelName, AndroidNotificationCategory category) =
        switch (format) {
          UncertaintyFormat.call => (
            _callNotificationId,
            _callChannelId,
            'Scheduled Fake Calls',
            AndroidNotificationCategory.call,
          ),
          UncertaintyFormat.message => (
            _messageNotificationId,
            _messageChannelId,
            'Scheduled Fake Messages',
            AndroidNotificationCategory.message,
          ),
          UncertaintyFormat.reminder => (
            _reminderNotificationId,
            _reminderChannelId,
            'Scheduled Fake Reminders',
            AndroidNotificationCategory.alarm,
          ),
        };

    final title = switch (format) {
      UncertaintyFormat.call => 'Incoming call • $callerName',
      UncertaintyFormat.message => 'New message • $callerName',
      UncertaintyFormat.reminder => 'Reminder • $callerName',
    };

    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: 'fake_event_${format.name}',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription:
                'Full-screen fake event alert shown over the lock screen.',
            importance: Importance.max,
            priority: Priority.max,
            visibility: NotificationVisibility.public,
            fullScreenIntent: true,
            category: category,
            playSound: false,
            enableVibration: false,
            ongoing: format == UncertaintyFormat.call,
            autoCancel: true,
            onlyAlertOnce: true,
            showWhen: true,
            color: const Color(0xFFFF1E00),
          ),
        ),
      );
    } catch (e) {
      debugPrint('FakeEventNotificationService: alert failed: $e');
    }
  }

  Future<void> cancel(UncertaintyFormat format) async {
    if (!isSupported || !_initialized) return;
    final id = switch (format) {
      UncertaintyFormat.call => _callNotificationId,
      UncertaintyFormat.message => _messageNotificationId,
      UncertaintyFormat.reminder => _reminderNotificationId,
    };
    try {
      await _plugin.cancel(id: id);
    } catch (e) {
      debugPrint('FakeEventNotificationService: cancel failed: $e');
    }
  }
}
