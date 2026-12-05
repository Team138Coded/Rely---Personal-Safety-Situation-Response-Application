import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/services/checkin_service.dart';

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
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(
          Icons.timer_outlined,
          size: 56,
          color: Color(0xFFFF1E00),
        ),
        const SizedBox(height: 12),
        Text(
          'Check-In Safeguard',
          textAlign: TextAlign.center,
          style: GoogleFonts.montserrat(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Set a timer before entering an uncertain situation. If you do not confirm safety when it expires, Rely automatically escalates to Emergency SOS.',
          textAlign: TextAlign.center,
          style: GoogleFonts.montserrat(
            color: Colors.white70,
            fontSize: 14,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'SELECT DURATION',
          style: GoogleFonts.montserrat(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: _presets.map((preset) {
            final selected = _selectedSeconds == preset.seconds;
            return ChoiceChip(
              label: Text(
                preset.label,
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              selected: selected,
              selectedColor: const Color(0xFFFF1E00),
              backgroundColor: const Color(0xFF161616),
              side: BorderSide(
                color: selected ? const Color(0xFFFF1E00) : Colors.white12,
              ),
              onSelected: (_) => setState(() => _selectedSeconds = preset.seconds),
            );
          }).toList(),
        ),
        const SizedBox(height: 24),
        Text(
          'SITUATION NOTE (OPTIONAL)',
          style: GoogleFonts.montserrat(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _noteController,
          maxLines: 2,
          style: GoogleFonts.montserrat(color: Colors.white, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'e.g. Evening ride home, meeting at coffee shop...',
            hintStyle: const TextStyle(color: Colors.white38),
            filled: true,
            fillColor: const Color(0xFF161616),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Colors.white12),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Colors.white12),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFFF1E00)),
            ),
          ),
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 52,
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
              style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF1E00),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActiveView(BuildContext context) {
    final inGrace = _checkInService.isInGracePeriod;
    final total = inGrace
        ? CheckInService.graceDurationSeconds
        : _checkInService.totalSeconds.clamp(1, 36000);
    final remaining = inGrace
        ? _checkInService.graceRemainingSeconds
        : _checkInService.remainingSeconds;
    final progress = (remaining / total).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (inGrace)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 20),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF2B0905),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFF1E00), width: 1.5),
              ),
              child: Text(
                'ARE YOU SAFE? Confirm within $remaining s or Emergency SOS will trigger automatically!',
                textAlign: TextAlign.center,
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Text(
            inGrace ? 'CONFIRM SAFETY NOW' : 'CHECK-IN TIMER ACTIVE',
            style: GoogleFonts.montserrat(
              color: inGrace ? const Color(0xFFFF1E00) : Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: 24),
          Stack(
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
          const SizedBox(height: 20),
          if (_checkInService.note.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF161616),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Note: ${_checkInService.note}',
                style: GoogleFonts.montserrat(
                  color: Colors.white70,
                  fontSize: 13,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          const Spacer(),
          SizedBox(
            width: double.infinity,
            height: 54,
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
              icon: const Icon(Icons.check_circle),
              label: Text(
                "I'M SAFE — CONFIRM CHECK-IN",
                style: GoogleFonts.montserrat(fontWeight: FontWeight.w800),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green.shade700,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _checkInService.cancelTimer(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Cancel Timer'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: widget.onTriggerSos,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFF1E00),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Trigger SOS'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
