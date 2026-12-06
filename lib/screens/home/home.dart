import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/screens/checkin/checkin_tab.dart';
import 'package:relyapp/screens/contacts/contacts_tab.dart';
import 'package:relyapp/screens/emergency/emergency_active_screen.dart';
import 'package:relyapp/screens/help/help_screen.dart';
import 'package:relyapp/screens/history/history_screen.dart';
import 'package:relyapp/screens/safe_points/safe_points_tab.dart';
import 'package:relyapp/screens/settings/duress_lock_screen.dart';
import 'package:relyapp/screens/settings/settings_screen.dart';
import 'package:relyapp/screens/uncertainty/fake_response_screen.dart';
import 'package:relyapp/services/auth_service.dart';
import 'package:relyapp/services/checkin_service.dart';
import 'package:relyapp/services/emergency_service.dart';
import 'package:relyapp/services/response_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final AuthService _authService = AuthService();
  final ResponseService _responseService = ResponseService();
  final EmergencyService _emergencyService = EmergencyService();
  final CheckInService _checkInService = CheckInService.instance;

  bool _isUncertaintyMode = true;
  int _selectedNavIndex = 0;
  UncertaintyFormat _selectedFormat = UncertaintyFormat.call;
  CallScriptLanguage _selectedLanguage = CallScriptLanguage.english;
  bool _generatingResponse = false;
  bool _isSigningOut = false;
  StreamSubscription<AuthState>? _authSubscription;

  String _username = 'Rely User';
  String _email = '';
  String _initials = 'RU';

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _checkInService.onEscalationTriggered = _handleCheckInEscalation;
    _authSubscription = _authService.authStateChanges.listen(
      _handleAuthStateChange,
    );
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    if (_checkInService.onEscalationTriggered == _handleCheckInEscalation) {
      _checkInService.onEscalationTriggered = null;
    }
    super.dispose();
  }

  void _handleAuthStateChange(AuthState state) {
    if (!mounted || _isSigningOut) return;
    if (state.event == AuthChangeEvent.signedOut) {
      Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
    }
  }

  Future<void> _loadProfile() async {
    final profile = await _authService.getUserProfile();
    if (!mounted) return;
    setState(() {
      _username = profile['full_name'] ?? 'Rely User';
      _email = profile['email'] ?? '';
      _initials = profile['initials'] ?? 'RU';
    });
  }

  Future<void> _handleCheckInEscalation() async {
    if (!mounted) return;
    final result = await _emergencyService.dispatchEmergencyAlert(
      eventType: 'check_in',
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EmergencyActiveScreen(result: result),
      ),
    );
  }

  Future<void> _triggerSosFlow() async {
    final result = await _emergencyService.triggerSOS(context: context);
    if (!mounted || result == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EmergencyActiveScreen(result: result),
      ),
    );
  }

  Future<void> _triggerUncertaintySituation(
    String situation, {
    String customText = '',
  }) async {
    if (_generatingResponse) return;
    setState(() => _generatingResponse = true);
    try {
      final response = await _responseService.generateResponse(
        situation: situation,
        customText: customText,
        format: _selectedFormat,
        language: _selectedLanguage,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => FakeResponseScreen(response: response),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _generatingResponse = false);
    }
  }

  Future<void> _promptCustomSituation() async {
    final controller = TextEditingController();
    final submitted = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF161616),
        title: Text(
          'Custom Situation',
          style: GoogleFonts.montserrat(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: TextField(
          controller: controller,
          style: GoogleFonts.montserrat(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Describe the situation briefly...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF1E00),
              foregroundColor: Colors.white,
            ),
            child: const Text('Generate'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (submitted != null && submitted.isNotEmpty) {
      await _triggerUncertaintySituation('Custom', customText: submitted);
    }
  }

  Future<void> _logout() async {
    if (_isSigningOut) return;
    setState(() => _isSigningOut = true);
    Navigator.of(context).pop();

    try {
      await _authService.signOut();
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSigningOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        title: Row(
          children: [
            SvgPicture.asset(
              'assets/vectors/Logo Concept 1 (variable - no text).svg',
              width: 26,
              height: 26,
            ),
            const SizedBox(width: 10),
            Text(
              'Rely',
              style: GoogleFonts.montserrat(fontWeight: FontWeight.w800),
            ),
          ],
        ),
        elevation: 0,
        backgroundColor: const Color(0xFF0A0A0A),
        foregroundColor: Colors.white,
        actions: [
          // Global SOS action reachable from every screen (FR 3)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: TextButton.icon(
              onPressed: _triggerSosFlow,
              icon: const Icon(Icons.emergency, color: Colors.white, size: 16),
              label: Text(
                'SOS',
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFFFF1E00),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ),
          if (_selectedNavIndex == 0)
            IconButton(
              tooltip: _isUncertaintyMode
                  ? 'Switch to Emergency Mode'
                  : 'Switch to Uncertainty Mode',
              icon: Icon(
                _isUncertaintyMode ? Icons.shield_outlined : Icons.call_split,
                color: const Color(0xFFFF1E00),
              ),
              onPressed: () {
                setState(() => _isUncertaintyMode = !_isUncertaintyMode);
              },
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          _buildActiveCheckInBanner(),
          Expanded(child: _buildBodyForCurrentTab(context)),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
        backgroundColor: const Color(0xFFFF1E00),
        foregroundColor: Colors.white,
        child: const Icon(Icons.menu),
      ),
      bottomNavigationBar: _buildBottomNav(),
      endDrawer: _buildDrawer(context),
    );
  }

  Widget _buildActiveCheckInBanner() {
    return ListenableBuilder(
      listenable: _checkInService,
      builder: (context, _) {
        if (!_checkInService.hasRunningSession) {
          return const SizedBox.shrink();
        }
        final inGrace = _checkInService.isInGracePeriod;
        final secs = inGrace
            ? _checkInService.graceRemainingSeconds
            : _checkInService.remainingSeconds;
        final m = (secs ~/ 60).toString().padLeft(2, '0');
        final s = (secs % 60).toString().padLeft(2, '0');

        return Material(
          color: inGrace ? const Color(0xFF6B0A00) : const Color(0xFF1F1210),
          child: InkWell(
            onTap: () => setState(() => _selectedNavIndex = 1),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    inGrace ? Icons.warning_amber_rounded : Icons.timer,
                    color: const Color(0xFFFF1E00),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      inGrace
                          ? 'Confirm Safety Now! Escalating in $s s'
                          : 'Check-In Active • $m:$s remaining',
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _checkInService.confirmSafe(),
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                    ),
                    child: const Text("I'm Safe"),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBodyForCurrentTab(BuildContext context) {
    switch (_selectedNavIndex) {
      case 1:
        return CheckInTab(onTriggerSos: _triggerSosFlow);
      case 2:
        return const ContactsTab();
      case 3:
        return const SafePointsTab();
      default:
        return _isUncertaintyMode
            ? _buildUncertaintyLayout(context)
            : _buildEmergencyLayout(context);
    }
  }

  /// Uncertainty Mode Layout - generates realistic fake calls, messages, or reminders
  Widget _buildUncertaintyLayout(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SvgPicture.asset(
              'assets/vectors/ai.svg',
              width: 58,
              height: 58,
              colorFilter: const ColorFilter.mode(
                Color(0xFFFF1E00),
                BlendMode.srcIn,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Uncertainty Mode',
              style: GoogleFonts.montserrat(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Select a situation type to generate a fake call, message, or reminder',
              style: GoogleFonts.montserrat(
                color: Colors.white70,
                fontSize: 15,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            // Format selector (Call / Message / Reminder)
            SegmentedButton<UncertaintyFormat>(
              segments: const [
                ButtonSegment(
                  value: UncertaintyFormat.call,
                  icon: Icon(Icons.call, size: 16),
                  label: Text('Call'),
                ),
                ButtonSegment(
                  value: UncertaintyFormat.message,
                  icon: Icon(Icons.sms, size: 16),
                  label: Text('Message'),
                ),
                ButtonSegment(
                  value: UncertaintyFormat.reminder,
                  icon: Icon(Icons.notifications, size: 16),
                  label: Text('Reminder'),
                ),
              ],
              selected: {_selectedFormat},
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.selected)) {
                    return const Color(0xFFFF1E00);
                  }
                  return const Color(0xFF161616);
                }),
                foregroundColor: WidgetStateProperty.all(Colors.white),
              ),
              onSelectionChanged: (selection) {
                setState(() => _selectedFormat = selection.first);
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  'Script language',
                  style: GoogleFonts.montserrat(
                    color: Colors.white54,
                    fontSize: 12,
                  ),
                ),
                _buildLanguageChip('English', CallScriptLanguage.english),
                _buildLanguageChip('اردو', CallScriptLanguage.urdu),
              ],
            ),
            const Spacer(),
            if (_generatingResponse)
              const CircularProgressIndicator(color: Color(0xFFFF1E00))
            else
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  _buildSituationChip(context, 'Meeting'),
                  _buildSituationChip(context, 'Unwanted conversation'),
                  _buildSituationChip(context, 'Family gathering'),
                  _buildSituationChip(context, 'Unwanted visitor'),
                  ActionChip(
                    avatar: const Icon(
                      Icons.edit,
                      color: Colors.white,
                      size: 16,
                    ),
                    label: Text(
                      'Custom...',
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 14,
                      ),
                    ),
                    backgroundColor: const Color(0xFF161616),
                    side: const BorderSide(color: Color(0xFFFF1E00)),
                    onPressed: _promptCustomSituation,
                  ),
                ],
              ),
            const Spacer(),
            // SOS button - same position on both layouts
            ElevatedButton.icon(
              onPressed: _triggerSosFlow,
              icon: const Icon(Icons.security, size: 20),
              label: const Text('EMERGENCY SOS'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF1E00),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Emergency Layout - SOS, Check-In, Contacts & Safe Points shortcuts
  Widget _buildEmergencyLayout(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock, size: 64, color: Color(0xFFFF1E00)),
            const SizedBox(height: 16),
            Text(
              'Emergency Mode',
              style: GoogleFonts.montserrat(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Quick access to emergency SOS, check-in timer, and nearby safe points',
              style: GoogleFonts.montserrat(
                color: Colors.white70,
                fontSize: 15,
              ),
              textAlign: TextAlign.center,
            ),
            const Spacer(),
            // Check-in timer card (now wired directly to Check-In tab)
            Card(
              color: const Color(0xFFFF1E00),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _selectedNavIndex = 1),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Row(
                    children: [
                      const Icon(Icons.timer, color: Colors.white, size: 28),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Set Check-In Timer',
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Add a note and timer duration',
                              style: GoogleFonts.montserrat(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() => _selectedNavIndex = 2),
                    icon: const Icon(Icons.people_outline, size: 18),
                    label: const Text('Contacts'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() => _selectedNavIndex = 3),
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('Safe Points'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // SOS button - same position on both layouts
            ElevatedButton.icon(
              onPressed: _triggerSosFlow,
              icon: const Icon(Icons.security, size: 20),
              label: const Text('EMERGENCY SOS'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF1E00),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Build the script-language selector chip.
  Widget _buildLanguageChip(String label, CallScriptLanguage language) {
    final selected = _selectedLanguage == language;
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
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      backgroundColor: const Color(0xFF161616),
      selectedColor: const Color(0xFFFF1E00),
      side: BorderSide(
        color: selected ? const Color(0xFFFF1E00) : Colors.white12,
      ),
      onSelected: (_) => setState(() => _selectedLanguage = language),
    );
  }

  /// Build a situation type chip
  Widget _buildSituationChip(BuildContext context, String situation) {
    return FilterChip(
      label: Text(
        situation,
        style: GoogleFonts.montserrat(color: Colors.white, fontSize: 14),
      ),
      selected: false,
      onSelected: (_) => _triggerUncertaintySituation(situation),
      backgroundColor: const Color(0xFFFF1E00),
      selectedColor: const Color(0xFFFF1E00),
      disabledColor: Colors.grey[800],
    );
  }

  /// Bottom navigation bar with 4 items
  Widget _buildBottomNav() {
    return BottomNavigationBar(
      type: BottomNavigationBarType.fixed,
      backgroundColor: const Color(0xFFFF1E00),
      selectedItemColor: Colors.white,
      unselectedItemColor: Colors.white70,
      currentIndex: _selectedNavIndex,
      onTap: (index) {
        setState(() => _selectedNavIndex = index);
      },
      items: const [
        BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
        BottomNavigationBarItem(icon: Icon(Icons.timer), label: 'Check In'),
        BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Contacts'),
        BottomNavigationBarItem(icon: Icon(Icons.map), label: 'Safe Points'),
      ],
    );
  }

  /// Drawer with authenticated profile and wired settings/navigation
  Widget _buildDrawer(BuildContext context) {
    return Drawer(
      backgroundColor: const Color(0xFF161616),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          UserAccountsDrawerHeader(
            decoration: const BoxDecoration(color: Color(0xFFFF1E00)),
            accountName: Text(
              _username,
              style: GoogleFonts.montserrat(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            accountEmail: Text(
              _email.isNotEmpty ? _email : 'Signed in',
              style: GoogleFonts.montserrat(
                color: Colors.white70,
                fontSize: 14,
              ),
            ),
            currentAccountPicture: CircleAvatar(
              backgroundColor: Colors.white,
              child: Text(
                _initials,
                style: GoogleFonts.montserrat(
                  color: const Color(0xFFFF1E00),
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.dashboard, color: Color(0xFFFF1E00)),
            title: Text(
              'History and Logs',
              style: GoogleFonts.montserrat(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.person_outline, color: Color(0xFFFF1E00)),
            title: Text(
              'Emergency Contacts',
              style: GoogleFonts.montserrat(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              setState(() => _selectedNavIndex = 2);
            },
          ),
          const Divider(height: 1, thickness: 1, color: Colors.white12),
          ListTile(
            leading: const Icon(Icons.security, color: Color(0xFFFF1E00)),
            title: Text(
              'Emergency Settings',
              style: GoogleFonts.montserrat(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsScreen(initialSection: 'sos'),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.pin, color: Color(0xFFFF1E00)),
            title: Text(
              'Set Duress PIN',
              style: GoogleFonts.montserrat(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      const SettingsScreen(initialSection: 'duress'),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.shield, color: Color(0xFFFF1E00)),
            title: Text(
              'PIN Lock Screen',
              style: GoogleFonts.montserrat(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const DuressLockScreen(),
                ),
              );
            },
          ),
          const Divider(height: 1, thickness: 1, color: Colors.white12),
          ListTile(
            leading: const Icon(Icons.settings, color: Color(0xFFFF1E00)),
            title: Text(
              'General Settings',
              style: GoogleFonts.montserrat(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.help_outline, color: Color(0xFFFF1E00)),
            title: Text(
              'Help',
              style: GoogleFonts.montserrat(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const HelpScreen()),
              );
            },
          ),
          const Divider(height: 1, thickness: 1, color: Colors.white12),
          ListTile(
            leading: const Icon(Icons.logout, color: Color(0xFFFF1E00)),
            title: Text(
              'Logout',
              style: GoogleFonts.montserrat(color: Colors.white, fontSize: 16),
            ),
            onTap: _logout,
          ),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text(
              'rely v1.0',
              style: GoogleFonts.montserrat(
                color: Colors.white54,
                fontSize: 12,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
