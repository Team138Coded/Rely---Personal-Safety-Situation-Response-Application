import 'package:geolocator/geolocator.dart';

class LocationResult {
  const LocationResult({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.isFallback,
    required this.statusLabel,
    required this.timestamp,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final bool isFallback;
  final String statusLabel;
  final DateTime timestamp;

  String get formattedCoords =>
      '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

  String get openStreetMapUrl =>
      'https://www.openstreetmap.org/?mlat=$latitude&mlon=$longitude#map=16/$latitude/$longitude';

  /// Google Maps pin link used in SOS / demo location SMS messages.
  String get googleMapsUrl =>
      'https://maps.google.com/?q=${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}';
}

/// Provides GPS location with safe fallbacks when permissions or hardware are unavailable.
class LocationService {
  static const double _defaultLat = 33.7483; // COMSATS Wah area fallback
  static const double _defaultLng = 72.7867;

  Future<LocationResult> getCurrentLocation() async {
    final now = DateTime.now();
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return await _lastKnownOrFallback(
          now,
          'Location services disabled; using fallback coordinates',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return await _lastKnownOrFallback(
          now,
          'Location permission denied; using fallback coordinates',
        );
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );
      return LocationResult(
        latitude: pos.latitude,
        longitude: pos.longitude,
        accuracyMeters: pos.accuracy,
        isFallback: false,
        statusLabel: 'Live GPS fix (±${pos.accuracy.round()} m)',
        timestamp: now,
      );
    } catch (_) {
      return await _lastKnownOrFallback(
        now,
        'GPS unavailable; using last known or default coordinates',
      );
    }
  }

  Future<LocationResult> _lastKnownOrFallback(DateTime now, String reason) async {
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) {
        return LocationResult(
          latitude: last.latitude,
          longitude: last.longitude,
          accuracyMeters: last.accuracy,
          isFallback: true,
          statusLabel: 'Last known location',
          timestamp: now,
        );
      }
    } catch (_) {
      // Ignore on unsupported platforms (e.g. web/tests) and use default fallback.
    }
    return LocationResult(
      latitude: _defaultLat,
      longitude: _defaultLng,
      accuracyMeters: 0,
      isFallback: true,
      statusLabel: reason,
      timestamp: now,
    );
  }

  double distanceMeters(
    double startLat,
    double startLng,
    double endLat,
    double endLng,
  ) {
    return Geolocator.distanceBetween(startLat, startLng, endLat, endLng);
  }
}
