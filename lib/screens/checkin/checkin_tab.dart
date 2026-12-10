import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/services/checkin_notification_service.dart';
import 'package:relyapp/services/checkin_service.dart';
import 'package:relyapp/services/sms_sender_background.dart';

class CheckInTab extends StatefulWidget {
  const CheckInTab({super.key, required this.onTriggerSos});

  final VoidCallback onTriggerSos;

  @override
  State<CheckInTab> createState() => _CheckInTabState();
}

class _CheckInTabState extends State<CheckInTab> {
  final _noteController = TextEditingController();
  final CheckInService _checkInService = CheckInService.instance;
  int _selectedSeconds = 300; // Default 5 minutes
  bool _isStarting = false;
  bool _customSelected = false;
  int _customHours = 0;
  int _customMinutes = 5;

  static const List<({String label, int seconds})> _presets = [
    (label: '10s Demo', seconds: 10),
    (label: '1 min', seconds: 60),
    (label: '5 min', seconds: 300),
    (label: '15 min', seconds: 900),
    (label: '30 min', seconds: 1800),
    (label: '60 min', seconds: 3600),
  ];

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _startTimer() async {
    setState(() => _isStarting = true);
    try {
      // Ask for the background-SMS permission while the user is enabling the
      // Check-In safeguard so expiry alerts never wait on a manual tap.
      await SmsSenderBackground.instance.requestPermissions();
      // Android 13+ notification + full-screen-intent permissions so the
      // live lock-screen countdown and final alert can be shown.
      await CheckInNotificationService.instance.requestPermissions();
      await _checkInService.startTimer(
        duration: _selectedSeconds,
        note: _noteController.text,
      );
      if (!mounted) return;
      _noteController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Check-In safety timer started')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _isStarting = false);
    }
  }

