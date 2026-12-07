import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/screens/settings/duress_lock_screen.dart';
import 'package:relyapp/services/emergency_service.dart';
import 'package:relyapp/services/settings_service.dart';
import 'package:relyapp/utils/validators.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.initialSection = 'all'});

  final String initialSection;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final SettingsService _settingsService = SettingsService();
  final EmergencyService _emergencyService = EmergencyService();
  final _emergencyNumberCtrl = TextEditingController();
  final _normalPinCtrl = TextEditingController();
  final _duressPinCtrl = TextEditingController();
  final _demoTestNumberCtrl = TextEditingController();
  final GlobalKey _sosSectionKey = GlobalKey();
  final GlobalKey _duressSectionKey = GlobalKey();
  final GlobalKey _demoSectionKey = GlobalKey();

  AppSettings _settings = const AppSettings();
  bool _loading = true;
  bool _saving = false;
  bool _sendingTestSms = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await _settingsService.load();
    if (!mounted) return;
    setState(() {
      _settings = loaded;
      _emergencyNumberCtrl.text = loaded.emergencyNumber;
      _normalPinCtrl.text = loaded.normalPin;
      _duressPinCtrl.text = loaded.duressPin;
      _demoTestNumberCtrl.text = loaded.demoTestNumber;
      _loading = false;
    });

    if (widget.initialSection == 'duress') {
      _scrollToSection(_duressSectionKey);
    } else if (widget.initialSection == 'sos') {
      _scrollToSection(_sosSectionKey);
    } else if (widget.initialSection == 'demo') {
      _scrollToSection(_demoSectionKey);
    }
  }

  void _scrollToSection(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final targetContext = key.currentContext;
      if (targetContext == null) return;
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
        alignment: 0.05,
      );
    });
  }

  Future<bool> _save() async {
    final emergencyNumber = _emergencyNumberCtrl.text.trim();
    if (emergencyNumber.isEmpty) {
      _showMessage('Please enter an emergency phone number');
      return false;
    }

    if (_settings.duressPinEnabled) {
      final normalErr = AppValidators.validatePin(_normalPinCtrl.text);
      if (normalErr != null) {
        _showMessage('Normal PIN: $normalErr');
        return false;
      }
      final duressErr = AppValidators.validatePin(_duressPinCtrl.text);
      if (duressErr != null) {
        _showMessage('Duress PIN: $duressErr');
        return false;
      }
      if (_normalPinCtrl.text.trim() == _duressPinCtrl.text.trim()) {
        _showMessage('Duress PIN must be different from your Normal PIN');
        return false;
      }
    }

    setState(() => _saving = true);
    final updated = _settings.copyWith(
      emergencyNumber: emergencyNumber,
      normalPin: _normalPinCtrl.text.trim().isEmpty
          ? '1234'
          : _normalPinCtrl.text.trim(),
      duressPin: _duressPinCtrl.text.trim(),
      demoTestNumber: _demoTestNumberCtrl.text.trim(),
    );
    await _settingsService.save(updated);
    if (!mounted) return false;
    setState(() {
      _settings = updated;
      _saving = false;
    });
    _showMessage('Settings saved');
    return true;
  }

  void _showMessage(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _sendTestLocationSms() async {
    if (_sendingTestSms) return;
    setState(() => _sendingTestSms = true);

    final updated = _settings.copyWith(
      demoTestNumber: _demoTestNumberCtrl.text.trim(),
    );
    await _settingsService.save(updated);
    if (mounted) setState(() => _settings = updated);

    final target = await _emergencyService.sendTestLocationSms();
    if (!mounted) return;
    setState(() => _sendingTestSms = false);
    _showMessage(
      target == null
          ? 'Add a Demo Test Phone Number or an emergency contact first'
          : 'Opening location SMS to $target',
    );
  }

  @override
  void dispose() {
    _emergencyNumberCtrl.dispose();
    _normalPinCtrl.dispose();
    _duressPinCtrl.dispose();
    _demoTestNumberCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161616),
        foregroundColor: Colors.white,
        title: Text(switch (widget.initialSection) {
          'duress' => 'Duress PIN & Security',
          'sos' => 'Emergency SOS Settings',
          'demo' => 'Demo / Test Mode',
          _ => 'Safety & App Settings',
        }, style: GoogleFonts.montserrat(fontWeight: FontWeight.w700)),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFFF1E00)),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              // Build offscreen cards so deep-linked sections can be scrolled to.
              scrollCacheExtent: const ScrollCacheExtent.pixels(2000),
              children: [
                _SectionHeader('EMERGENCY SOS SETTINGS'),
                Card(
                  key: _sosSectionKey,
                  color: const Color(0xFF161616),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SOS Countdown Window',
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          children: [3, 5, 10].map((sec) {
                            final selected =
                                _settings.sosCountdownSeconds == sec;
                            return ChoiceChip(
                              label: Text('${sec}s'),
                              selected: selected,
                              selectedColor: const Color(0xFFFF1E00),
                              backgroundColor: const Color(0xFF242426),
                              labelStyle: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                              onSelected: (_) => setState(
                                () => _settings = _settings.copyWith(
                                  sosCountdownSeconds: sec,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _emergencyNumberCtrl,
                          keyboardType: TextInputType.phone,
                          style: GoogleFonts.montserrat(color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Local Emergency Number',
                            hintText: '1122',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Check-In Reminders',
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                          ),
                          subtitle: Text(
                            'Prompt before check-in timer expires',
                            style: GoogleFonts.montserrat(
                              color: Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                          activeThumbColor: const Color(0xFFFF1E00),
                          value: _settings.checkInRemindersEnabled,
                          onChanged: (v) => setState(
                            () => _settings = _settings.copyWith(
                              checkInRemindersEnabled: v,
                            ),
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Alert Sound & Vibration',
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                          ),
                          activeThumbColor: const Color(0xFFFF1E00),
                          value: _settings.soundAlertsEnabled,
                          onChanged: (v) => setState(
                            () => _settings = _settings.copyWith(
                              soundAlertsEnabled: v,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                _SectionHeader('DEMO / TEST MODE'),
                Card(
                  key: _demoSectionKey,
                  color: const Color(0xFF161616),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Demo / Test Mode',
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            'Redirect 1122, 15, 911 and SOS helplines to your test number instead of real emergency services.',
                            style: GoogleFonts.montserrat(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                          activeThumbColor: const Color(0xFFFF1E00),
                          value: _settings.demoModeEnabled,
                          onChanged: (v) => setState(
                            () => _settings = _settings.copyWith(
                              demoModeEnabled: v,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _demoTestNumberCtrl,
                          keyboardType: TextInputType.phone,
                          style: GoogleFonts.montserrat(color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Demo Test Phone Number',
                            hintText: '03001234567',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _sendingTestSms
                                ? null
                                : _sendTestLocationSms,
                            icon: const Icon(Icons.send_to_mobile_outlined),
                            label: Text(
                              _sendingTestSms
                                  ? 'SENDING LOCATION…'
                                  : 'SEND TEST LOCATION SMS',
                              style: GoogleFonts.montserrat(
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(
                                color: Color(0xFFFF1E00),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                _SectionHeader('DURESS PIN (DECOY UNLOCK)'),
                Card(
                  key: _duressSectionKey,
                  color: const Color(0xFF161616),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Enable Duress PIN',
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            'Entering the Duress PIN unlocks Rely normally while silently alerting your contacts.',
                            style: GoogleFonts.montserrat(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                          activeThumbColor: const Color(0xFFFF1E00),
                          value: _settings.duressPinEnabled,
                          onChanged: (v) => setState(
                            () => _settings = _settings.copyWith(
                              duressPinEnabled: v,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _normalPinCtrl,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          style: GoogleFonts.montserrat(color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Normal Unlock PIN (4-6 digits)',
                            hintText: '1234',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _duressPinCtrl,
                          obscureText: true,
                          keyboardType: TextInputType.number,
                          style: GoogleFonts.montserrat(color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Duress PIN (4-6 digits)',
                            hintText: 'e.g. 9999',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final saved = await _save();
                              if (!saved || !context.mounted) return;
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const DuressLockScreen(),
                                ),
                              );
                            },
                            icon: const Icon(Icons.lock_outline),
                            label: const Text('OPEN PIN LOCK SCREEN'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white24),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            await _save();
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFF1E00),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      _saving ? 'SAVING...' : 'SAVE SETTINGS',
                      style: GoogleFonts.montserrat(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: GoogleFonts.montserrat(
          color: Colors.white70,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.0,
        ),
      ),
    );
  }
}
