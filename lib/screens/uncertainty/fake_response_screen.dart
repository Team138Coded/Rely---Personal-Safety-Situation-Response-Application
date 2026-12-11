import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_show_when_locked/flutter_show_when_locked.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:relyapp/services/call_audio_service.dart';
import 'package:relyapp/services/call_kit_service.dart';
import 'package:relyapp/services/fake_event_notification_service.dart';
import 'package:relyapp/services/response_service.dart';
import 'package:relyapp/services/screen_wake_service.dart';
import 'package:relyapp/services/system_sound_service.dart';
import 'package:relyapp/utils/fake_event_delay.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Displays an Uncertainty Mode generated response in a realistic format:
/// Incoming Call (native dialer + in-call audio), Message, or Reminder.
class FakeResponseScreen extends StatefulWidget {
  const FakeResponseScreen({
    super.key,
    required this.response,
    this.delay = Duration.zero,
    this.aiResponseFuture,
  });

  final UncertaintyResponse response;

  /// Countdown before the fake event appears. Zero shows it immediately.
  final Duration delay;

  /// Background Gemini upgrade created after the screen is already visible.
  /// The instant fallback above is shown at 0 ms; if this future resolves
  /// before the scheduled event activates, its richer script replaces it.
  /// Network failures are ignored and the instant script stays in place.
  final Future<UncertaintyResponse>? aiResponseFuture;

  @override
  State<FakeResponseScreen> createState() => _FakeResponseScreenState();
}

