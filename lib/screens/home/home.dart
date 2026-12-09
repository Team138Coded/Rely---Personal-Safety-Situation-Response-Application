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
import 'package:relyapp/screens/uncertainty/custom_situation_screen.dart';
import 'package:relyapp/screens/uncertainty/fake_response_screen.dart';
import 'package:relyapp/services/auth_service.dart';
import 'package:relyapp/services/checkin_notification_service.dart';
import 'package:relyapp/services/checkin_service.dart';
import 'package:relyapp/services/emergency_service.dart';
import 'package:relyapp/services/response_service.dart';
import 'package:relyapp/services/settings_service.dart';
import 'package:relyapp/services/sms_sender_background.dart';
import 'package:relyapp/utils/fake_event_delay.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final AuthService _authService = AuthService();
  final ResponseService _responseService = ResponseService();
  final EmergencyService _emergencyService = EmergencyService();
  final CheckInService _checkInService = CheckInService.instance;

  bool _isUncertaintyMode = true;
  int _selectedNavIndex = 0;
  UncertaintyFormat _selectedFormat = UncertaintyFormat.call;
  CallScriptLanguage _selectedLanguage = CallScriptLanguage.english;
  CallerVoice _selectedVoice = CallerVoice.auto;
  String _selectedPersona = 'Ammi';
  Duration _selectedDelay = Duration.zero;
  bool _generatingResponse = false;
  bool _isSigningOut = false;
  StreamSubscription<AuthState>? _authSubscription;

  String _username = 'Rely User';
  String _email = '';
  String _initials = 'RU';

  bool _demoModeEnabled = false;
  String _demoContact = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_checkInService.hasRunningSession) {
      _selectedNavIndex = 1;
    }
    CheckInNotificationService.instance.onOpenCheckIn = _openCheckInAlert;
    _loadProfile();
    _loadDemoSettings();
    unawaited(SmsSenderBackground.instance.requestPermissions());
    _checkInService.onEscalationTriggered = _handleCheckInEscalation;
    _authSubscription = _authService.authStateChanges.listen(
      _handleAuthStateChange,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Recompute from the absolute expiry timestamp when returning to the
    // foreground, then surface the Check-In lock-screen UI if still active.
    _checkInService.refreshFromClock();
    if (_checkInService.hasRunningSession && _selectedNavIndex != 1) {
      setState(() => _selectedNavIndex = 1);
    }
  }

  void _openCheckInAlert() {
    if (!mounted) return;
    if (_selectedNavIndex != 1) {
      setState(() => _selectedNavIndex = 1);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (CheckInNotificationService.instance.onOpenCheckIn ==
        _openCheckInAlert) {
      CheckInNotificationService.instance.onOpenCheckIn = null;
    }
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

  Future<void> _loadDemoSettings() async {
    final settings = await SettingsService().load();
    final demoContact = EmergencyService.resolveDemoContact(settings: settings);
    if (!mounted) return;
    setState(() {
      _demoModeEnabled = settings.demoModeEnabled;
      _demoContact = demoContact;
    });
  }

  Future<void> _openSettings({String? section}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(initialSection: section ?? 'all'),
      ),
    );
    await _loadDemoSettings();
  }

  Future<void> _handleCheckInEscalation() async {
    if (!mounted) return;
    // CheckInService already dispatched the silent SMS + direct call so it
    // works without the UI. Here we only present the Emergency screen.
    final result = _checkInService.lastEscalationResult;
    if (result == null) return;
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
        voiceGender: _selectedVoice.wire,
        persona: _selectedPersona,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              FakeResponseScreen(response: response, delay: _selectedDelay),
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

  Future<void> _openCustomSituation() async {
    if (_generatingResponse) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CustomSituationScreen(
          format: _selectedFormat,
          language: _selectedLanguage,
          voiceGender: _selectedVoice.wire,
          persona: _selectedPersona,
          delay: _selectedDelay,
        ),
      ),
    );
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
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildWelcomeHeader(),
          const SizedBox(height: 18),
          _buildSectionLabel('Quick Exit', trailing: 'FORMAT'),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: _cardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SvgPicture.asset(
                      'assets/vectors/ai.svg',
                      width: 30,
                      height: 30,
                      colorFilter: const ColorFilter.mode(
                        Color(0xFFFF1E00),
                        BlendMode.srcIn,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Uncertainty Mode',
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Generate a fake call, message, or reminder',
                            style: GoogleFonts.montserrat(
                              color: Colors.white60,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SegmentedButton<UncertaintyFormat>(
                    segments: const [
                      ButtonSegment(
                        value: UncertaintyFormat.call,
                        icon: Icon(Icons.call, size: 15),
                        label: Text(
                          'Call',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                        ),
                      ),
                      ButtonSegment(
                        value: UncertaintyFormat.message,
                        icon: Icon(Icons.sms, size: 15),
                        label: Text(
                          'Message',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                        ),
                      ),
                      ButtonSegment(
                        value: UncertaintyFormat.reminder,
                        icon: Icon(Icons.notifications, size: 15),
                        label: Text(
                          'Reminder',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                        ),
                      ),
                    ],
                    selected: {_selectedFormat},
                    style: ButtonStyle(
                      backgroundColor: WidgetStateProperty.resolveWith((
                        states,
                      ) {
                        if (states.contains(WidgetState.selected)) {
                          return const Color(0xFFFF1E00);
                        }
                        return const Color(0xFF242426);
                      }),
                      foregroundColor: WidgetStateProperty.all(Colors.white),
                      padding: WidgetStateProperty.all(
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      ),
                      visualDensity: VisualDensity.compact,
                      textStyle: WidgetStateProperty.all(
                        GoogleFonts.montserrat(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    onSelectionChanged: (selection) {
                      setState(() => _selectedFormat = selection.first);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _buildSectionLabel('AI Scenario Generator', trailing: 'SMART'),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _cardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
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
                const SizedBox(height: 10),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Text(
                      'Caller voice',
                      style: GoogleFonts.montserrat(
                        color: Colors.white54,
                        fontSize: 12,
                      ),
                    ),
                    _buildVoiceChip('Auto', CallerVoice.auto),
                    _buildVoiceChip('Female', CallerVoice.female),
                    _buildVoiceChip('Male', CallerVoice.male),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Text(
                      'Persona',
                      style: GoogleFonts.montserrat(
                        color: Colors.white54,
                        fontSize: 12,
                      ),
                    ),
                    _buildPersonaChip('Ammi'),
                    _buildPersonaChip('Abu'),
                    _buildPersonaChip('Bhai'),
                    _buildPersonaChip('Aapi'),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Text(
                      'Trigger after',
                      style: GoogleFonts.montserrat(
                        color: Colors.white54,
                        fontSize: 12,
                      ),
                    ),
                    ...FakeEventDelay.presets.map(_buildDelayChip),
                    _buildCustomDelayChip(),
                  ],
                ),
                const SizedBox(height: 16),
                if (_generatingResponse)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: CircularProgressIndicator(
                        color: Color(0xFFFF1E00),
                      ),
                    ),
                  )
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _buildSituationChip(context, 'Meeting'),
                      _buildSituationChip(context, 'Unwanted conversation'),
                      _buildSituationChip(context, 'Family gathering'),
                      _buildSituationChip(context, 'Unwanted visitor'),
                      ActionChip(
                        avatar: const Icon(
                          Icons.edit,
                          color: Color(0xFFFF1E00),
                          size: 16,
                        ),
                        label: Text(
                          'Custom...',
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        backgroundColor: const Color(0xFF242426),
                        side: const BorderSide(color: Color(0xFFFF1E00)),
                        shape: const StadiumBorder(),
                        onPressed: _openCustomSituation,
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _triggerSosFlow,
              icon: const Icon(Icons.security, size: 20),
              label: Text(
                'EMERGENCY SOS',
                style: GoogleFonts.montserrat(
                  fontWeight: FontWeight.w800,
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
        ],
      ),
    );
  }

  /// Shared rounded card look from the Figma frames.
  BoxDecoration _cardDecoration({Color? border}) => BoxDecoration(
    color: const Color(0xFF161616),
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: border ?? Colors.white.withValues(alpha: 0.08)),
  );

  /// "Welcome, {name}!" row plus the Uncertainty/Emergency mode pill and a
  /// subtle Demo Mode banner when test routing is active.
  Widget _buildWelcomeHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Welcome, ${_username.split(' ').first}!',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Material(
              color: const Color(0xFF161616),
              shape: const StadiumBorder(
                side: BorderSide(color: Color(0xFFFF1E00)),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () {
                  setState(() => _isUncertaintyMode = !_isUncertaintyMode);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isUncertaintyMode
                            ? Icons.shield_outlined
                            : Icons.call_split,
                        size: 14,
                        color: const Color(0xFFFF1E00),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _isUncertaintyMode ? 'UNCERTAINTY' : 'EMERGENCY',
                        style: GoogleFonts.montserrat(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_demoModeEnabled) ...[
          const SizedBox(height: 10),
          _buildDemoBanner(),
        ],
      ],
    );
  }

  /// Subtle Demo Mode banner showing the resolved DEMO_CONTACT (`.env` first,
  /// then the Settings demo number) or a warning when none is configured.
  Widget _buildDemoBanner() {
    final hasContact = _demoContact.isNotEmpty;
    final accent = hasContact
        ? const Color(0xFFFF1E00)
        : const Color(0xFFFFB020);
    final label = hasContact
        ? 'DEMO MODE ACTIVE • Alerts route to $_demoContact'
        : 'DEMO MODE ACTIVE • No DEMO_CONTACT set — emergency dialing is blocked';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            hasContact ? Icons.science_outlined : Icons.warning_amber_rounded,
            color: accent,
            size: 14,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.montserrat(
                color: hasContact ? Colors.white70 : const Color(0xFFFFD18A),
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ],
      ),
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

  /// Emergency Layout - SOS, Check-In, Contacts & Safe Points shortcuts
  Widget _buildEmergencyLayout(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildWelcomeHeader(),
          const SizedBox(height: 18),
          _buildSectionLabel('Emergency Mode', trailing: 'ARMED'),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: _cardDecoration(border: const Color(0xFFFF1E00)),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF1E00).withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.lock,
                    color: Color(0xFFFF1E00),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Quick access to emergency SOS, check-in timer, and nearby safe points',
                    style: GoogleFonts.montserrat(
                      color: Colors.white70,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Check-in timer card (now wired directly to Check-In tab)
          Card(
            color: const Color(0xFFFF1E00),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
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
                  label: Text(
                    'Contacts',
                    style: GoogleFonts.montserrat(fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => setState(() => _selectedNavIndex = 3),
                  icon: const Icon(Icons.map_outlined, size: 18),
                  label: Text(
                    'Safe Points',
                    style: GoogleFonts.montserrat(fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _triggerSosFlow,
              icon: const Icon(Icons.security, size: 20),
              label: Text(
                'EMERGENCY SOS',
                style: GoogleFonts.montserrat(
                  fontWeight: FontWeight.w800,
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
        ],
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

  /// Build the caller-voice gender selector chip.
  Widget _buildVoiceChip(String label, CallerVoice voice) {
    final selected = _selectedVoice == voice;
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
      onSelected: (_) => setState(() => _selectedVoice = voice),
    );
  }

  /// Build a persona selector chip (`Ammi`, `Abu`, `Bhai`, `Aapi`).
  Widget _buildPersonaChip(String persona) {
    final selected = _selectedPersona == persona;
    return ChoiceChip(
      label: Text(
        persona,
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
      onSelected: (_) => setState(() => _selectedPersona = persona),
    );
  }

  /// Build a delay preset chip.
  Widget _buildDelayChip(FakeEventDelay preset) {
    final selected = _selectedDelay == preset.duration;
    return ChoiceChip(
      label: Text(
        preset.label,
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
      onSelected: (_) => setState(() => _selectedDelay = preset.duration),
    );
  }

  /// Custom minutes/seconds delay selector.
  Widget _buildCustomDelayChip() {
    final isPreset = FakeEventDelay.presets.any(
      (preset) => preset.duration == _selectedDelay,
    );
    final selected = !isPreset;
    return ChoiceChip(
      avatar: Icon(
        Icons.timer_outlined,
        size: 15,
        color: selected ? Colors.white : Colors.white70,
      ),
      label: Text(
        selected ? FakeEventDelay.format(_selectedDelay) : 'Custom',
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
      onSelected: (_) => unawaited(_pickCustomDelay()),
    );
  }

  Future<void> _pickCustomDelay() async {
    final minutesController = TextEditingController();
    final secondsController = TextEditingController();
    final result = await showDialog<Duration>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF161616),
        title: Text(
          'Custom delay',
          style: GoogleFonts.montserrat(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Trigger this fake event after a custom countdown.',
              style: GoogleFonts.montserrat(
                color: Colors.white60,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: minutesController,
                    keyboardType: TextInputType.number,
                    autofocus: true,
                    style: GoogleFonts.montserrat(color: Colors.white),
                    cursorColor: const Color(0xFFFF1E00),
                    decoration: InputDecoration(
                      labelText: 'Minutes',
                      labelStyle: GoogleFonts.montserrat(color: Colors.white54),
                      filled: true,
                      fillColor: const Color(0xFF0A0A0A),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: secondsController,
                    keyboardType: TextInputType.number,
                    style: GoogleFonts.montserrat(color: Colors.white),
                    cursorColor: const Color(0xFFFF1E00),
                    decoration: InputDecoration(
                      labelText: 'Seconds',
                      labelStyle: GoogleFonts.montserrat(color: Colors.white54),
                      filled: true,
                      fillColor: const Color(0xFF0A0A0A),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(
              'Cancel',
              style: GoogleFonts.montserrat(color: Colors.white60),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF1E00),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final minutes = int.tryParse(minutesController.text.trim()) ?? 0;
              final seconds = int.tryParse(secondsController.text.trim()) ?? 0;
              final total = Duration(
                minutes: minutes.clamp(0, 720).toInt(),
                seconds: seconds.clamp(0, 59).toInt(),
              );
              Navigator.of(dialogContext)
                  .pop(total > Duration.zero ? total : null);
            },
            child: Text(
              'Set delay',
              style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    minutesController.dispose();
    secondsController.dispose();

    if (result != null && result > Duration.zero && mounted) {
      setState(() => _selectedDelay = result);
    }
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
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(left: Radius.circular(24)),
      ),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 48, 12, 22),
            decoration: const BoxDecoration(
              color: Color(0xFFFF1E00),
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(26),
                bottomRight: Radius.circular(26),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SvgPicture.asset(
                      'assets/vectors/Logo Concept 1 (variable - no text).svg',
                      width: 28,
                      height: 28,
                      colorFilter: const ColorFilter.mode(
                        Colors.white,
                        BlendMode.srcIn,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Rely',
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    CircleAvatar(
                      radius: 26,
                      backgroundColor: Colors.white,
                      child: Text(
                        _initials,
                        style: GoogleFonts.montserrat(
                          color: const Color(0xFFFF1E00),
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _username,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.montserrat(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _email.isNotEmpty ? _email : 'Signed in',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.montserrat(
                              color: Colors.white70,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _drawerSectionLabel('SAFETY'),
          _drawerTile(Icons.dashboard, 'History and Logs', () {
            Navigator.pop(context);
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
            );
          }),
          _drawerTile(Icons.person_outline, 'Emergency Contacts', () {
            Navigator.pop(context);
            setState(() => _selectedNavIndex = 2);
          }),
          _drawerTile(Icons.security, 'Emergency Settings', () {
            Navigator.pop(context);
            _openSettings(section: 'sos');
          }),
          _drawerTile(Icons.science_outlined, 'Demo / Test Mode', () {
            Navigator.pop(context);
            _openSettings(section: 'demo');
          }),
          _drawerTile(Icons.pin, 'Set Duress PIN', () {
            Navigator.pop(context);
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SettingsScreen(initialSection: 'duress'),
              ),
            );
          }),
          _drawerTile(Icons.shield, 'PIN Lock Screen', () {
            Navigator.pop(context);
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const DuressLockScreen()),
            );
          }),
          const SizedBox(height: 6),
          _drawerSectionLabel('PREFERENCES'),
          _drawerTile(Icons.settings, 'General Settings', () {
            Navigator.pop(context);
            _openSettings();
          }),
          _drawerTile(Icons.help_outline, 'Help', () {
            Navigator.pop(context);
            Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const HelpScreen()));
          }),
          const SizedBox(height: 6),
          _drawerSectionLabel('ACCOUNT'),
          _drawerTile(
            Icons.logout,
            'Logout',
            _logout,
            iconColor: const Color(0xFFFF5940),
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

  Widget _drawerSectionLabel(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 6),
      child: Text(
        title,
        style: GoogleFonts.montserrat(
          color: Colors.white38,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _drawerTile(
    IconData icon,
    String label,
    VoidCallback onTap, {
    Color iconColor = const Color(0xFFFF1E00),
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: ListTile(
        shape: const StadiumBorder(),
        minLeadingWidth: 0,
        horizontalTitleGap: 10,
        leading: Icon(icon, color: iconColor, size: 20),
        title: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.montserrat(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}
