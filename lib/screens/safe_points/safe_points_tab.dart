import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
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

  @override
  void initState() {
    super.initState();
    _loadSafePoints();
  }

  Future<void> _loadSafePoints() async {
    setState(() => _loading = true);
    final res = await _safePointsService.findNearbySafePoints();
    if (!mounted) return;
    setState(() {
      _location = res.location;
      _points = res.points;
      _isOfflineFallback = res.isOfflineFallback;
      _selectedPointId = res.points.isNotEmpty ? res.points.first.id : null;
      _loading = false;
    });
  }

  List<SafePoint> get _filteredPoints {
    if (_filter == null) return _points;
    return _points.where((p) => p.type == _filter).toList();
  }

  @override
  Widget build(BuildContext context) {
    final visiblePoints = _filteredPoints;

    return Column(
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
                          : '${_location!.statusLabel} • ${_isOfflineFallback ? 'Curated Fallback' : 'OpenStreetMap Live'}',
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
                onPressed: _loadSafePoints,
                icon: const Icon(Icons.refresh, color: Color(0xFFFF1E00)),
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
                onTap: () => setState(() => _filter = SafePointType.police),
              ),
              _FilterChipButton(
                label: 'Hospitals',
                selected: _filter == SafePointType.hospital,
                onTap: () => setState(() => _filter = SafePointType.hospital),
              ),
            ],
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
              onSelectPoint: (id) => setState(() => _selectedPointId = id),
            ),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFFFF1E00)),
                )
              : visiblePoints.isEmpty
                  ? Center(
                      child: Text(
                        'No matching safe points found nearby.',
                        style: GoogleFonts.montserrat(color: Colors.white70),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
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
                                  : const Color(0xFFFF1E00)
                                      .withValues(alpha: 0.2),
                              child: Icon(
                                isPolice
                                    ? Icons.local_police
                                    : Icons.local_hospital,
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
                                    onPressed: () => _emergencyService
                                        .callPhoneNumber(p.phone!),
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

class _SafePointRadarMap extends StatelessWidget {
  const _SafePointRadarMap({
    required this.origin,
    required this.points,
    required this.selectedId,
    required this.onSelectPoint,
  });

  final LocationResult origin;
  final List<SafePoint> points;
  final String? selectedId;
  final ValueChanged<String> onSelectPoint;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 190,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF121214),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final center = Offset(
            constraints.maxWidth / 2,
            constraints.maxHeight / 2,
          );
          final maxRadius =
              math.min(constraints.maxWidth, constraints.maxHeight) * 0.42;
          final maxDist = points.fold<double>(
            1500,
            (prev, p) => math.max(prev, p.distanceMeters),
          );

          return Stack(
            children: [
              CustomPaint(
                size: Size(constraints.maxWidth, constraints.maxHeight),
                painter: _RadarGridPainter(),
              ),
              // Origin marker (user)
              Positioned(
                left: center.dx - 10,
                top: center.dy - 10,
                child: Container(
                  width: 20,
                  height: 20,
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
              ...points.take(10).map((p) {
                final dLat = p.latitude - origin.latitude;
                final dLon = p.longitude - origin.longitude;
                final angle = math.atan2(-dLat, dLon);
                final normDist =
                    (p.distanceMeters / maxDist).clamp(0.18, 1.0) * maxRadius;
                final dx = center.dx + math.cos(angle) * normDist;
                final dy = center.dy + math.sin(angle) * normDist;
                final selected = p.id == selectedId;
                final isPolice = p.type == SafePointType.police;

                return Positioned(
                  left: dx - 14,
                  top: dy - 14,
                  child: GestureDetector(
                    onTap: () => onSelectPoint(p.id),
                    child: Tooltip(
                      message: '${p.name} (${p.formattedDistance})',
                      child: Container(
                        width: 28,
                        height: 28,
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
                          isPolice ? Icons.local_police : Icons.local_hospital,
                          color: Colors.white,
                          size: 15,
                        ),
                      ),
                    ),
                  ),
                );
              }),
              Positioned(
                right: 10,
                bottom: 8,
                child: Text(
                  'YOU • ${origin.formattedCoords}',
                  style: GoogleFonts.montserrat(
                    color: Colors.white38,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RadarGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) * 0.44;
    final ringPaint = Paint()
      ..color = Colors.white10
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (final factor in [0.33, 0.66, 1.0]) {
      canvas.drawCircle(center, maxR * factor, ringPaint);
    }

    canvas.drawLine(
      Offset(center.dx, 10),
      Offset(center.dx, size.height - 10),
      ringPaint,
    );
    canvas.drawLine(
      Offset(10, center.dy),
      Offset(size.width - 10, center.dy),
      ringPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
