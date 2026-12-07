import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:relyapp/services/location_service.dart';

enum SafePointType { police, hospital }

class SafePoint {
  const SafePoint({
    required this.id,
    required this.name,
    required this.type,
    required this.latitude,
    required this.longitude,
    required this.distanceMeters,
    required this.address,
    this.phone,
  });

  final String id;
  final String name;
  final SafePointType type;
  final double latitude;
  final double longitude;
  final double distanceMeters;
  final String address;
  final String? phone;

  String get formattedDistance {
    if (distanceMeters < 1000) {
      return '${distanceMeters.round()} m';
    }
    return '${(distanceMeters / 1000).toStringAsFixed(1)} km';
  }

  String get openStreetMapUrl =>
      'https://www.openstreetmap.org/?mlat=$latitude&mlon=$longitude#map=17/$latitude/$longitude';
}

/// Fetches nearby verified safe points (police stations, hospitals) using
/// OpenStreetMap Overpass API with offline fallback relative to user coordinates.
class SafePointsService {
  SafePointsService({
    LocationService? locationService,
    http.Client? httpClient,
  })  : _locationService = locationService ?? LocationService(),
        _httpClient = httpClient ?? http.Client();

  final LocationService _locationService;
  final http.Client _httpClient;

  /// [radiusKm] is the custom search radius, clamped to the supported
  /// 5–100 km range, and is sent to Overpass plus enforced locally.
  Future<({LocationResult location, List<SafePoint> points, bool isOfflineFallback})>
      findNearbySafePoints({double radiusKm = 5.0}) async {
    final location = await _locationService.getCurrentLocation();
    final radius = radiusKm.clamp(5.0, 100.0);
    final radiusMeters = (radius * 1000).round();

    try {
      final query = '''
[out:json][timeout:8];
(
  node["amenity"="police"](around:$radiusMeters,${location.latitude},${location.longitude});
  way["amenity"="police"](around:$radiusMeters,${location.latitude},${location.longitude});
  node["amenity"="hospital"](around:$radiusMeters,${location.latitude},${location.longitude});
  way["amenity"="hospital"](around:$radiusMeters,${location.latitude},${location.longitude});
);
out center 60;
''';
      final response = await _httpClient
          .post(
            Uri.parse('https://overpass-api.de/api/interpreter'),
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: {'data': query},
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final elements = (decoded['elements'] as List<dynamic>?) ?? [];
        final parsed = <SafePoint>[];

        for (final el in elements) {
          if (el is! Map<String, dynamic>) continue;
          final tags = (el['tags'] as Map<String, dynamic>?) ?? {};
          final amenity = (tags['amenity'] ?? '').toString();
          final type = amenity == 'police'
              ? SafePointType.police
              : SafePointType.hospital;

          final double? lat = (el['lat'] as num?)?.toDouble() ??
              (el['center']?['lat'] as num?)?.toDouble();
          final double? lon = (el['lon'] as num?)?.toDouble() ??
              (el['center']?['lon'] as num?)?.toDouble();
          if (lat == null || lon == null) continue;

          final name = (tags['name'] ??
                  (type == SafePointType.police
                      ? 'Police Station'
                      : 'Medical Center / Hospital'))
              .toString();
          final street = (tags['addr:street'] ?? '').toString();
          final city = (tags['addr:city'] ?? '').toString();
          final addressParts = [street, city].where((s) => s.isNotEmpty).toList();
          final address = addressParts.isNotEmpty
              ? addressParts.join(', ')
              : 'OpenStreetMap Verified Facility';

          final dist = _locationService.distanceMeters(
            location.latitude,
            location.longitude,
            lat,
            lon,
          );

          parsed.add(
            SafePoint(
              id: '${el['type']}_${el['id']}',
              name: name,
              type: type,
              latitude: lat,
              longitude: lon,
              distanceMeters: dist,
              address: address,
              phone: tags['phone']?.toString(),
            ),
          );
        }

        if (parsed.isNotEmpty) {
          // Keep only facilities inside the requested custom radius, even if
          // Overpass returns a wider default window.
          parsed.removeWhere((p) => p.distanceMeters > radiusMeters);
        }

        if (parsed.isNotEmpty) {
          parsed.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
          return (
            location: location,
            points: parsed,
            isOfflineFallback: false,
          );
        }
      }
    } catch (_) {
      // Fall back cleanly if Overpass is unreachable or offline.
    }

    final fallbackPoints =
        _buildFallbackPoints(location, radiusKm: radiusMeters / 1000);
    return (
      location: location,
      points: fallbackPoints,
      isOfflineFallback: true,
    );
  }

