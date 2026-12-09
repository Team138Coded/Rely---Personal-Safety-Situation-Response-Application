/// Delay presets for the fake call / message / reminder launcher.
///
/// A user can lock or pocket the phone and let the event appear naturally
/// after the selected countdown instead of opening instantly.
class FakeEventDelay {
  const FakeEventDelay(this.label, this.duration);

  final String label;
  final Duration duration;

  static const FakeEventDelay now = FakeEventDelay('Now', Duration.zero);
  static const FakeEventDelay tenSeconds = FakeEventDelay(
    '10s',
    Duration(seconds: 10),
  );
  static const FakeEventDelay thirtySeconds = FakeEventDelay(
    '30s',
    Duration(seconds: 30),
  );
  static const FakeEventDelay oneMinute = FakeEventDelay(
    '1m',
    Duration(minutes: 1),
  );
  static const FakeEventDelay fiveMinutes = FakeEventDelay(
    '5m',
    Duration(minutes: 5),
  );

  static const List<FakeEventDelay> presets = [
    now,
    tenSeconds,
    thirtySeconds,
    oneMinute,
    fiveMinutes,
  ];

  /// Compact label such as `Now`, `30s`, `1m`, `1m 20s`, or `1h 5m`.
  static String format(Duration duration) {
    if (duration <= Duration.zero) return 'Now';
    final totalSeconds = duration.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return seconds == 0
          ? '${hours}h ${minutes}m'
          : '${hours}h ${minutes}m ${seconds}s';
    }
    if (minutes > 0) {
      return seconds == 0 ? '${minutes}m' : '${minutes}m ${seconds}s';
    }
    return '${seconds}s';
  }

  /// `mm:ss` countdown shown while waiting for the event to trigger.
  static String countdown(Duration duration) {
    final safe = duration.isNegative ? Duration.zero : duration;
    final totalSeconds = safe.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) return '${hours.toString().padLeft(2, '0')}:$mm:$ss';
    return '$mm:$ss';
  }
}
