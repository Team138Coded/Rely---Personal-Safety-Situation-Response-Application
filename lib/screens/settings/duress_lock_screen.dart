import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/services/emergency_service.dart';
import 'package:relyapp/services/settings_service.dart';

/// Decoy-capable PIN unlock screen (FR 11).
/// Entering the normal PIN unlocks normally; entering the Duress PIN unlocks
/// with zero visible indication while silently dispatching a duress alert.
class DuressLockScreen extends StatefulWidget {
  const DuressLockScreen({super.key});

  @override
  State<DuressLockScreen> createState() => _DuressLockScreenState();
}

class _DuressLockScreenState extends State<DuressLockScreen> {
  final SettingsService _settingsService = SettingsService();
  final EmergencyService _emergencyService = EmergencyService();

  AppSettings _settings = const AppSettings();
  String _entered = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final s = await _settingsService.load();
    if (mounted) setState(() => _settings = s);
  }

  void _appendDigit(String digit) {
    if (_entered.length >= 6) return;
    setState(() {
      _entered += digit;
      _error = null;
    });
    _checkAutoSubmit();
  }

  void _backspace() {
    if (_entered.isEmpty) return;
    setState(() {
      _entered = _entered.substring(0, _entered.length - 1);
      _error = null;
    });
  }

  void _checkAutoSubmit() {
    final targetLength = _settings.normalPin.length.clamp(4, 6);
    if (_entered.length < targetLength) return;

    if (_settings.duressPinEnabled &&
        _settings.duressPin.isNotEmpty &&
        _entered == _settings.duressPin) {
      // Silently dispatch duress alert with zero visual difference from normal unlock.
      unawaited(_emergencyService.triggerSilentDuressAlert());
      Navigator.of(context).pop();
      return;
    }

    if (_entered == _settings.normalPin) {
      Navigator.of(context).pop();
      return;
    }

    if (_entered.length >= 6 ||
        (!_settings.duressPinEnabled ||
            _entered.length >= _settings.duressPin.length)) {
      setState(() {
        _error = 'Incorrect PIN';
        _entered = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pinSlots = _settings.normalPin.length.clamp(4, 6);
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(
          'Unlock Rely',
          style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Column(
            children: [
              const Icon(
                Icons.lock_outline,
                size: 48,
                color: Color(0xFFFF1E00),
              ),
              const SizedBox(height: 12),
              Text(
                'Enter Security PIN',
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Enter your 4–6 digit PIN to unlock',
                style: GoogleFonts.montserrat(
                  color: Colors.white38,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(pinSlots, (index) {
                  final filled = index < _entered.length;
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: filled
                          ? const Color(0xFFFF1E00)
                          : const Color(0xFF242426),
                      border: Border.all(color: Colors.white24),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 20,
                child: _error != null
                    ? Text(
                        _error!,
                        style: GoogleFonts.montserrat(
                          color: const Color(0xFFFF5940),
                          fontSize: 13,
                        ),
                      )
                    : null,
              ),
              const Spacer(),
              _buildKeypad(),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildKeypad() {
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', '<'],
    ];

    return Column(
      children: rows.map((row) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: row.map((key) {
              if (key.isEmpty) {
                return const SizedBox(width: 72, height: 72);
              }
              return SizedBox(
                width: 72,
                height: 72,
                child: ElevatedButton(
                  onPressed: () {
                    if (key == '<') {
                      _backspace();
                    } else {
                      _appendDigit(key);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF161616),
                    foregroundColor: Colors.white,
                    shape: const CircleBorder(
                      side: BorderSide(color: Colors.white12),
                    ),
                  ),
                  child: key == '<'
                      ? const Icon(Icons.backspace_outlined)
                      : Text(
                          key,
                          style: GoogleFonts.montserrat(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }
}