  List<SafePoint> _buildFallbackPoints(
    LocationResult origin, {
    required double radiusKm,
  }) {
    // Curated offline samples spread across the full 5–100 km range so the
    // radius slider still demonstrates live filtering without network access.
    final samples = [
      (
        id: 'fb_police_1',
        name: 'Central Police Station',
        type: SafePointType.police,
        distanceKm: 2.5,
        bearingDeg: 35.0,
        address: 'Emergency Dispatch • Dial 15',
        phone: '15',
      ),
      (
        id: 'fb_hospital_1',
        name: 'City Emergency Hospital',
        type: SafePointType.hospital,
        distanceKm: 4.2,
        bearingDeg: 110.0,
        address: '24/7 Trauma & Emergency • Dial 1122',
        phone: '1122',
      ),
      (
        id: 'fb_police_2',
        name: 'Main Boulevard Safety Post',
        type: SafePointType.police,
        distanceKm: 7.8,
        bearingDeg: 200.0,
        address: 'Main Boulevard Checkpoint',
        phone: '15',
      ),
      (
        id: 'fb_hospital_2',
        name: 'District General Hospital',
        type: SafePointType.hospital,
        distanceKm: 13.5,
        bearingDeg: 280.0,
        address: '24h Urgent Care Center • Dial 1122',
        phone: '1122',
      ),
      (
        id: 'fb_police_3',
        name: 'Highway Patrol Checkpoint',
        type: SafePointType.police,
        distanceKm: 22.0,
        bearingDeg: 75.0,
        address: 'Ring Road Interchange',
        phone: '15',
      ),
      (
        id: 'fb_hospital_3',
        name: 'Regional Trauma Center',
        type: SafePointType.hospital,
        distanceKm: 38.0,
        bearingDeg: 320.0,
        address: 'Regional Health Authority • Dial 1122',
        phone: '1122',
      ),
      (
        id: 'fb_police_4',
        name: 'Cantt Police Station',
        type: SafePointType.police,
        distanceKm: 61.0,
        bearingDeg: 145.0,
        address: 'Cantt District • Dial 15',
        phone: '15',
      ),
      (
        id: 'fb_hospital_4',
        name: 'Cantt Medical Complex',
        type: SafePointType.hospital,
        distanceKm: 84.0,
        bearingDeg: 240.0,
        address: 'Cantt Medical District • Dial 1122',
        phone: '1122',
      ),
    ];

    final latRad = origin.latitude * (math.pi / 180);
    final cosLat = math.cos(latRad).abs().clamp(0.1, 1.0);
    final radiusMeters = radiusKm * 1000;

    final list = <SafePoint>[];
    for (final s in samples) {
      final bearing = s.bearingDeg * (math.pi / 180);
      final dLat = (s.distanceKm / 111.32) * math.cos(bearing);
      final dLon = (s.distanceKm / (111.32 * cosLat)) * math.sin(bearing);
      final lat = origin.latitude + dLat;
      final lon = origin.longitude + dLon;
      final dist = _locationService.distanceMeters(
        origin.latitude,
        origin.longitude,
        lat,
        lon,
      );
      if (dist > radiusMeters) continue;
      list.add(
        SafePoint(
          id: s.id,
          name: s.name,
          type: s.type,
          latitude: lat,
          longitude: lon,
          distanceMeters: dist,
          address: s.address,
          phone: s.phone,
        ),
      );
    }

    list.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return list;
  }
}