class _FakeResponseScreenState extends State<FakeResponseScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // Authentic Google Phone / Redmi 13 warm dark charcoal palette
  static const _callBackground = Color(0xFF1C1917);
  static const _callBackgroundTop = Color(0xFF231F1D);
  static const _callSurface = Color(0xFF2E2926);
  static const _callSurfaceSubtle = Color(0xFF26211E);
  static const _activePeach = Color(0xFFF5D8C8);
  static const _textPrimary = Color(0xFFF2ECE9);
  static const _textSecondary = Color(0xFFC2B7B0);
  static const _simTeal = Color(0xFF6BC4D4);
  static const _answerGreen = Color(0xFF2E8B57);
  static const _endCallCoral = Color(0xFFE25B53);

  late final AnimationController _pulseController;
  final CallKitService _callKit = CallKitService();
  final CallAudioService _audio = CallAudioService();
  final ResponseService _responseService = ResponseService();
  final SpeechToText _speech = SpeechToText();

  Timer? _callTimer;
  Timer? _listenTimeout;
  StreamSubscription<CallEvent?>? _callKitEvents;

  String? _callId;
  bool _nativeCallShown = false;
  bool _suppressNativeEnded = false;
  bool _callAccepted = false;
  bool _isConnecting = false;
  bool _callerFinished = false;
  bool _isMuted = false;
  bool _isSpeaker = false;
  bool _showKeypad = false;
  bool _showMoreSheet = false;
  bool _isLeaving = false;
  bool _speechInitialized = false;
  bool _speechAvailable = false;
  bool _isListening = false;
  bool _awaitingUserTurn = false;
  bool _speechFailureNotified = false;
  int _callSeconds = 0;
  int _activeLine = -1;
  int _replyActive = -1;
  double _swipeDragOffset = 0.0;
  String _dtmfDigits = '';
  String _liveTranscript = '';
  List<String> _replyScript = const [];
  final List<Map<String, String>> _conversation = [];
  late UncertaintyResponse _response;
  final TextEditingController _smsController = TextEditingController();
  final ScrollController _smsScrollController = ScrollController();
  final List<_SmsEntry> _smsMessages = [];
  bool _smsTyping = false;
  bool _smsSpeechInitialized = false;
  bool _smsSpeechAvailable = false;
  bool _smsListening = false;
  Timer? _smsListenTimeout;
  Timer? _delayTimer;
  bool _eventActivated = false;
  Duration _delayRemaining = Duration.zero;
  Timer? _bannerTimer;
  bool _showTopBanner = false;
  String _bannerText = '';
  Timer? _reminderSnoozeTimer;
  bool _reminderSnoozed = false;
  DateTime _reminderTime = DateTime.now();
  DateTime? _delayTarget;
  bool _lockScreenEngaged = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _response = widget.response;
    if (widget.aiResponseFuture != null) {
      unawaited(_applyBackgroundAiResponse());
    }
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );

    // Start the opening-line Gemini/TTS work as soon as a delay is chosen, not
    // at 00:00. The greeting is then already in the neural audio cache and the
    // call starts speaking the instant the timer fires or Answer is tapped.
    if (_response.format == UncertaintyFormat.call) {
      unawaited(_prepareScheduledGreeting());
    }
    if (widget.delay > Duration.zero) {
      unawaited(FakeEventNotificationService.instance.initialize());
    }

    if (widget.delay > Duration.zero) {
      _delayRemaining = widget.delay;
      _scheduleEvent();
    } else {
      _activateEvent();
    }
  }

  /// Applies the background Gemini script only while the screen is still
  /// counting down. Once the call/message/reminder has activated, the instant
  /// script is already in use and must not be swapped mid-event.
  Future<void> _applyBackgroundAiResponse() async {
    final future = widget.aiResponseFuture;
    if (future == null) return;
    try {
      final aiResponse = await future;
      if (!mounted || _eventActivated) return;
      setState(() => _response = aiResponse);
      if (aiResponse.format == UncertaintyFormat.call) {
        unawaited(_prepareScheduledGreeting());
      }
    } catch (_) {
      // Keep the instant, persona/language-matched opening.
    }
  }

  Future<void> _prepareScheduledGreeting() async {
    if (_response.format != UncertaintyFormat.call) return;
    await _audio.preBufferFirstLine(
      _response.scriptLines,
      _response.language,
      voiceGender: _response.voiceGender,
      callerName: _response.activePersona,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _eventActivated) return;
    final target = _delayTarget;
    if (target != null && !DateTime.now().isBefore(target)) {
      _delayTimer?.cancel();
      _delayTimer = null;
      _activateEvent();
    }
  }

  /// Starts the countdown selected on the Uncertainty screen so the user can
  /// lock or pocket the phone before the fake event appears.
  void _scheduleEvent() {
    final target = DateTime.now().add(widget.delay);
    _delayTarget = target;
    _delayTimer?.cancel();
    _delayTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final remaining = target.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        timer.cancel();
        _activateEvent();
        return;
      }
      setState(() => _delayRemaining = remaining);
    });
  }

  void _activateEvent() {
    if (_eventActivated) return;
    _eventActivated = true;

    if (widget.delay > Duration.zero) {
      unawaited(_presentTriggeredEventOverLockScreen());
    }

    if (_response.format == UncertaintyFormat.call) {
      _pulseController.repeat(reverse: true);
      // Seed the live conversation with the caller's opening script so the
      // first Gemini reply already knows what was said before the user spoke.
      _conversation.addAll(
        _response.scriptLines
            .map((line) => line.trim())
            .where((line) => line.isNotEmpty)
            .map((line) => {'role': 'caller', 'text': line}),
      );
      unawaited(_startIncomingCall());
    } else if (_response.format == UncertaintyFormat.message) {
      if (_smsMessages.isEmpty) {
        _smsMessages.addAll(
          _response.scriptLines.map(
            (line) => _SmsEntry(text: line, outgoing: false),
          ),
        );
      }
      final arrival = _smsMessages.isEmpty
          ? _response.headline
          : _smsMessages.last.text;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _announceIncomingSms(arrival);
      });
    } else {
      _reminderTime = DateTime.now();
      unawaited(_startReminderAlert());
    }
    if (mounted) setState(() {});
  }

  /// Presents a 00:00 event over the lock screen without an unlock step.
  ///
  /// A high-priority full-screen notification is what brings the activity to
  /// the front on modern Android; the native screen-wake bridge turns the
  /// display on, and WakelockPlus keeps it awake while the call/message/
  /// reminder is on screen.
  Future<void> _presentTriggeredEventOverLockScreen() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    _lockScreenEngaged = true;
    try {
      await WakelockPlus.enable();
    } catch (e) {
      debugPrint('FakeResponseScreen: wakelock unavailable: $e');
    }
    try {
      await FlutterShowWhenLocked().show();
    } catch (e) {
      debugPrint('FakeResponseScreen: show-when-locked unavailable: $e');
    }
    try {
      await ScreenWakeService.instance.wake();
    } catch (e) {
      debugPrint('FakeResponseScreen: screen wake unavailable: $e');
    }

    final response = _response;
    final body = switch (response.format) {
      UncertaintyFormat.call =>
        response.scriptLines.isNotEmpty
            ? response.scriptLines.first
            : response.headline,
      UncertaintyFormat.message =>
        response.scriptLines.isNotEmpty
            ? response.scriptLines.last
            : response.headline,
      UncertaintyFormat.reminder =>
        response.scriptLines.isNotEmpty
            ? response.scriptLines.first
            : response.headline,
    };

    await FakeEventNotificationService.instance.showTriggeredEvent(
      format: response.format,
      callerName: response.format == UncertaintyFormat.reminder
          ? response.headline
          : response.activePersona,
      body: body,
    );
  }

  Future<void> _releaseLockScreen() async {
    if (!_lockScreenEngaged) return;
    _lockScreenEngaged = false;

    await FakeEventNotificationService.instance.cancel(_response.format);
    try {
      await ScreenWakeService.instance.release();
    } catch (e) {
      debugPrint('FakeResponseScreen: screen wake release failed: $e');
    }
    try {
      await FlutterShowWhenLocked().hide();
    } catch (e) {
      debugPrint('FakeResponseScreen: hide-when-locked failed: $e');
    }
    try {
      await WakelockPlus.disable();
    } catch (e) {
      debugPrint('FakeResponseScreen: wakelock disable failed: $e');
    }
  }

  /// Plays the device's real SMS notification tone and drops a realistic
  /// heads-up banner from the top of the screen.
  void _announceIncomingSms(String text) {
    if (!mounted || _isLeaving) return;
    _bannerTimer?.cancel();
    setState(() {
      _bannerText = text;
      _showTopBanner = true;
    });
    unawaited(SystemSoundService.instance.playNotification());
    _bannerTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showTopBanner = false);
    });
  }

  Future<void> _startReminderAlert() async {
    if (!mounted) return;
    setState(() {
      _reminderSnoozed = false;
      _reminderTime = DateTime.now();
    });
    final playingAlarm = await SystemSoundService.instance.playAlarm();
    if (!playingAlarm) {
      // Devices without a configured alarm tone still get the real system
      // notification channel rather than silence.
      await SystemSoundService.instance.playNotification();
    }
  }

  Future<void> _stopReminderAlert() async {
    _reminderSnoozeTimer?.cancel();
    _reminderSnoozeTimer = null;
    await SystemSoundService.instance.stop();
  }

  void _snoozeReminder() {
    unawaited(_stopReminderAlert());
    unawaited(_releaseLockScreen());
    setState(() => _reminderSnoozed = true);
    _reminderSnoozeTimer = Timer(const Duration(minutes: 5), () {
      if (mounted) unawaited(_startReminderAlert());
    });
  }

  void _dismissReminder() {
    unawaited(_stopReminderAlert());
    unawaited(_releaseLockScreen());
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  void _cancelScheduledEvent() {
    _delayTimer?.cancel();
    _delayTimer = null;
    unawaited(_releaseLockScreen());
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _callTimer?.cancel();
    _listenTimeout?.cancel();
    _smsListenTimeout?.cancel();
    _delayTimer?.cancel();
    _bannerTimer?.cancel();
    _reminderSnoozeTimer?.cancel();
    _callKitEvents?.cancel();
    _pulseController.dispose();
    _smsController.dispose();
    _smsScrollController.dispose();

    if (_response.format == UncertaintyFormat.reminder ||
        _response.format == UncertaintyFormat.call) {
      unawaited(SystemSoundService.instance.stop());
    }

    if (_isListening || _smsListening) {
      unawaited(_speech.stop());
    }

    unawaited(_releaseLockScreen());

    final id = _callId;
    if (id != null && !_isLeaving) {
      unawaited(_callKit.endCall(id));
    }
    unawaited(_audio.dispose());

    super.dispose();
  }

  Future<void> _startIncomingCall() async {
    // The Gemini caller script was already fetched before this screen opened,
    // so the instant the call begins ringing we synthesise the opening
    // sentence and warm the on-device voice. That happens before Answer, so
    // tapping Answer plays pre-buffered audio with no dead air.
    unawaited(
      _audio.preBufferFirstLine(
        _response.scriptLines,
        _response.language,
        voiceGender: _response.voiceGender,
        callerName: _response.activePersona,
      ),
    );

    if (CallKitService.isSupported) {
      // On Android the Flutter route we are already showing *is* our custom
      // stock-style Google Phone / Redmi call screen. Launching CallKit's
      // full-screen/notification activity on top of it made this UI flash for
      // a frame before a second call screen covered it. Keep the native
      // CallKit UI for iOS only and use the in-app screen + ringtone on
      // Android so Fake Call opens exactly one call screen.
      final useNativeCallUi = defaultTargetPlatform == TargetPlatform.iOS;
      if (useNativeCallUi) {
        _callKitEvents = _callKit.events.listen(_handleCallKitEvent);
        final id = _callKit.createCallId();
        _callId = id;

        final result = await _callKit.showIncomingCall(
          id: id,
          callerName: _response.callerOrSender,
          handle: _dialableNumber(_response.phoneOrSubtitle),
        );
        _nativeCallShown = result.shown;

        if (!result.shown && mounted && !_callAccepted && !_isLeaving) {
          await _audio.startRinging();
        }
        return;
      }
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
    // Cut the ringtone first so it never overlaps the first spoken line.
    await _audio.stopRinging();
    // Warm up browsers' audio + speech engines while the tap gesture is active.
    unawaited(_audio.primeForUserGesture());
    unawaited(HapticFeedback.mediumImpact());

    setState(() {
      _callAccepted = true;
      _isConnecting = true;
      _activeLine = -1;
    });
    _startCallTimer();
    // Ask for microphone/speech permission while the answer tap is still a
    // fresh user gesture so the two-way turn can start right after the script.
    unawaited(_initSpeech());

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

    // Upgrade 5: the opening line is already pre-buffered and the on-device
    // voice is warmed, so start the call audio immediately instead of holding
    // a long "Connecting…" gap. Audio begins within ~150 ms of the tap.
    unawaited(_beginCallAudio());
  }

  Future<void> _beginCallAudio() async {
    if (!mounted || _isLeaving || !_callAccepted) return;

    setState(() => _isConnecting = false);

    await _audio.beginCall(
      lines: _response.scriptLines,
      language: _response.language,
      speaker: _isSpeaker,
      muted: _isMuted,
      voiceGender: _response.voiceGender,
      callerName: _response.activePersona,
      onLineStarted: (index, _) {
        if (!mounted) return;
        setState(() => _activeLine = index);
      },
      onFinished: () {
        if (!mounted) return;
        setState(() => _callerFinished = true);
        _onCallerTurnFinished();
      },
    );
  }

  String get _speechLocale =>
      _response.language == CallScriptLanguage.urdu ? 'ur-PK' : 'en-US';

  Future<void> _initSpeech() async {
    if (_speechInitialized) return;
    try {
      var status = await Permission.microphone.status;
      if (!status.isGranted) {
        status = await Permission.microphone.request();
      }
      if (!status.isGranted) {
        _speechAvailable = false;
        _speechInitialized = true;
        if (mounted) setState(() {});
        _handleSpeechFailure();
        return;
      }
    } catch (e) {
      debugPrint('Two-way call microphone permission unavailable: $e');
    }
    try {
      _speechAvailable = await _speech.initialize(
        onStatus: _handleSpeechStatus,
        onError: (error) {
          debugPrint('Two-way call speech error: ${error.errorMsg}');
          _handleSpeechFailure();
        },
      );
    } catch (e) {
      debugPrint('Two-way call speech unavailable: $e');
      _speechAvailable = false;
    }
    _speechInitialized = true;
    if (!mounted) return;
    setState(() {});
    if (!_speechAvailable) _handleSpeechFailure();
  }

  void _handleSpeechStatus(String status) {
    if (!mounted) return;
    if (status == 'done' || status == 'notListening') {
      if (_isListening && _liveTranscript.trim().isEmpty) {
        setState(() {
          _isListening = false;
          _awaitingUserTurn = true;
        });
      }
    }
  }

  void _handleSpeechFailure() {
    if (!mounted || _isLeaving) return;
    _listenTimeout?.cancel();
    setState(() {
      _isListening = false;
      _awaitingUserTurn = true;
    });
    if (!_speechFailureNotified) {
      _speechFailureNotified = true;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Voice reply is unavailable here. Type your reply instead.',
          ),
        ),
      );
    }
  }

  /// Called whenever the caller finishes a turn. The user now speaks, unless
  /// they muted the call or speech recognition is unavailable.
  void _onCallerTurnFinished() {
    if (!mounted || _isLeaving || !_callAccepted) return;

    if (_isMuted) {
      setState(() => _awaitingUserTurn = true);
      return;
    }

    if (!_speechAvailable) {
      // Speech init is started during the Answer tap. If the caller finishes
      // speaking before it resolves, wait for it and then automatically start
      // listening instead of forcing the user to tap "Speak reply".
      if (!_speechInitialized) {
        unawaited(_ensureSpeechThenListen());
        return;
      }
      setState(() => _awaitingUserTurn = true);
      return;
    }

    // Browsers only allow the microphone from a direct user gesture, so Web
    // waits for the "Speak reply" tap instead of auto-starting recognition.
    if (kIsWeb) {
      setState(() => _awaitingUserTurn = true);
      return;
    }

    unawaited(_startListening());
  }

  Future<void> _ensureSpeechThenListen() async {
    await _initSpeech();
    if (!mounted || _isLeaving || !_callAccepted) return;
    if (_speechAvailable && !_isMuted) {
      await _startListening();
    } else {
      setState(() => _awaitingUserTurn = true);
    }
  }

  Future<void> _startListening() async {
    if (!mounted || _isLeaving || !_callAccepted || _isMuted) return;
    if (!_speechInitialized) await _initSpeech();
    if (!_speechAvailable) return;

    setState(() {
      _isListening = true;
      _awaitingUserTurn = false;
      _liveTranscript = '';
      _replyScript = const [];
      _replyActive = -1;
      _activeLine = -1;
      _callerFinished = false;
    });

    try {
      await _speech.listen(
        onResult: _handleSpeechResult,
        listenOptions: SpeechListenOptions(
          localeId: _speechLocale,
          listenFor: const Duration(seconds: 8),
          pauseFor: const Duration(seconds: 3),
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.confirmation,
        ),
      );
    } catch (e) {
      debugPrint('Two-way call listen failed: $e');
      _handleSpeechFailure();
      return;
    }

    _listenTimeout?.cancel();
    _listenTimeout = Timer(const Duration(seconds: 10), () {
      if (!mounted || !_isListening) return;
      unawaited(_speech.stop());
      setState(() {
        _isListening = false;
        _awaitingUserTurn = true;
      });
    });
  }

  void _handleSpeechResult(SpeechRecognitionResult result) {
    if (!mounted) return;
    final text = result.recognizedWords.trim();
    if (text.isEmpty) return;

    setState(() => _liveTranscript = text);

    if (result.finalResult) {
      _listenTimeout?.cancel();
      unawaited(_stopListeningAndReply(text));
    }
  }

  Future<void> _stopListeningAndReply(String transcript) async {
    try {
      await _speech.stop();
    } catch (_) {
      // Ignore recognizer shutdown races.
    }
    if (!mounted || _isLeaving) return;
    setState(() {
      _isListening = false;
      _liveTranscript = '';
      _awaitingUserTurn = false;
    });
    await _handleUserUtterance(transcript);
  }

  Future<void> _handleUserUtterance(String transcript) async {
    final text = transcript.trim();
    if (text.isEmpty || _isLeaving || !_callAccepted) return;

    unawaited(HapticFeedback.selectionClick());
    _conversation.add({'role': 'user', 'text': text});
    setState(() {
      _awaitingUserTurn = false;
      _isListening = false;
      _replyScript = const [];
      _replyActive = -1;
      _activeLine = -1;
      _callerFinished = false;
    });

    final reply = await _responseService.generateConversationReply(
      scenario: _response,
      userTranscript: text,
      history: List<Map<String, String>>.from(_conversation),
    );

    if (!mounted || _isLeaving) return;

    final safeReply = (reply ?? '').trim();
    if (safeReply.isEmpty) {
      setState(() => _awaitingUserTurn = true);
      return;
    }

    _conversation.add({'role': 'caller', 'text': safeReply});
    final sentences = safeReply
        .replaceAll(RegExp(r'\s+'), ' ')
        .split(RegExp(r'(?<=[.!?۔؟])\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    setState(() {
      _replyScript = sentences.isEmpty ? [safeReply] : sentences;
      _replyActive = -1;
    });

    await _audio.speakReplyText(
      safeReply,
      onSentenceStarted: (index, _) {
        if (!mounted) return;
        setState(() => _replyActive = index);
      },
      onFinished: () {
        if (!mounted) return;
        setState(() {
          _replyScript = const [];
          _replyActive = -1;
        });
        _onCallerTurnFinished();
      },
    );
  }

  Future<void> _promptTextReply() async {
    final controller = TextEditingController();
    final submitted = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _callSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(sheetContext).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Type your reply',
              style: GoogleFonts.roboto(
                color: _textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'The caller will answer out loud and on screen.',
              style: GoogleFonts.roboto(color: _textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              autofocus: true,
              style: GoogleFonts.roboto(color: _textPrimary),
              cursorColor: _activePeach,
              decoration: InputDecoration(
                hintText: _response.language == CallScriptLanguage.urdu
                    ? 'اپنا جواب لکھیں…'
                    : 'Type your reply…',
                hintStyle: GoogleFonts.roboto(color: _textSecondary),
                filled: true,
                fillColor: _callSurfaceSubtle,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
              onSubmitted: (value) => Navigator.of(sheetContext).pop(value),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.roboto(color: _textSecondary),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _activePeach,
                      foregroundColor: _callBackground,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () =>
                        Navigator.of(sheetContext).pop(controller.text),
                    child: Text(
                      'Send',
                      style: GoogleFonts.roboto(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (submitted != null && submitted.trim().isNotEmpty) {
      await _handleUserUtterance(submitted);
    }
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
    _listenTimeout?.cancel();

    if (_isListening) {
      try {
        await _speech.stop();
      } catch (_) {
        // Ignore recognizer shutdown races.
      }
    }

    await _audio.stop();
    await _releaseLockScreen();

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

    if (next) {
      // Mute pauses both the caller audio and the listening turn.
      _listenTimeout?.cancel();
      if (_isListening) {
        try {
          await _speech.stop();
        } catch (_) {
          // Ignore recognizer shutdown races.
        }
      }
      setState(() {
        _isListening = false;
        _awaitingUserTurn = true;
      });
    }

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
    unawaited(_releaseLockScreen());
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
    final number = afterBullet.isNotEmpty ? afterBullet : raw.trim();
    if (number.toLowerCase().startsWith('mobile')) {
      return number;
    }
    return 'Mobile $number';
  }

  String? _dialableNumber(String raw) {
    final match = RegExp(r'\+?[\d][\d\s-]{6,}').firstMatch(raw);
    return match?.group(0)?.trim();
  }

  String get _captionText {
    if (_isListening) {
      return _liveTranscript.isEmpty
          ? 'Listening… speak your reply now.'
          : _liveTranscript;
    }
    if (_replyActive >= 0 && _replyActive < _replyScript.length) {
      return _replyScript[_replyActive];
    }
    if (_awaitingUserTurn) {
      return _isMuted
          ? 'Muted — unmute or type your reply'
          : 'Your turn — speak or type a reply';
    }
    if (_callerFinished) {
      return '${_response.callerOrSender} has finished speaking.';
    }
    if (_isMuted) return 'Muted — caller audio paused';
    final lines = _response.scriptLines;
    if (_activeLine >= 0 && _activeLine < lines.length) {
      return lines[_activeLine];
    }
    if (_isConnecting) return 'Connecting…';
    // Never leave the user on a dead "Call audio starting…" caption: the
    // pre-buffered opening is already known, so show it until the first line
    // is spoken.
    return lines.isNotEmpty ? lines.first : 'Connected';
  }

  @override
  Widget build(BuildContext context) {
    if (!_eventActivated) return _buildDelayWaitUI(context);
    return switch (_response.format) {
      UncertaintyFormat.call => _buildCallUI(context),
      UncertaintyFormat.message => _buildMessageUI(context),
      UncertaintyFormat.reminder => _buildReminderUI(context),
    };
  }

  Widget _buildDelayWaitUI(BuildContext context) {
    final r = _response;
    final title = switch (r.format) {
      UncertaintyFormat.call => 'Incoming call scheduled',
      UncertaintyFormat.message => 'Message scheduled',
      UncertaintyFormat.reminder => 'Reminder scheduled',
    };
    return Scaffold(
      backgroundColor: _callBackground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(),
              Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  color: _callSurface,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white12),
                ),
                child: Icon(
                  r.format == UncertaintyFormat.call
                      ? Icons.call
                      : r.format == UncertaintyFormat.message
                      ? Icons.sms
                      : Icons.alarm,
                  color: _activePeach,
                  size: 40,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                title,
                textAlign: TextAlign.center,
                style: GoogleFonts.roboto(
                  color: _textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Triggers automatically in',
                style: GoogleFonts.roboto(color: _textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 10),
              Text(
                FakeEventDelay.countdown(_delayRemaining),
                style: GoogleFonts.roboto(
                  color: _activePeach,
                  fontSize: 44,
                  fontWeight: FontWeight.w300,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Lock or pocket your phone now. '
                '${r.callerOrSender} will appear naturally when the timer ends.',
                textAlign: TextAlign.center,
                style: GoogleFonts.roboto(
                  color: _textSecondary,
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton(
                  onPressed: _cancelScheduledEvent,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _textPrimary,
                    side: const BorderSide(color: Colors.white24),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    'Cancel scheduled ${r.format.name}',
                    style: GoogleFonts.roboto(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCallUI(BuildContext context) {
    return Scaffold(
      backgroundColor: _callBackground,
      body: Stack(
        children: [
          const Positioned.fill(child: _DialerBackground()),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
              child: Column(
                children: [
                  Expanded(
                    child: _callAccepted
                        ? _buildInCallBody()
                        : _buildIncomingBody(),
                  ),
                  if (_callAccepted && _showKeypad) ...[
                    _buildInCallKeypadPanel(),
                    const SizedBox(height: 16),
                  ],
                  _callAccepted
                      ? _buildInCallControls()
                      : _buildIncomingControls(),
                ],
              ),
            ),
          ),
          if (_callAccepted && _showMoreSheet)
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() => _showMoreSheet = false),
                child: Container(
                  color: Colors.black.withValues(alpha: 0.45),
                  alignment: Alignment.bottomCenter,
                  child: GestureDetector(
                    onTap: () {},
                    child: _buildMoreOverlayPanel(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSimCaption(String prefix) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$prefix ',
            style: GoogleFonts.roboto(
              color: _textSecondary,
              fontSize: 15,
              fontWeight: FontWeight.w400,
            ),
          ),
          TextSpan(
            text: 'SIM 1',
            style: GoogleFonts.roboto(
              color: _simTeal,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }

  Widget _buildIncomingBody() {
    final response = _response;

    return Column(
      children: [
        const SizedBox(height: 28),
        _buildSimCaption('Call via'),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            response.callerOrSender,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.roboto(
              color: _textPrimary,
              fontSize: 38,
              fontWeight: FontWeight.w400,
              letterSpacing: -0.3,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          _displayPhone(response.phoneOrSubtitle),
          textAlign: TextAlign.center,
          style: GoogleFonts.roboto(
            color: _textSecondary,
            fontSize: 16,
            fontWeight: FontWeight.w400,
            letterSpacing: 0.15,
          ),
        ),
        const Spacer(),
      ],
    );
  }

  Widget _buildInCallBody() {
    final response = _response;

    return Column(
      children: [
        const SizedBox(height: 18),
        _buildSimCaption('Calling via'),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            response.callerOrSender,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.roboto(
              color: _textPrimary,
              fontSize: 34,
              fontWeight: FontWeight.w400,
              letterSpacing: -0.3,
              height: 1.14,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _displayPhone(response.phoneOrSubtitle),
          textAlign: TextAlign.center,
          style: GoogleFonts.roboto(
            color: _textSecondary,
            fontSize: 15,
            fontWeight: FontWeight.w400,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _isConnecting ? 'Connecting…' : _formatCallDuration(_callSeconds),
          style: GoogleFonts.roboto(
            color: _textPrimary.withValues(alpha: 0.9),
            fontSize: 15,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.8,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const Spacer(flex: 2),
        if (!_showKeypad) ...[
          _CallerAvatar(name: response.callerOrSender, size: 128),
          const Spacer(flex: 2),
          _buildCaptionArea(),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _buildCaptionArea() {
    final text = _captionText;
    final isListening = _isListening;
    final isLive =
        !_isConnecting &&
        !_isMuted &&
        (isListening ||
            _replyActive >= 0 ||
            (!_callerFinished && _activeLine >= 0));

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: _callSurfaceSubtle.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _activePeach.withValues(alpha: isLive ? 0.24 : 0.08),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isListening)
                Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: const BoxDecoration(
                    color: _answerGreen,
                    shape: BoxShape.circle,
                  ),
                )
              else
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: isLive
                        ? _activePeach
                        : _textSecondary.withValues(alpha: 0.45),
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                isListening
                    ? 'LISTENING…'
                    : isLive
                    ? 'LIVE CAPTIONS'
                    : 'CALL STATUS',
                style: GoogleFonts.roboto(
                  color: isListening
                      ? _answerGreen
                      : _textSecondary.withValues(alpha: 0.72),
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: Text(
              text,
              key: ValueKey<String>(
                '$_activeLine|$_replyActive|$_isListening|$text',
              ),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.roboto(
                color: _textPrimary.withValues(alpha: 0.94),
                fontSize: 14,
                fontWeight: FontWeight.w400,
                height: 1.4,
              ),
            ),
          ),
          if (_awaitingUserTurn) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: () => unawaited(_startListening()),
                  icon: const Icon(
                    Icons.mic_rounded,
                    size: 16,
                    color: _activePeach,
                  ),
                  label: Text(
                    'Speak reply',
                    style: GoogleFonts.roboto(
                      color: _activePeach,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => unawaited(_promptTextReply()),
                  icon: const Icon(
                    Icons.keyboard_alt_outlined,
                    size: 16,
                    color: _textSecondary,
                  ),
                  label: Text(
                    'Type reply',
                    style: GoogleFonts.roboto(
                      color: _textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildIncomingControls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: 'Message',
          child: Material(
            color: _callSurface,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _showQuickDeclineMessages,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 11,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 16,
                      color: _activePeach,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Message',
                      style: GoogleFonts.roboto(
                        color: _textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        LayoutBuilder(
          builder: (context, constraints) {
            final trackWidth = constraints.maxWidth;
            const pillHeight = 86.0;
            const handleSize = 68.0;
            final maxSlide = math.max(0.0, (trackWidth - handleSize) / 2 - 12);
            final clampedOffset = _swipeDragOffset.clamp(-maxSlide, maxSlide);
            final progress = maxSlide > 0
                ? (clampedOffset / maxSlide).clamp(-1.0, 1.0)
                : 0.0;

            return Container(
              width: double.infinity,
              height: pillHeight,
              decoration: BoxDecoration(
                color: _callSurface,
                borderRadius: BorderRadius.circular(44),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => unawaited(_dismissCall()),
                          child: Center(
                            child: Opacity(
                              opacity: progress > 0.15
                                  ? (1 - progress * 0.7).clamp(0.2, 1.0)
                                  : 1.0,
                              child: Text(
                                'Decline',
                                style: GoogleFonts.roboto(
                                  color: progress < -0.35
                                      ? _endCallCoral
                                      : _textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: handleSize),
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => unawaited(_acceptCall()),
                          child: Center(
                            child: Opacity(
                              opacity: progress < -0.15
                                  ? (1 + progress * 0.7).clamp(0.2, 1.0)
                                  : 1.0,
                              child: Text(
                                'Answer',
                                style: GoogleFonts.roboto(
                                  color: progress > 0.35
                                      ? const Color(0xFF6FE3A1)
                                      : _textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Transform.translate(
                    offset: Offset(clampedOffset, 0),
                    child: GestureDetector(
                      onTap: () => unawaited(_acceptCall()),
                      onHorizontalDragUpdate: (details) {
                        setState(() {
                          _swipeDragOffset =
                              (_swipeDragOffset + details.delta.dx).clamp(
                                -maxSlide,
                                maxSlide,
                              );
                        });
                      },
                      onHorizontalDragEnd: (_) {
                        final threshold = maxSlide * 0.45;
                        if (_swipeDragOffset >= threshold) {
                          unawaited(_acceptCall());
                        } else if (_swipeDragOffset <= -threshold) {
                          unawaited(_dismissCall());
                        } else {
                          setState(() => _swipeDragOffset = 0.0);
                        }
                      },
                      onHorizontalDragCancel: () {
                        setState(() => _swipeDragOffset = 0.0);
                      },
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.98, end: 1.04).animate(
                          CurvedAnimation(
                            parent: _pulseController,
                            curve: Curves.easeInOut,
                          ),
                        ),
                        child: Semantics(
                          button: true,
                          label: 'Answer or swipe to answer or decline',
                          child: Container(
                            width: handleSize,
                            height: handleSize,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Icon(
                              clampedOffset < -18
                                  ? Icons.call_end_rounded
                                  : Icons.call_rounded,
                              color: clampedOffset < -18
                                  ? _endCallCoral
                                  : _answerGreen,
                              size: 30,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildInCallControls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InCallControlButton(
              icon: Icons.dialpad_rounded,
              label: 'Keypad',
              active: _showKeypad,
              onTap: () => setState(() {
                _showKeypad = !_showKeypad;
                if (_showKeypad) _showMoreSheet = false;
              }),
            ),
            _InCallControlButton(
              icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
              label: 'Mute',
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
            _InCallControlButton(
              icon: Icons.more_vert_rounded,
              label: 'More',
              active: _showMoreSheet,
              onTap: () => setState(() => _showMoreSheet = !_showMoreSheet),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Semantics(
          button: true,
          label: 'End call',
          child: Material(
            color: _endCallCoral,
            borderRadius: BorderRadius.circular(36),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => unawaited(_dismissCall()),
              child: const SizedBox(
                width: 172,
                height: 64,
                child: Center(
                  child: Icon(
                    Icons.call_end_rounded,
                    color: Color(0xFF1C1917),
                    size: 30,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInCallKeypadPanel() {
    const keys = [
      ('1', ''),
      ('2', 'ABC'),
      ('3', 'DEF'),
      ('4', 'GHI'),
      ('5', 'JKL'),
      ('6', 'MNO'),
      ('7', 'PQRS'),
      ('8', 'TUV'),
      ('9', 'WXYZ'),
      ('*', ''),
      ('0', '+'),
      ('#', ''),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: _callSurfaceSubtle,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_dtmfDigits.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _dtmfDigits,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.roboto(
                  color: _textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 2,
                ),
              ),
            ),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: keys.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.1,
            ),
            itemBuilder: (_, index) {
              final (digit, sub) = keys[index];
              return Material(
                color: _callSurface,
                borderRadius: BorderRadius.circular(24),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    unawaited(HapticFeedback.selectionClick());
                    setState(() => _dtmfDigits = '$_dtmfDigits$digit');
                  },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        digit,
                        style: GoogleFonts.roboto(
                          color: _textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      if (sub.isNotEmpty)
                        Text(
                          sub,
                          style: GoogleFonts.roboto(
                            color: _textSecondary,
                            fontSize: 9,
                            letterSpacing: 0.8,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMoreOverlayPanel() {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(
          color: const Color(0xFF282320),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  'More',
                  style: GoogleFonts.roboto(
                    color: _textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => setState(() => _showMoreSheet = false),
                  icon: const Icon(Icons.close, color: _textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: _callBackground,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                children: [
                  _moreRow(
                    icon: Icons.add_call,
                    label: 'Add call',
                    enabled: true,
                    onTap: () {
                      setState(() => _showMoreSheet = false);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Demo call is already active on SIM 1.',
                          ),
                        ),
                      );
                    },
                  ),
                  Divider(
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  _moreRow(
                    icon: Icons.sim_card_outlined,
                    label: 'Change SIM',
                    enabled: false,
                    onTap: () {},
                  ),
                  Divider(
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  _moreRow(
                    icon: Icons.fiber_manual_record,
                    label: 'Record',
                    enabled: false,
                    onTap: () {},
                  ),
                  Divider(
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  _moreRow(
                    icon: Icons.subtitles_outlined,
                    label: 'Caller script',
                    enabled: true,
                    onTap: () {
                      setState(() => _showMoreSheet = false);
                      _showScriptSheet();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _moreRow({
    required IconData icon,
    required String label,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    final color = enabled
        ? _textPrimary
        : _textSecondary.withValues(alpha: 0.42);
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 16),
            Text(
              label,
              style: GoogleFonts.roboto(
                color: color,
                fontSize: 15,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showQuickDeclineMessages() {
    const replies = [
      "Can't talk now. What's up?",
      "I'll call you right back.",
      "I'm in a meeting, text me.",
      'On my way now.',
    ];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _callSurface,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Send quick message & decline',
                  style: GoogleFonts.roboto(
                    color: _textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 10),
                ...replies.map(
                  (msg) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.chat_bubble_outline_rounded,
                      color: _activePeach,
                      size: 19,
                    ),
                    title: Text(
                      msg,
                      style: GoogleFonts.roboto(
                        color: _textPrimary,
                        fontSize: 14,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(_dismissCall());
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showScriptSheet() {
    final response = _response;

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
                  style: GoogleFonts.roboto(
                    color: _textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${response.callerOrSender} • ${response.language.label}',
                  style: GoogleFonts.roboto(
                    color: _textSecondary,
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
                                ? _activePeach.withValues(alpha: 0.14)
                                : _callBackground,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isActive
                                  ? _activePeach.withValues(alpha: 0.45)
                                  : Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Text(
                            entry.value,
                            style: GoogleFonts.roboto(
                              color: _textPrimary.withValues(
                                alpha: isActive ? 0.98 : 0.74,
                              ),
                              fontSize: 13.5,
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
                  style: GoogleFonts.roboto(
                    color: _textSecondary.withValues(alpha: 0.7),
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
    final r = _response;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161616),
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: const Color(0xFF2A2A2A),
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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.callerOrSender,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.montserrat(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    r.phoneOrSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.montserrat(
                      fontSize: 11,
                      color: Colors.white60,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _endOrDismiss,
            child: Text(
              'Done',
              style: GoogleFonts.montserrat(
                color: const Color(0xFFFF1E00),
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          SafeArea(
            top: false,
            child: Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    controller: _smsScrollController,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    itemCount: 1 + _smsMessages.length + (_smsTyping ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Center(
                            child: Text(
                              'TODAY • NOW',
                              style: GoogleFonts.montserrat(
                                color: Colors.white38,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        );
                      }

                      final messageIndex = index - 1;
                      if (messageIndex < _smsMessages.length) {
                        return _buildSmsBubble(_smsMessages[messageIndex]);
                      }
                      return _buildTypingBubble();
                    },
                  ),
                ),
                _buildSmsComposer(),
              ],
            ),
          ),
          if (_showTopBanner)
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              left: 12,
              right: 12,
              child: _buildMessageBanner(),
            ),
        ],
      ),
    );
  }

  Widget _buildMessageBanner() {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: -1, end: 0),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) =>
          Transform.translate(offset: Offset(0, value * 90), child: child),
      child: Material(
        color: const Color(0xFF2A2A2A),
        elevation: 12,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => _showTopBanner = false),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E88E5),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(
                    Icons.chat_bubble,
                    color: Colors.white,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _response.callerOrSender,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.montserrat(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            'Messages • now',
                            style: GoogleFonts.montserrat(
                              color: Colors.white54,
                              fontSize: 10.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _bannerText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.montserrat(
                          color: Colors.white70,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSmsBubble(_SmsEntry entry) {
    final outgoing = entry.outgoing;
    return Align(
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(
          bottom: 10,
          left: outgoing ? 52 : 0,
          right: outgoing ? 0 : 52,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: outgoing ? const Color(0xFFFF1E00) : const Color(0xFF262626),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(outgoing ? 18 : 4),
            bottomRight: Radius.circular(outgoing ? 4 : 18),
          ),
        ),
        child: Text(
          entry.text,
          style: GoogleFonts.montserrat(
            color: Colors.white,
            fontSize: 14.5,
            height: 1.4,
          ),
        ),
      ),
    );
  }

  Widget _buildTypingBubble() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10, right: 52),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: const BoxDecoration(
          color: Color(0xFF262626),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(4),
            bottomRight: Radius.circular(18),
          ),
        ),
        child: Text(
          'Typing…',
          style: GoogleFonts.montserrat(
            color: Colors.white54,
            fontSize: 14,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }

  Widget _buildSmsComposer() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: const BoxDecoration(
        color: Color(0xFF161616),
        border: Border(top: BorderSide(color: Colors.white10)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_smsListening)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFF1E00),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Listening… speak now',
                      style: GoogleFonts.montserrat(
                        color: const Color(0xFFFF5940),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => unawaited(_stopSmsListening()),
                    child: Text(
                      'STOP',
                      style: GoogleFonts.montserrat(
                        color: Colors.white60,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _smsController,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => unawaited(_sendSmsMessage()),
                  minLines: 1,
                  maxLines: 4,
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 14,
                  ),
                  cursorColor: const Color(0xFFFF1E00),
                  decoration: InputDecoration(
                    hintText: _smsListening ? 'Listening…' : 'Text message',
                    hintStyle: GoogleFonts.montserrat(color: Colors.white38),
                    filled: true,
                    fillColor: const Color(0xFF222222),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: _smsTyping ? null : () => unawaited(_toggleSmsMic()),
                tooltip: _smsListening ? 'Stop listening' : 'Speak message',
                style: IconButton.styleFrom(
                  backgroundColor: _smsListening
                      ? const Color(0xFFFF1E00)
                      : const Color(0xFF222222),
                  disabledBackgroundColor: const Color(0xFF3A3A3A),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
                icon: Icon(
                  _smsListening ? Icons.mic : Icons.mic_none,
                  size: 20,
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                onPressed: _smsTyping
                    ? null
                    : () => unawaited(_sendSmsMessage()),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xFFFF1E00),
                  disabledBackgroundColor: const Color(0xFF3A3A3A),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(48, 48),
                ),
                icon: const Icon(Icons.send_rounded, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String get _smsSpeechLocale =>
      _response.language == CallScriptLanguage.urdu ? 'ur-PK' : 'en-US';

  /// Requests microphone access and initializes the recognizer for the SMS
  /// composer. Returns whether speech recognition can be used.
  Future<bool> _ensureSmsSpeech() async {
    try {
      var status = await Permission.microphone.status;
      if (!status.isGranted) {
        status = await Permission.microphone.request();
      }
      if (!status.isGranted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Microphone permission is required to dictate a message.',
              ),
            ),
          );
        }
        return false;
      }
    } catch (e) {
      debugPrint('SMS microphone permission unavailable: $e');
    }

    if (_smsSpeechInitialized) return _smsSpeechAvailable;

    try {
      _smsSpeechAvailable = await _speech.initialize(
        onStatus: _handleSmsSpeechStatus,
        onError: (error) {
          debugPrint('SMS speech error: ${error.errorMsg}');
          unawaited(_stopSmsListening());
        },
      );
    } catch (e) {
      debugPrint('SMS speech unavailable: $e');
      _smsSpeechAvailable = false;
    }
    _smsSpeechInitialized = true;

    if (!mounted) return _smsSpeechAvailable;
    setState(() {});
    if (!_smsSpeechAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Speech recognition is unavailable here. Type your message instead.',
          ),
        ),
      );
    }
    return _smsSpeechAvailable;
  }

  Future<void> _toggleSmsMic() async {
    if (_smsListening) {
      await _stopSmsListening();
      return;
    }
    if (_smsTyping) return;

    final available = await _ensureSmsSpeech();
    if (!available || !mounted) return;

    setState(() => _smsListening = true);

    try {
      await _speech.listen(
        onResult: _handleSmsSpeechResult,
        listenOptions: SpeechListenOptions(
          localeId: _smsSpeechLocale,
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(seconds: 3),
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
        ),
      );
    } catch (e) {
      debugPrint('SMS speech listen failed: $e');
      await _stopSmsListening();
      return;
    }

    _smsListenTimeout?.cancel();
    _smsListenTimeout = Timer(const Duration(seconds: 25), () {
      if (mounted && _smsListening) unawaited(_stopSmsListening());
    });
  }

  void _handleSmsSpeechStatus(String status) {
    if (!mounted) return;
    if (status == 'done' || status == 'notListening') {
      if (_smsListening) setState(() => _smsListening = false);
    }
  }

  void _handleSmsSpeechResult(SpeechRecognitionResult result) {
    if (!mounted) return;
    final text = result.recognizedWords.trim();
    if (text.isEmpty) return;

    // Live-populate the composer so partial recognition is visible as the
    // user speaks; the final result stays editable before sending.
    _smsController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );

    if (result.finalResult) {
      unawaited(_stopSmsListening().then((_) => _sendSmsMessage()));
    }
  }

  Future<void> _stopSmsListening() async {
    _smsListenTimeout?.cancel();
    try {
      await _speech.stop();
    } catch (_) {
      // Ignore recognizer shutdown races.
    }
    if (!mounted) return;
    if (_smsListening) setState(() => _smsListening = false);
  }

  Future<void> _sendSmsMessage() async {
    final text = _smsController.text.trim();
    if (text.isEmpty || _smsTyping) return;

    if (_smsListening) {
      await _stopSmsListening();
    }

    _smsController.clear();
    setState(() {
      _smsMessages.add(_SmsEntry(text: text, outgoing: true));
      _smsTyping = true;
    });
    _scrollSmsToEnd();

    final history = _smsMessages
        .map(
          (entry) => {
            'role': entry.outgoing ? 'user' : 'caller',
            'text': entry.text,
          },
        )
        .toList();

    final reply = await _responseService.generateSmsReply(
      scenario: _response,
      userMessage: text,
      history: history,
      contactName: _response.activePersona,
    );

    if (!mounted) return;
    var safeReply = (reply ?? '').trim();
    if (safeReply.isEmpty) {
      // Never strand the 1-on-1 chat on a connectivity error: answer with a
      // context-aware local fallback that reads the user's latest message.
      safeReply = _responseService.localFallbackReply(
        scenario: _response,
        history: history,
      );
    }

    final segments = safeReply
        .split(RegExp(r'\n+'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    setState(() {
      for (final segment in segments) {
        _smsMessages.add(_SmsEntry(text: segment, outgoing: false));
      }
      _smsTyping = false;
    });
    _scrollSmsToEnd();
    if (segments.isNotEmpty) {
      _announceIncomingSms(segments.last);
    }
  }

  void _scrollSmsToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_smsScrollController.hasClients) return;
      unawaited(
        _smsScrollController.animateTo(
          _smsScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  Widget _buildReminderUI(BuildContext context) {
    final r = _response;
    final clock = _formatClock(_reminderTime);

    if (_reminderSnoozed) {
      return Scaffold(
        backgroundColor: const Color(0xFF101010),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.snooze, color: Color(0xFFFF1E00), size: 54),
                const SizedBox(height: 16),
                Text(
                  'Reminder snoozed',
                  style: GoogleFonts.montserrat(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${r.headline} • rings again in 5 minutes',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.montserrat(
                    color: Colors.white60,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: OutlinedButton(
                    onPressed: _dismissReminder,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      'Dismiss',
                      style: GoogleFonts.montserrat(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF101010),
      body: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 24),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: _dismissReminder,
                        icon: const Icon(Icons.close, color: Colors.white70),
                        tooltip: 'Dismiss',
                      ),
                      Expanded(
                        child: Text(
                          'Calendar',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _dismissReminder,
                        icon: const Icon(
                          Icons.more_vert,
                          color: Colors.white70,
                        ),
                        tooltip: 'More',
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    clock,
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontSize: 58,
                      fontWeight: FontWeight.w300,
                      letterSpacing: -1.5,
                    ),
                  ),
                  Text(
                    'Today',
                    style: GoogleFonts.montserrat(
                      color: Colors.white54,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 26),
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C1C1E),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            width: 5,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFF3B30),
                              borderRadius: BorderRadius.only(
                                topLeft: Radius.circular(20),
                                bottomLeft: Radius.circular(20),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                18,
                                16,
                                18,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.event_available,
                                        color: Color(0xFFFF6B5E),
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Calendar Reminder',
                                        style: GoogleFonts.montserrat(
                                          color: const Color(0xFFFF6B5E),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.4,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    r.headline,
                                    style: GoogleFonts.montserrat(
                                      color: Colors.white,
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700,
                                      height: 1.25,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '$clock • ${r.phoneOrSubtitle}',
                                    style: GoogleFonts.montserrat(
                                      color: Colors.white60,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  ...r.scriptLines.map(
                                    (line) => Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 10,
                                      ),
                                      child: Text(
                                        line,
                                        style: GoogleFonts.montserrat(
                                          color: Colors.white70,
                                          fontSize: 14,
                                          height: 1.45,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: OutlinedButton.icon(
                            onPressed: _snoozeReminder,
                            icon: const Icon(Icons.snooze, size: 19),
                            label: Text(
                              'SNOOZE',
                              style: GoogleFonts.montserrat(
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white24),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: ElevatedButton.icon(
                            onPressed: _dismissReminder,
                            icon: const Icon(Icons.alarm_off, size: 19),
                            label: Text(
                              'DISMISS',
                              style: GoogleFonts.montserrat(
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFFF3B30),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 6,
            left: 10,
            right: 10,
            child: _buildReminderBanner(),
          ),
        ],
      ),
    );
  }

  Widget _buildReminderBanner() {
    final r = _response;
    return Material(
      color: const Color(0xFF26262A),
      elevation: 14,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: const Color(0xFFFF3B30),
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(
                Icons.calendar_month,
                color: Colors.white,
                size: 19,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Calendar • now',
                    style: GoogleFonts.montserrat(
                      color: Colors.white54,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    r.headline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.montserrat(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _snoozeReminder,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFFF6B5E),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 36),
              ),
              child: Text(
                'Snooze',
                style: GoogleFonts.montserrat(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(
              onPressed: _dismissReminder,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 36),
              ),
              child: Text(
                'Dismiss',
                style: GoogleFonts.montserrat(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatClock(DateTime time) {
    final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
    final minute = time.minute.toString().padLeft(2, '0');
    final period = time.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }
}

class _SmsEntry {
  const _SmsEntry({required this.text, required this.outgoing});

  final String text;
  final bool outgoing;
}

class _DialerBackground extends StatelessWidget {
  const _DialerBackground();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _FakeResponseScreenState._callBackgroundTop,
            _FakeResponseScreenState._callBackground,
          ],
        ),
      ),
    );
  }
}

class _CallerAvatar extends StatelessWidget {
  const _CallerAvatar({required this.name, required this.size});

  final String name;
  final double size;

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
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: const _ScallopedBadgePainter(
          fillColor: Color(0xFF3E332E),
          strokeColor: Color(0xFF564740),
        ),
        child: Center(
          child: Text(
            _initials,
            style: GoogleFonts.roboto(
              color: _FakeResponseScreenState._activePeach,
              fontSize: size * 0.34,
              fontWeight: FontWeight.w500,
              letterSpacing: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _ScallopedBadgePainter extends CustomPainter {
  const _ScallopedBadgePainter({
    required this.fillColor,
    required this.strokeColor,
  });

  final Color fillColor;
  final Color strokeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = size.width * 0.44;
    const lobes = 10;
    const wave = 0.065;
    const steps = 160;

    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final t = (i / steps) * 2 * math.pi;
      final r = baseRadius * (1 + wave * math.cos(lobes * t));
      final x = center.dx + r * math.cos(t);
      final y = center.dy + r * math.sin(t);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _ScallopedBadgePainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.strokeColor != strokeColor;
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
            color: active
                ? _FakeResponseScreenState._activePeach
                : _FakeResponseScreenState._callSurface,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                width: 66,
                height: 62,
                child: Icon(
                  icon,
                  color: active
                      ? _FakeResponseScreenState._callBackground
                      : _FakeResponseScreenState._textPrimary,
                  size: 26,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: GoogleFonts.roboto(
            color: active
                ? _FakeResponseScreenState._activePeach
                : _FakeResponseScreenState._textSecondary,
            fontSize: 12.5,
            fontWeight: active ? FontWeight.w500 : FontWeight.w400,
          ),
        ),
      ],
    );
  }
}
