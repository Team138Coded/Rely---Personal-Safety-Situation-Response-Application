import 'dart:convert';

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

  Future<({LocationResult location, List<SafePoint> points, bool isOfflineFallback})>
      findNearbySafePoints() async {
    final location = await _locationService.getCurrentLocation();

    try {
      final query = '''
[out:json][timeout:8];
(
  node["amenity"="police"](around:5000,${location.latitude},${location.longitude});
  way["amenity"="police"](around:5000,${location.latitude},${location.longitude});
  node["amenity"="hospital"](around:5000,${location.latitude},${location.longitude});
  way["amenity"="hospital"](around:5000,${location.latitude},${location.longitude});
);
out center 25;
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

    final fallbackPoints = _buildFallbackPoints(location);
    return (
      location: location,
      points: fallbackPoints,
      isOfflineFallback: true,
    );
  }

  List<SafePoint> _buildFallbackPoints(LocationResult origin) {
    final samples = [
      (
        id: 'fb_police_1',
        name: 'Nearest Police Station (15)',
        type: SafePointType.police,
        dLat: 0.0055,
        dLon: 0.0042,
        address: 'Emergency Dispatch • Dial 15',
        phone: '15',
      ),
      (
        id: 'fb_hospital_1',
        name: 'Emergency Medical Hospital',
        type: SafePointType.hospital,
        dLat: -0.0048,
        dLon: 0.0061,
        address: '24/7 Trauma & Emergency • Dial 1122',
        phone: '1122',
      ),
      (
        id: 'fb_police_2',
        name: 'City Traffic & Safety Post',
        type: SafePointType.police,
        dLat: -0.0085,
        dLon: -0.0052,
        address: 'Main Boulevard Checkpoint',
        phone: '15',
      ),
      (
        id: 'fb_hospital_2',
        name: 'General Community Clinic',
        type: SafePointType.hospital,
        dLat: 0.0092,
        dLon: -0.0038,
        address: '24h Urgent Care Center',
        phone: '1122',
      ),
    ];

    final list = samples.map((s) {
      final lat = origin.latitude + s.dLat;
      final lon = origin.longitude + s.dLon;
      return SafePoint(
        id: s.id,
        name: s.name,
        type: s.type,
        latitude: lat,
        longitude: lon,
        distanceMeters: _locationService.distanceMeters(
          origin.latitude,
          origin.longitude,
          lat,
          lon,
        ),
        address: s.address,
        phone: s.phone,
      );
    }).toList();

    list.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return list;
  }
}
