import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/services/call_audio_service.dart';
import 'package:relyapp/services/call_kit_service.dart';
import 'package:relyapp/services/response_service.dart';

/// Displays an Uncertainty Mode generated response in a realistic format:
/// Incoming Call (native dialer + in-call audio), Message, or Reminder.
class FakeResponseScreen extends StatefulWidget {
  const FakeResponseScreen({super.key, required this.response});

  final UncertaintyResponse response;

  @override
  State<FakeResponseScreen> createState() => _FakeResponseScreenState();
}

class _FakeResponseScreenState extends State<FakeResponseScreen>
    with SingleTickerProviderStateMixin {
  static const _callBackground = Color(0xFF0B1015);
  static const _callSurface = Color(0xFF151D25);
  static const _acceptGreen = Color(0xFF2ECC71);
  static const _declineRed = Color(0xFFE5484D);
  static const _incomingBlue = Color(0xFF3B82F6);

  late final AnimationController _pulseController;
  final CallKitService _callKit = CallKitService();
  final CallAudioService _audio = CallAudioService();

  Timer? _callTimer;
  Timer? _connectDelay;
  StreamSubscription<CallEvent?>? _callKitEvents;

  String? _callId;
  bool _nativeCallShown = false;
  bool _suppressNativeEnded = false;
  bool _callAccepted = false;
  bool _isConnecting = false;
  bool _callerFinished = false;
  bool _isMuted = false;
  bool _isSpeaker = false;
  bool _isLeaving = false;
  int _callSeconds = 0;
  int _activeLine = -1;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );

    if (widget.response.format == UncertaintyFormat.call) {
      _pulseController.repeat(reverse: true);
      unawaited(_startIncomingCall());
    }
  }

  @override
  void dispose() {
    _callTimer?.cancel();
    _connectDelay?.cancel();
    _callKitEvents?.cancel();
    _pulseController.dispose();

    final id = _callId;
    if (id != null && !_isLeaving) {
      unawaited(_callKit.endCall(id));
    }
    unawaited(_audio.dispose());

    super.dispose();
  }

  Future<void> _startIncomingCall() async {
    if (CallKitService.isSupported) {
      _callKitEvents = _callKit.events.listen(_handleCallKitEvent);
      final id = _callKit.createCallId();
      _callId = id;

      final result = await _callKit.showIncomingCall(
        id: id,
        callerName: widget.response.callerOrSender,
        handle: _dialableNumber(widget.response.phoneOrSubtitle),
      );
      _nativeCallShown = result.shown;

      if (!result.shown && mounted && !_callAccepted && !_isLeaving) {
        await _audio.startRinging();
      }
      return;
    }

    await _audio.startRinging();
  }

  void _handleCallKitEvent(CallEvent? event) {
    if (!mounted || event == null) return;

    final eventId = _eventCallId(event);
    if (eventId != null && _callId != null && eventId != _callId) return;

    if (event is CallEventActionCallAccept) {
      unawaited(_acceptCall(fromCallKit: true));
    } else if (event is CallEventActionCallEnded &&
        _suppressNativeEnded &&
        _callAccepted) {
      // We ended the native notification-only session ourselves after the
      // user answered from the in-app dialer; keep the fake call running.
      _suppressNativeEnded = false;
    } else if (event is CallEventActionCallDecline ||
        event is CallEventActionCallEnded ||
        event is CallEventActionCallTimeout) {
      unawaited(_dismissCall());
    } else if (event is CallEventActionCallToggleMute) {
      if (_isMuted != event.isMuted) {
        setState(() => _isMuted = event.isMuted);
        unawaited(_audio.setMuted(event.isMuted));
      }
    }
  }

  String? _eventCallId(CallEvent event) {
    if (event is CallEventActionCallAccept) return event.callKitParams.id;
    if (event is CallEventActionCallDecline) return event.callKitParams.id;
    if (event is CallEventActionCallEnded) return event.callKitParams.id;
    if (event is CallEventActionCallTimeout) return event.id;
    if (event is CallEventActionCallToggleMute) return event.id;
    return null;
  }

  Future<void> _acceptCall({bool fromCallKit = false}) async {
    if (_callAccepted || _isLeaving) return;

    _pulseController.stop();
    unawaited(_audio.stopRinging());
    // Warm up browsers' audio + speech engines while the tap gesture is active.
    unawaited(_audio.primeForUserGesture());
    unawaited(HapticFeedback.mediumImpact());

    setState(() {
      _callAccepted = true;
      _isConnecting = true;
      _activeLine = -1;
    });
    _startCallTimer();

    final id = _callId;
    if (id != null) {
      if (!fromCallKit && _nativeCallShown) {
        // The native session was only showing a notification; close it so its
        // ringtone and service stop, while our in-app call takes over.
        _suppressNativeEnded = true;
        unawaited(_callKit.endCall(id));
      } else {
        unawaited(_callKit.setConnected(id));
      }
    }

    _connectDelay = Timer(
      const Duration(milliseconds: 1500),
      () => unawaited(_beginCallAudio()),
    );
  }

  Future<void> _beginCallAudio() async {
    if (!mounted || _isLeaving || !_callAccepted) return;

    setState(() => _isConnecting = false);

    await _audio.beginCall(
      lines: widget.response.scriptLines,
      language: widget.response.language,
      speaker: _isSpeaker,
      muted: _isMuted,
      onLineStarted: (index, _) {
        if (!mounted) return;
        setState(() => _activeLine = index);
      },
      onFinished: () {
        if (!mounted) return;
        setState(() => _callerFinished = true);
      },
    );
  }

  void _startCallTimer() {
    _callTimer?.cancel();
    _callTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _callSeconds++);
    });
  }

  Future<void> _dismissCall() async {
    if (_isLeaving) return;
    _isLeaving = true;

    _callTimer?.cancel();
    _connectDelay?.cancel();

    await _audio.stop();

    final id = _callId;
    if (id != null) {
      await _callKit.endCall(id);
    }

    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  Future<void> _toggleMute() async {
    final next = !_isMuted;
    setState(() => _isMuted = next);
    await _audio.setMuted(next);

    final id = _callId;
    if (id != null) {
      unawaited(_callKit.setMuted(id, next));
    }
  }

  Future<void> _toggleSpeaker() async {
    final next = !_isSpeaker;
    setState(() => _isSpeaker = next);
    await _audio.setSpeaker(next);
  }

  void _endOrDismiss() {
    _callTimer?.cancel();
    Navigator.of(context).pop();
  }

  String _formatCallDuration(int totalSeconds) {
    final minutes = (totalSeconds ~/ 60) % 60;
    final seconds = totalSeconds % 60;
    final hours = totalSeconds ~/ 3600;

    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$mm:$ss';
    return '$mm:$ss';
  }

  String _displayPhone(String raw) {
    final afterBullet = raw.split('•').last.trim();
    return afterBullet.isNotEmpty ? afterBullet : raw.trim();
  }

  String? _dialableNumber(String raw) {
    final match = RegExp(r'\+?[\d][\d\s-]{6,}').firstMatch(raw);
    return match?.group(0)?.trim();
  }

  String get _captionText {
    if (_callerFinished) {
      return '${widget.response.callerOrSender} has finished speaking. '
          'You can end the call when you are ready.';
    }
    if (_isMuted) return 'Muted — caller audio is paused.';
    final lines = widget.response.scriptLines;
    if (_activeLine >= 0 && _activeLine < lines.length) {
      return lines[_activeLine];
    }
    if (_isConnecting) return 'Connecting securely…';
    return 'Caller audio is starting…';
  }

  String get _statusText {
    if (_isConnecting) return 'CONNECTING • MOBILE';
    if (_callerFinished) return 'CONNECTED • CALL ENDED';
    return 'CONNECTED • MOBILE';
  }

  @override
  Widget build(BuildContext context) {
    return switch (widget.response.format) {
      UncertaintyFormat.call => _buildCallUI(context),
      UncertaintyFormat.message => _buildMessageUI(context),
      UncertaintyFormat.reminder => _buildReminderUI(context),
    };
  }

  Widget _buildCallUI(BuildContext context) {
    final accent = _callAccepted ? _acceptGreen : _incomingBlue;

    return Scaffold(
      backgroundColor: _callBackground,
      body: Stack(
        children: [
          Positioned.fill(child: _DialerBackground(accent: accent)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
              child: Column(
                children: [
                  _buildCallTopBar(),
                  Expanded(
                    child: _callAccepted
                        ? _buildInCallBody()
                        : _buildIncomingBody(),
                  ),
                  _callAccepted
                      ? _buildInCallControls()
                      : _buildIncomingControls(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCallTopBar() {
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Text(
            _callAccepted ? 'ONGOING CALL' : 'INCOMING CALL',
            style: GoogleFonts.montserrat(
              color: Colors.white.withValues(alpha: 0.54),
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
          const Spacer(),
          if (_callAccepted)
            IconButton(
              tooltip: 'Caller script',
              onPressed: _showScriptSheet,
              icon: const Icon(Icons.subtitles_outlined, size: 21),
              color: Colors.white.withValues(alpha: 0.72),
            )
          else
            Text(
              'SIM 1',
              style: GoogleFonts.montserrat(
                color: Colors.white.withValues(alpha: 0.4),
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.1,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildIncomingBody() {
    final response = widget.response;

    return Column(
      children: [
        const Spacer(flex: 2),
        ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1.04).animate(
            CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
          ),
          child: _CallerAvatar(
            name: response.callerOrSender,
            size: 124,
            showRings: true,
          ),
        ),
        const SizedBox(height: 30),
        Text(
          response.callerOrSender,
          textAlign: TextAlign.center,
          style: GoogleFonts.montserrat(
            color: Colors.white,
            fontSize: 32,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _displayPhone(response.phoneOrSubtitle),
          textAlign: TextAlign.center,
          style: GoogleFonts.montserrat(
            color: Colors.white.withValues(alpha: 0.62),
            fontSize: 16,
            fontWeight: FontWeight.w400,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.phone_in_talk_outlined,
              size: 14,
              color: _incomingBlue.withValues(alpha: 0.9),
            ),
            const SizedBox(width: 6),
            Text(
              'Incoming mobile call',
              style: GoogleFonts.montserrat(
                color: Colors.white.withValues(alpha: 0.42),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const Spacer(flex: 3),
      ],
    );
  }

  Widget _buildInCallBody() {
    final response = widget.response;

    return Column(
      children: [
        const Spacer(flex: 1),
        _CallerAvatar(name: response.callerOrSender, size: 92),
        const SizedBox(height: 18),
        Text(
          response.callerOrSender,
          textAlign: TextAlign.center,
          style: GoogleFonts.montserrat(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _displayPhone(response.phoneOrSubtitle),
          textAlign: TextAlign.center,
          style: GoogleFonts.montserrat(
            color: Colors.white.withValues(alpha: 0.5),
            fontSize: 14,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          _formatCallDuration(_callSeconds),
          style: GoogleFonts.montserrat(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w500,
            letterSpacing: 1.4,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 7),
        Text(
          _statusText,
          style: GoogleFonts.montserrat(
            color: _callerFinished
                ? _acceptGreen.withValues(alpha: 0.75)
                : Colors.white.withValues(alpha: 0.34),
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.25,
          ),
        ),
        const Spacer(flex: 1),
        _buildCaptionArea(),
        const Spacer(flex: 1),
      ],
    );
  }

  Widget _buildCaptionArea() {
    final text = _captionText;
    final isLive = !_callerFinished && !_isConnecting && !_isMuted;

    return Container(
      constraints: const BoxConstraints(minHeight: 92, maxHeight: 128),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.055),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.075)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isLive
                        ? _acceptGreen
                        : Colors.white.withValues(alpha: 0.28),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  isLive ? 'CALLER' : 'CALL STATUS',
                  style: GoogleFonts.montserrat(
                    color: Colors.white.withValues(alpha: 0.4),
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.3,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              child: Text(
                text,
                key: ValueKey<String>('$_activeLine|$text'),
                textAlign: TextAlign.center,
                style: GoogleFonts.montserrat(
                  color: Colors.white.withValues(alpha: 0.9),
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIncomingControls() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _DialerActionButton(
            icon: Icons.call_end_rounded,
            label: 'Decline',
            color: _declineRed,
            onTap: () => unawaited(_dismissCall()),
          ),
          _DialerActionButton(
            icon: Icons.call_rounded,
            label: 'Answer',
            color: _acceptGreen,
            onTap: () => unawaited(_acceptCall()),
          ),
        ],
      ),
    );
  }

  Widget _buildInCallControls() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InCallControlButton(
            icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
            label: _isMuted ? 'Muted' : 'Mute',
            active: _isMuted,
            onTap: () => unawaited(_toggleMute()),
          ),
          _InCallControlButton(
            icon: _isSpeaker
                ? Icons.volume_up_rounded
                : Icons.volume_down_rounded,
            label: 'Speaker',
            active: _isSpeaker,
            onTap: () => unawaited(_toggleSpeaker()),
          ),
          _DialerActionButton(
            icon: Icons.call_end_rounded,
            label: 'End call',
            color: _declineRed,
            size: 64,
            onTap: () => unawaited(_dismissCall()),
          ),
        ],
      ),
    );
  }

  void _showScriptSheet() {
    final response = widget.response;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _callSurface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 2, 22, 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Caller script',
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${response.callerOrSender} • ${response.language.label}',
                  style: GoogleFonts.montserrat(
                    color: Colors.white.withValues(alpha: 0.5),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 18),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.5,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      children: response.scriptLines.asMap().entries.map((
                        entry,
                      ) {
                        final isActive = entry.key == _activeLine;
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: isActive
                                ? _acceptGreen.withValues(alpha: 0.1)
                                : Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isActive
                                  ? _acceptGreen.withValues(alpha: 0.4)
                                  : Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Text(
                            entry.value,
                            style: GoogleFonts.montserrat(
                              color: Colors.white.withValues(
                                alpha: isActive ? 0.95 : 0.7,
                              ),
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'The script is spoken automatically on this call.',
                  style: GoogleFonts.montserrat(
                    color: Colors.white.withValues(alpha: 0.34),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMessageUI(BuildContext context) {
    final r = widget.response;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161616),
        foregroundColor: Colors.white,
        title: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: const Color(0xFFFF1E00),
              child: Text(
                r.callerOrSender.isNotEmpty
                    ? r.callerOrSender[0].toUpperCase()
                    : 'M',
                style: GoogleFonts.montserrat(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.callerOrSender,
                  style: GoogleFonts.montserrat(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  r.phoneOrSubtitle,
                  style: GoogleFonts.montserrat(
                    fontSize: 11,
                    color: Colors.white60,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Text(
                'TODAY • NOW',
                style: GoogleFonts.montserrat(
                  color: Colors.white38,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 20),
            ...r.scriptLines.map(
              (line) => Container(
                margin: const EdgeInsets.only(bottom: 12, right: 36),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF161616),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(4),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(18),
                  ),
                  border: Border.all(color: Colors.white10),
                ),
                child: Text(
                  line,
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: _endOrDismiss,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF1E00),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  'DONE — EXIT SITUATION',
                  style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReminderUI(BuildContext context) {
    final r = widget.response;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: const Color(0xFF161616),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: const Color(0xFFFF1E00),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.notifications_active,
                          color: Color(0xFFFF1E00),
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            r.callerOrSender.toUpperCase(),
                            style: GoogleFonts.montserrat(
                              color: const Color(0xFFFF5940),
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      r.headline,
                      style: GoogleFonts.montserrat(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      r.phoneOrSubtitle,
                      style: GoogleFonts.montserrat(
                        color: Colors.white60,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 18),
                    ...r.scriptLines.map(
                      (line) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          line,
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 15,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _endOrDismiss,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFF1E00),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    'ACKNOWLEDGE REMINDER',
                    style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialerBackground extends StatelessWidget {
  const _DialerBackground({required this.accent});

  final Color accent;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF121A21), Color(0xFF080C10)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -150,
            left: -110,
            child: Container(
              width: 360,
              height: 360,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    accent.withValues(alpha: 0.22),
                    accent.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -190,
            right: -130,
            child: Container(
              width: 380,
              height: 380,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    accent.withValues(alpha: 0.11),
                    accent.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CallerAvatar extends StatelessWidget {
  const _CallerAvatar({
    required this.name,
    required this.size,
    this.showRings = false,
  });

  final String name;
  final double size;
  final bool showRings;

  String get _initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts[0].substring(0, 1)}${parts[1].substring(0, 1)}'
        .toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final avatar = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF33444F), Color(0xFF111920)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.38),
            blurRadius: 30,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Center(
        child: Text(
          _initials,
          style: GoogleFonts.montserrat(
            color: Colors.white.withValues(alpha: 0.9),
            fontSize: size * 0.32,
            fontWeight: FontWeight.w600,
            letterSpacing: 1,
          ),
        ),
      ),
    );

    if (!showRings) return avatar;

    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: size + 38,
          height: size + 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.045)),
          ),
        ),
        Container(
          width: size + 20,
          height: size + 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
          ),
        ),
        avatar,
      ],
    );
  }
}

class _DialerActionButton extends StatelessWidget {
  const _DialerActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
    this.size = 74,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: label,
          child: Material(
            color: color,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: size,
                height: size,
                child: Icon(icon, color: Colors.white, size: size * 0.42),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: GoogleFonts.montserrat(
            color: Colors.white.withValues(alpha: 0.68),
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _InCallControlButton extends StatelessWidget {
  const _InCallControlButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          toggled: active,
          label: label,
          child: Material(
            color: active ? Colors.white : Colors.white.withValues(alpha: 0.1),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 64,
                height: 64,
                child: Icon(
                  icon,
                  color: active ? const Color(0xFF0B1015) : Colors.white,
                  size: 27,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          label,
          style: GoogleFonts.montserrat(
            color: Colors.white.withValues(alpha: active ? 0.92 : 0.58),
            fontSize: 13,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