  /// Opens the dark custom-duration sheet and feeds the chosen value straight
  /// into [_selectedSeconds], which [_startTimer] already passes to
  /// [CheckInService.startTimer]. The alarm/escalation logic is untouched.
  Future<void> _openCustomDurationSheet() async {
    var hours = (_selectedSeconds ~/ 3600).clamp(0, 12).toInt();
    var minutes = ((_selectedSeconds % 3600) ~/ 60).clamp(1, 59).toInt();

    final hourController = FixedExtentScrollController(initialItem: hours);
    final minuteController = FixedExtentScrollController(
      initialItem: minutes - 1,
    );

    try {
      final selectedSeconds = await showModalBottomSheet<int>(
        context: context,
        backgroundColor: const Color(0xFF161616),
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (sheetContext) {
          return StatefulBuilder(
            builder: (context, setSheetState) {
              final totalSeconds = hours * 3600 + minutes * 60;
              return SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    22,
                    18,
                    22,
                    MediaQuery.viewInsetsOf(sheetContext).bottom + 22,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFFFF1E00,
                              ).withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.timer_outlined,
                              color: Color(0xFFFF1E00),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Custom Duration',
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            icon: const Icon(
                              Icons.close,
                              color: Colors.white54,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Set how long Rely should wait before escalating.',
                        style: GoogleFonts.montserrat(
                          color: Colors.white60,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F0F0F),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              _formatCustomDuration(hours, minutes),
                              style: GoogleFonts.montserrat(
                                color: const Color(0xFFFF1E00),
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'HOURS / MINUTES',
                              style: GoogleFonts.montserrat(
                                color: Colors.white38,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 190,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            IgnorePointer(
                              child: Container(
                                height: 46,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(
                                    0xFFFF1E00,
                                  ).withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(
                                      0xFFFF1E00,
                                    ).withValues(alpha: 0.35),
                                  ),
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildDurationWheel(
                                    count: 13,
                                    controller: hourController,
                                    label: (index) => '$index hr',
                                    onChanged: (index) => setSheetState(
                                      () => hours = index,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 120,
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                                Expanded(
                                  child: _buildDurationWheel(
                                    count: 59,
                                    controller: minuteController,
                                    label: (index) => '${index + 1} min',
                                    onChanged: (index) => setSheetState(
                                      () => minutes = index + 1,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: () =>
                              Navigator.of(sheetContext).pop(totalSeconds),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFF1E00),
                            foregroundColor: Colors.white,
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            'Set Duration',
                            style: GoogleFonts.montserrat(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      );

      if (selectedSeconds == null || !mounted) return;
      setState(() {
        _selectedSeconds = selectedSeconds;
        _customSelected = true;
        _customHours = (selectedSeconds ~/ 3600).clamp(0, 12).toInt();
        _customMinutes = ((selectedSeconds % 3600) ~/ 60).clamp(1, 59).toInt();
      });
    } finally {
      hourController.dispose();
      minuteController.dispose();
    }
  }

  Widget _buildDurationWheel({
    required int count,
    required FixedExtentScrollController controller,
    required String Function(int index) label,
    required ValueChanged<int> onChanged,
  }) {
    return ListWheelScrollView.useDelegate(
      controller: controller,
      itemExtent: 46,
      diameterRatio: 1.6,
      perspective: 0.004,
      physics: const FixedExtentScrollPhysics(),
      onSelectedItemChanged: onChanged,
      childDelegate: ListWheelChildBuilderDelegate(
        childCount: count,
        builder: (context, index) {
          return Center(
            child: Text(
              label(index),
              style: GoogleFonts.montserrat(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatCustomDuration(int hours, int minutes) {
    if (hours == 0) return '$minutes min';
    return '$hours hr $minutes min';
  }

  String _formatClock(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _checkInService,
      builder: (context, _) {
        if (_checkInService.hasRunningSession) {
          return _buildActiveView(context);
        }
        return _buildSetupView(context);
      },
    );
  }

  Widget _buildSetupView(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF161616),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: const Color(0xFFFF1E00).withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.timer_outlined,
                  color: Color(0xFFFF1E00),
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Check-In Safeguard',
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Auto-escalates to Emergency SOS if you do not confirm safety.',
                      style: GoogleFonts.montserrat(
                        color: Colors.white60,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _buildSectionLabel('Select Duration', trailing: 'TIMER'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ..._presets.map((preset) {
              final selected =
                  !_customSelected && _selectedSeconds == preset.seconds;
              return ChoiceChip(
                label: Text(
                  preset.label,
                  maxLines: 1,
                  softWrap: false,
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                selected: selected,
                selectedColor: const Color(0xFFFF1E00),
                backgroundColor: const Color(0xFF161616),
                shape: const StadiumBorder(),
                side: BorderSide(
                  color: selected ? const Color(0xFFFF1E00) : Colors.white12,
                ),
                onSelected: (_) => setState(() {
                  _customSelected = false;
                  _selectedSeconds = preset.seconds;
                }),
              );
            }),
            ChoiceChip(
              avatar: _customSelected
                  ? const Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 16,
                    )
                  : const Icon(
                      Icons.tune_rounded,
                      color: Colors.white70,
                      size: 16,
                    ),
              label: Text(
                'Custom',
                maxLines: 1,
                softWrap: false,
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: _customSelected
                      ? FontWeight.w700
                      : FontWeight.w500,
                ),
              ),
              selected: _customSelected,
              selectedColor: const Color(0xFFFF1E00),
              backgroundColor: const Color(0xFF161616),
              shape: const StadiumBorder(),
              side: BorderSide(
                color: _customSelected
                    ? const Color(0xFFFF1E00)
                    : Colors.white12,
              ),
              onSelected: (_) => _openCustomDurationSheet(),
            ),
          ],
        ),
        if (_customSelected) ...[
          const SizedBox(height: 10),
          Text(
            'Custom duration: '
            '${_formatCustomDuration(_customHours, _customMinutes)}',
            style: GoogleFonts.montserrat(
              color: const Color(0xFFFF5940),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 22),
        _buildSectionLabel('Situation Note', trailing: 'OPTIONAL'),
        const SizedBox(height: 10),
        TextField(
          controller: _noteController,
          maxLines: 2,
          style: GoogleFonts.montserrat(color: Colors.white, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'e.g. Evening ride home, meeting at coffee shop...',
            hintStyle: GoogleFonts.montserrat(
              color: Colors.white38,
              fontSize: 13,
            ),
            filled: true,
            fillColor: const Color(0xFF161616),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(color: Colors.white12),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(color: Colors.white12),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(color: Color(0xFFFF1E00)),
            ),
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton.icon(
            onPressed: _isStarting ? null : _startTimer,
            icon: _isStarting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.play_arrow_rounded),
            label: Text(
              _isStarting ? 'STARTING...' : 'START CHECK-IN TIMER',
              style: GoogleFonts.montserrat(
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF1E00),
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionLabel(String title, {String? trailing}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.montserrat(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF242426),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              trailing,
              style: GoogleFonts.montserrat(
                color: Colors.white60,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildActiveView(BuildContext context) {
    final inGrace = _checkInService.isInGracePeriod;
    final total = inGrace
        ? CheckInService.graceDurationSeconds
        : _checkInService.totalSeconds.clamp(1, 12 * 3600 + 59 * 60);
    final remaining = inGrace
        ? _checkInService.graceRemainingSeconds
        : _checkInService.remainingSeconds;
    final progress = (remaining / total).clamp(0.0, 1.0);
    final isCritical = inGrace || remaining <= 30;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        if (isCritical)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 20),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF2B0905),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFFF1E00), width: 1.5),
            ),
            child: Text(
              inGrace
                  ? 'ARE YOU SAFE? Confirm within $remaining s or Emergency SOS will trigger automatically!'
                  : 'FINAL $remaining s — press I\'M SAFE now or an emergency alert will be sent automatically.',
              textAlign: TextAlign.center,
              style: GoogleFonts.montserrat(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
          ),
        Text(
          inGrace ? 'CONFIRM SAFETY NOW' : 'CHECK-IN TIMER ACTIVE',
          textAlign: TextAlign.center,
          style: GoogleFonts.montserrat(
            color: inGrace ? const Color(0xFFFF1E00) : Colors.white70,
            fontSize: 13,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 24),
        Center(
          child: SizedBox(
            width: 190,
            height: 190,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 190,
                  height: 190,
                  child: CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 10,
                    backgroundColor: const Color(0xFF161616),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      inGrace ? const Color(0xFFFF1E00) : Colors.deepOrange,
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _formatClock(remaining),
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 42,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      inGrace ? 'grace period' : 'remaining',
                      style: GoogleFonts.montserrat(
                        color: Colors.white54,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (_checkInService.note.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF161616),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Text(
              'Note: ${_checkInService.note}',
              style: GoogleFonts.montserrat(
                color: Colors.white70,
                fontSize: 13,
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 62,
          child: ElevatedButton.icon(
            onPressed: () async {
              await _checkInService.confirmSafe();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Confirmed safe — check-in completed'),
                ),
              );
            },
            icon: const Icon(Icons.check_circle, size: 26),
            label: Text(
              "I'M SAFE",
              style: GoogleFonts.montserrat(
                fontWeight: FontWeight.w800,
                fontSize: 17,
                letterSpacing: 0.6,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1B9C4B),
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 62,
          child: ElevatedButton.icon(
            onPressed: () async {
              await _checkInService.escalateToEmergency();
            },
            icon: const Icon(Icons.warning_amber_rounded, size: 26),
            label: Text(
              'ESCALATE EMERGENCY',
              style: GoogleFonts.montserrat(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                letterSpacing: 0.6,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF1E00),
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => _checkInService.cancelTimer(),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white70,
            side: const BorderSide(color: Colors.white24),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: const Text('Cancel Timer'),
        ),
      ],
    );
  }
}
