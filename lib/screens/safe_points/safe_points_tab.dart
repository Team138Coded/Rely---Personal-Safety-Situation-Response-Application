import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';
import 'package:relyapp/services/emergency_service.dart';
import 'package:relyapp/services/location_service.dart';
import 'package:relyapp/services/safe_points_service.dart';
import 'package:url_launcher/url_launcher.dart';

class SafePointsTab extends StatefulWidget {
  const SafePointsTab({super.key});

  @override
  State<SafePointsTab> createState() => _SafePointsTabState();
}

class _SafePointsTabState extends State<SafePointsTab> {
  final SafePointsService _safePointsService = SafePointsService();
  final EmergencyService _emergencyService = EmergencyService();

  LocationResult? _location;
  List<SafePoint> _points = [];
  SafePointType? _filter;
  String? _selectedPointId;
  bool _isOfflineFallback = false;
  bool _loading = true;
  double _radiusKm = 5.0;

  static const List<int> _radiusPresets = [5, 15, 25, 50, 100];

  /// Widest supported custom radius. Every fetch caches this full window so
  /// the slider and presets can filter locally between 5 km and 100 km
  /// without another network round-trip.
  static const double _maxRadiusKm = 100;

  @override
  void initState() {
    super.initState();
    _loadSafePoints();
  }

  Future<void> _loadSafePoints() async {
    if (_location == null && !_loading) {
      setState(() => _loading = true);
    }
    // Always query the widest supported window; narrower radii are applied
    // instantly by [_filteredPoints] so moving the slider never discards
    // checkpoints that lie outside the previously selected radius.
    final res = await _safePointsService.findNearbySafePoints(
      radiusKm: _maxRadiusKm,
    );
    if (!mounted) return;
    setState(() {
      _location = res.location;
      _points = res.points;
      _isOfflineFallback = res.isOfflineFallback;
      final visible = _filteredPoints;
      final stillVisible = visible.any((p) => p.id == _selectedPointId);
      if (!stillVisible) {
        _selectedPointId = visible.isNotEmpty ? visible.first.id : null;
      }
      _loading = false;
    });
  }

  List<SafePoint> get _filteredPoints {
    final radiusMeters = _radiusKm * 1000;
    return _points
        .where(
          (p) =>
              p.distanceMeters <= radiusMeters &&
              (_filter == null || p.type == _filter),
        )
        .toList();
  }

