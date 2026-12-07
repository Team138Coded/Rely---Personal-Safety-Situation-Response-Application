import 'package:shared_preferences/shared_preferences.dart';
import 'package:relyapp/utils/env_utils.dart';

class AppSettings {
  const AppSettings({
    this.sosCountdownSeconds = 5,
    this.emergencyNumber = '1122',
    this.autoCallOnEscalation = false,
    this.checkInRemindersEnabled = true,
    this.soundAlertsEnabled = true,
    this.duressPinEnabled = false,
    this.duressPin = '',
    this.normalPin = '1234',
    this.demoModeEnabled = true,
    this.demoTestNumber = '03001234567',
  });

  final int sosCountdownSeconds;
  final String emergencyNumber;
  final bool autoCallOnEscalation;
  final bool checkInRemindersEnabled;
  final bool soundAlertsEnabled;
  final bool duressPinEnabled;
  final String duressPin;
  final String normalPin;
  final bool demoModeEnabled;
  final String demoTestNumber;

  AppSettings copyWith({
    int? sosCountdownSeconds,
    String? emergencyNumber,
    bool? autoCallOnEscalation,
    bool? checkInRemindersEnabled,
    bool? soundAlertsEnabled,
    bool? duressPinEnabled,
    String? duressPin,
    String? normalPin,
    bool? demoModeEnabled,
    String? demoTestNumber,
  }) {
    return AppSettings(
      sosCountdownSeconds: sosCountdownSeconds ?? this.sosCountdownSeconds,
      emergencyNumber: emergencyNumber ?? this.emergencyNumber,
      autoCallOnEscalation: autoCallOnEscalation ?? this.autoCallOnEscalation,
      checkInRemindersEnabled:
          checkInRemindersEnabled ?? this.checkInRemindersEnabled,
      soundAlertsEnabled: soundAlertsEnabled ?? this.soundAlertsEnabled,
      duressPinEnabled: duressPinEnabled ?? this.duressPinEnabled,
      duressPin: duressPin ?? this.duressPin,
      normalPin: normalPin ?? this.normalPin,
      demoModeEnabled: demoModeEnabled ?? this.demoModeEnabled,
      demoTestNumber: demoTestNumber ?? this.demoTestNumber,
    );
  }
}

/// Persists safety, SOS countdown, notification, and Duress PIN preferences locally.
class SettingsService {
  static const _kSosCountdown = 'rely_sos_countdown';
  static const _kEmergencyNumber = 'rely_emergency_number';
  static const _kAutoCall = 'rely_auto_call';
  static const _kCheckInReminders = 'rely_checkin_reminders';
  static const _kSoundAlerts = 'rely_sound_alerts';
  static const _kDuressEnabled = 'rely_duress_enabled';
  static const _kDuressPin = 'rely_duress_pin';
  static const _kNormalPin = 'rely_normal_pin';
  static const _kDemoMode = 'rely_demo_mode';
  static const _kDemoTestNumber = 'rely_demo_test_number';

  Future<AppSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return AppSettings(
        sosCountdownSeconds: prefs.getInt(_kSosCountdown) ?? 5,
        emergencyNumber: prefs.getString(_kEmergencyNumber) ?? '1122',
        autoCallOnEscalation: prefs.getBool(_kAutoCall) ?? false,
        checkInRemindersEnabled: prefs.getBool(_kCheckInReminders) ?? true,
        soundAlertsEnabled: prefs.getBool(_kSoundAlerts) ?? true,
        duressPinEnabled: prefs.getBool(_kDuressEnabled) ?? false,
        duressPin: prefs.getString(_kDuressPin) ?? '',
        normalPin: prefs.getString(_kNormalPin) ?? '1234',
        demoModeEnabled: prefs.getBool(_kDemoMode) ?? true,
        demoTestNumber:
            prefs.getString(_kDemoTestNumber) ??
            Env.demoContact ??
            '03001234567',
      );
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kSosCountdown, settings.sosCountdownSeconds);
    await prefs.setString(_kEmergencyNumber, settings.emergencyNumber);
    await prefs.setBool(_kAutoCall, settings.autoCallOnEscalation);
    await prefs.setBool(_kCheckInReminders, settings.checkInRemindersEnabled);
    await prefs.setBool(_kSoundAlerts, settings.soundAlertsEnabled);
    await prefs.setBool(_kDuressEnabled, settings.duressPinEnabled);
    await prefs.setString(_kDuressPin, settings.duressPin);
    await prefs.setString(_kNormalPin, settings.normalPin);
    await prefs.setBool(_kDemoMode, settings.demoModeEnabled);
    await prefs.setString(_kDemoTestNumber, settings.demoTestNumber);
  }
}