  void _setRadius(double value) {
    final radius = value.clamp(5.0, 100.0);
    setState(() {
      _radiusKm = radius;
      final visible = _filteredPoints;
      final stillVisible = visible.any((p) => p.id == _selectedPointId);
      if (!stillVisible) {
        _selectedPointId = visible.isNotEmpty ? visible.first.id : null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final visiblePoints = _filteredPoints;

    // One shared scroll view keeps the header, radius controls, map, and the
    // full checkpoint list moving together, so no card is clipped behind the
    // bottom navigation bar.
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Nearby Safe Points',
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            _location == null
                                ? 'Locating...'
                                : '${_location!.statusLabel} • ${_isOfflineFallback ? 'Curated Fallback' : 'OpenStreetMap Live'} • ${_radiusKm.round()} km',
                            style: GoogleFonts.montserrat(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh Safe Points',
                      onPressed: () => _loadSafePoints(),
                      icon: const Icon(
                        Icons.refresh,
                        color: Color(0xFFFF1E00),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _FilterChipButton(
                      label: 'All',
                      selected: _filter == null,
                      onTap: () => setState(() => _filter = null),
                    ),
                    _FilterChipButton(
                      label: 'Police',
                      selected: _filter == SafePointType.police,
                      onTap: () =>
                          setState(() => _filter = SafePointType.police),
                    ),
                    _FilterChipButton(
                      label: 'Hospitals',
                      selected: _filter == SafePointType.hospital,
                      onTap: () =>
                          setState(() => _filter = SafePointType.hospital),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF161616),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.radar,
                            color: Color(0xFFFF1E00),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Custom Search Radius',
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF1E00),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${_radiusKm.round()} km',
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: const Color(0xFFFF1E00),
                          inactiveTrackColor: Colors.white12,
                          thumbColor: Colors.white,
                          overlayColor: const Color(0xFFFF1E00)
                              .withValues(alpha: 0.18),
                          valueIndicatorColor: const Color(0xFFFF1E00),
                          valueIndicatorTextStyle: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: Slider(
                          value: _radiusKm,
                          min: 5.0,
                          max: 100.0,
                          divisions: 95,
                          label: '${_radiusKm.round()} km',
                          onChanged: _setRadius,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: ['5 km', '100 km']
                              .map(
                                (t) => Text(
                                  t,
                                  style: GoogleFonts.montserrat(
                                    color: Colors.white38,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _radiusPresets.map((km) {
                          final selected = _radiusKm.round() == km;
                          return _FilterChipButton(
                            label: '$km km',
                            selected: selected,
                            onTap: () => _setRadius(km.toDouble()),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 4),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (!_loading && _location != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _SafePointRadarMap(
                    origin: _location!,
                    points: visiblePoints,
                    selectedId: _selectedPointId,
                    onSelectPoint: (id) =>
                        setState(() => _selectedPointId = id),
                    radiusKm: _radiusKm,
                  ),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
        if (_loading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFFFF1E00)),
              ),
            ),
          )
        else if (visiblePoints.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 40, 24, 100),
              child: Text(
                'No matching safe points within ${_radiusKm.round()} km. Increase the radius or adjust filters.',
                textAlign: TextAlign.center,
                style: GoogleFonts.montserrat(color: Colors.white70),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
            sliver: SliverList.builder(
              itemCount: visiblePoints.length,
              itemBuilder: (context, index) {
                final p = visiblePoints[index];
                final isSelected = p.id == _selectedPointId;
                final isPolice = p.type == SafePointType.police;
                return Card(
                  color: const Color(0xFF161616),
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(
                      color: isSelected
                          ? const Color(0xFFFF1E00)
                          : Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                  child: ListTile(
                    onTap: () => setState(() => _selectedPointId = p.id),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: isPolice
                          ? Colors.blueAccent.withValues(alpha: 0.2)
                          : const Color(0xFFFF1E00).withValues(alpha: 0.2),
                      child: Icon(
                        isPolice ? Icons.local_police : Icons.local_hospital,
                        color: isPolice
                            ? Colors.lightBlueAccent
                            : const Color(0xFFFF5940),
                      ),
                    ),
                    title: Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      '${p.formattedDistance} • ${p.address}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.montserrat(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (p.phone != null && p.phone!.isNotEmpty)
                          IconButton(
                            tooltip: 'Call',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints.tightFor(
                              width: 34,
                              height: 34,
                            ),
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              Icons.call,
                              color: Colors.greenAccent,
                              size: 18,
                            ),
                            onPressed: () =>
                                _emergencyService.callPhoneNumber(p.phone!),
                          ),
                        IconButton(
                          tooltip: 'Open in OpenStreetMap',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                            width: 34,
                            height: 34,
                          ),
                          padding: EdgeInsets.zero,
                          icon: const Icon(
                            Icons.directions,
                            color: Color(0xFFFF1E00),
                            size: 18,
                          ),
                          onPressed: () => launchUrl(
                            Uri.parse(p.openStreetMapUrl),
                            mode: LaunchMode.externalApplication,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(
        label,
        style: GoogleFonts.montserrat(
          color: Colors.white,
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      selected: selected,
      selectedColor: const Color(0xFFFF1E00),
      backgroundColor: const Color(0xFF161616),
      side: BorderSide(
        color: selected ? const Color(0xFFFF1E00) : Colors.white12,
      ),
      onSelected: (_) => onTap(),
    );
  }
}

class _SafePointRadarMap extends StatefulWidget {
  const _SafePointRadarMap({
    required this.origin,
    required this.points,
    required this.selectedId,
    required this.onSelectPoint,
    required this.radiusKm,
  });

  final LocationResult origin;
  final List<SafePoint> points;
  final String? selectedId;
  final ValueChanged<String> onSelectPoint;
  final double radiusKm;

  @override
  State<_SafePointRadarMap> createState() => _SafePointRadarMapState();
}

class _SafePointRadarMapState extends State<_SafePointRadarMap> {
  final MapController _mapController = MapController();
  bool _mapReady = false;

  static const String _userAgentPackageName = 'com.rely.app';

  LatLng get _center => LatLng(widget.origin.latitude, widget.origin.longitude);

  /// Chooses a zoom level that fits the selected kilometre radius inside the
  /// map capsule, so the circle overlay always matches the slider value.
  static double _zoomForRadius(double radiusKm, double latitude) {
    const visibleDiameterPx = 170.0;
    final metersPerPixel = (radiusKm * 2000) / visibleDiameterPx;
    final base =
        156543.03392 *
        math.cos(latitude * (math.pi / 180)).abs().clamp(0.1, 1.0);
    final zoom = math.log(base / metersPerPixel) / math.ln2;
    return zoom.clamp(3.0, 17.5);
  }

  void _recenter() {
    if (!_mapReady) return;
    _mapController.move(
      _center,
      _zoomForRadius(widget.radiusKm, widget.origin.latitude),
    );
  }

  @override
  void didUpdateWidget(covariant _SafePointRadarMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.radiusKm != widget.radiusKm ||
        oldWidget.origin.latitude != widget.origin.latitude ||
        oldWidget.origin.longitude != widget.origin.longitude) {
      // Defer the controller move until after this frame: moving the map
      // synchronously here can rebuild the map while its parent is building.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _recenter();
      });
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 240,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF121214),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _center,
              initialZoom: _zoomForRadius(
                widget.radiusKm,
                widget.origin.latitude,
              ),
              minZoom: 3,
              maxZoom: 18,
              backgroundColor: const Color(0xFF121214),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all,
              ),
              onMapReady: () {
                _mapReady = true;
              },
            ),
            children: [
              // Standard OpenStreetMap tiles (no API key / watermark), wrapped
              // in flutter_map's inversion filter to keep the OLED-dark look.
              TileLayer(
                urlTemplate:
                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: _userAgentPackageName,
                maxNativeZoom: 19,
                tileBuilder: darkModeTileBuilder,
              ),
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: _center,
                    radius: widget.radiusKm * 1000,
                    useRadiusInMeter: true,
                    color: const Color(0x33FF1E00),
                    borderColor: const Color(0xFFFF1E00),
                    borderStrokeWidth: 2,
                  ),
                ],
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: _center,
                    width: 26,
                    height: 26,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFFF1E00),
                          width: 3,
                        ),
                      ),
                    ),
                  ),
                  ...widget.points.take(60).map((p) {
                    final selected = p.id == widget.selectedId;
                    final isPolice = p.type == SafePointType.police;
                    return Marker(
                      point: LatLng(p.latitude, p.longitude),
                      width: 34,
                      height: 34,
                      child: GestureDetector(
                        onTap: () => widget.onSelectPoint(p.id),
                        child: Tooltip(
                          message: '${p.name} (${p.formattedDistance})',
                          child: Container(
                            decoration: BoxDecoration(
                              color: isPolice
                                  ? Colors.blue.shade700
                                  : const Color(0xFFFF1E00),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected ? Colors.white : Colors.black,
                                width: selected ? 2.5 : 1.5,
                              ),
                            ),
                            child: Icon(
                              isPolice
                                  ? Icons.local_police
                                  : Icons.local_hospital,
                              color: Colors.white,
                              size: 17,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ],
          ),
          Positioned(
            left: 8,
            top: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFF1E00),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${widget.radiusKm.round()} KM',
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ),
          Positioned(
            right: 8,
            bottom: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '© OpenStreetMap contributors',
                style: GoogleFonts.montserrat(
                  color: Colors.white54,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
