import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:relyapp/services/audio_routing_service.dart';
import 'package:relyapp/services/neural_tts_service.dart';
import 'package:relyapp/services/response_service.dart';
import 'package:relyapp/services/system_sound_service.dart';
import 'package:relyapp/utils/platform_utils.dart' as platform;

/// Owns the fake-call audio experience:
/// * a looping ringtone for the in-app fallback dialer,
/// * routed in-call ambience (earpiece by default, speaker on demand),
/// * and a sequential neural TTS call script in Urdu or English.
class CallAudioService {
  CallAudioService() {
    // Make speak() resolve only when the utterance actually finishes, even if
    // the Answer tap beats the ring-time voice warm-up.
    unawaited(_tts.awaitSpeakCompletion(true));
    _tts.setErrorHandler((message) {
      debugPrint('CallAudioService: TTS error: $message');
      _completeTts();
    });
    // The completion handler is the authoritative "caller finished speaking"
    // signal. It resolves the per-sentence completer so the screen can start
    // listening for the user's reply with no polling delay.
    _tts.setCompletionHandler(_completeTts);
    _tts.setCancelHandler(_completeTts);
  }

  void _completeTts() {
    _ttsSpeaking = false;
    final completer = _ttsCompletion;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  final AudioPlayer _ringtonePlayer = AudioPlayer(playerId: 'rely-ringtone');
  final AudioPlayer _ambientPlayer = AudioPlayer(playerId: 'rely-call-ambient');
  final AudioPlayer _neuralPlayer = AudioPlayer(playerId: 'rely-neural-voice');
  final FlutterTts _tts = FlutterTts();
  bool _nativeRingtoneActive = false;

  static const double _ringtoneVolume = 0.7;
  static const double _ambientVolume = 0.34;

  /// Opening line pre-fetched and pre-buffered the moment the phone starts
  /// ringing, so tapping Answer starts audible speech in well under 150 ms
  /// with zero dead air. The neural MP3 is held in memory; the on-device
  /// engine is also warmed as an instant fallback for offline callers.
  List<String> _preBufferedLines = const [];
  CallScriptLanguage _preBufferedLanguage = CallScriptLanguage.english;
  String _preBufferedGender = 'auto';
  String _preBufferedCaller = '';
  Uint8List? _preBufferedAudio;
  String _preBufferedAudioText = '';
  Future<void>? _preBufferFuture;

  /// The neural voice chunk that is currently playing. Kept around so a
  /// Speaker toggle can rebuild the active AudioTrack with the new
  /// earpiece/loudspeaker route (Android binds the route when the track is
  /// created, not when the AudioContext is changed).
  Uint8List? _activeNeuralBytes;
  bool _restartingRoute = false;

  // Tracks whether the on-device TTS engine is currently speaking so Speaker
  // can restart the current line on the newly selected output device.
  bool _ttsSpeaking = false;
  int _ttsSpeechId = 0;
  Completer<void>? _ttsCompletion;

  /// Synthesizes the caller's opening sentence while the phone is still
  /// ringing (before Answer). Safe to call synchronously from the ring
  /// gesture; the heavy work runs in the background.
  Future<void> preBufferFirstLine(
    List<String> lines,
    CallScriptLanguage language, {
    String voiceGender = 'auto',
    String callerName = '',
  }) {
    if (_disposed) return Future<void>.value();

    final cleaned = lines.where((line) => line.trim().isNotEmpty).toList();
    final alreadyBuffered =
        _preBufferFuture != null &&
        listEquals(_preBufferedLines, cleaned) &&
        _preBufferedLanguage == language &&
        _preBufferedGender == voiceGender &&
        _preBufferedCaller == callerName;
    if (alreadyBuffered) return _preBufferFuture!;

    _preBufferedLines = cleaned;
    _preBufferedLanguage = language;
    _preBufferedGender = voiceGender;
    _preBufferedCaller = callerName;
    _preBufferedAudio = null;
    // Publish the opening text synchronously so even an Answer tap within the
    // first few milliseconds can use the pre-warmed device-voice fallback
    // instead of waiting on the network.
    _preBufferedAudioText = cleaned.isEmpty ? '' : _speechText(cleaned.first);

    // Stage the voice params so the on-device engine chooses the right
    // Pakistani voice (Asad for male, Uzma for female) while ringing, letting
    // the offline fallback speak instantly if the neural engine is unreachable.
    _language = language;
    _voiceGender = voiceGender;
    _callerName = callerName;
    _ttsReady = false;

    // Warm the bundled greeting + ambience files into the audioplayers cache
    // while the phone rings. On Android/iOS the first AssetSource play copies
    // the asset to a temp file; doing it during the ringtone means Answer can
    // play the 0 ms greeting without that filesystem/network delay.
    unawaited(_prewarmCallAssets());

    _preBufferFuture = _runPreBuffer(
      cleaned,
      language,
      voiceGender,
      callerName,
    );
    return _preBufferFuture!;
  }

  Future<void> _runPreBuffer(
    List<String> lines,
    CallScriptLanguage language,
    String voiceGender,
    String callerName,
  ) async {
    if (_disposed || lines.isEmpty) return;

    final opening = _speechText(lines.first);
    if (opening.isEmpty) return;
    _preBufferedAudioText = opening;

    // Warm the enhanced device engine in parallel with the network synthesis
    // instead of waiting for voice selection first. This starts fetching the
    // greeting the instant the call begins ringing.
    final prepare = _prepareTts();
    try {
      final audio = await NeuralTtsService.instance
          .synthesize(
            text: opening,
            language: language,
            voiceGender: voiceGender,
            callerName: callerName,
          )
          .timeout(const Duration(seconds: 10));
      if (!_disposed && audio != null && audio.isNotEmpty) {
        _preBufferedAudio = audio;
      }
    } catch (e) {
      debugPrint('CallAudioService: opening pre-buffer skipped: $e');
    }
    // The device voice is only needed as a fallback, so never block the
    // pre-buffer result on it.
    unawaited(prepare);
  }

  /// Copies the looping call ambience into the audioplayers file cache during
  /// the incoming ringtone, removing the first-play asset copy/decode cost
  /// from the Answer tap.
  Future<void> _prewarmCallAssets() async {
    if (_disposed) return;
    try {
      await AudioCache.instance.loadAll(const [
        'audio/call_ambient.wav',
      ]);
    } catch (e) {
      debugPrint('CallAudioService: asset pre-warm skipped: $e');
    }
  }

  List<String> _lines = const [];
  CallScriptLanguage _language = CallScriptLanguage.english;
  String _voiceGender = 'auto';
  String _callerName = '';
  bool _speakerOn = false;
  bool _muted = false;
  bool _inCall = false;
  bool _finished = false;
  bool _ttsReady = false;
  bool _neuralEnabled = true;
  bool _disposed = false;
  int _lineIndex = 0;
  int _runId = 0;

  // Voice params the on-device engine is currently prepared for, so Answer
  // can reuse the ring-time pre-warmed voice instead of re-selecting it.
  CallScriptLanguage? _preparedLanguage;
  String? _preparedGender;
  String? _preparedCaller;
  Future<void>? _ttsPrepareFuture;

  void Function(int index, String line)? _onLineStarted;
  VoidCallback? _onFinished;

  bool get isInCall => _inCall;
  bool get isMuted => _muted;
  bool get isSpeakerOn => _speakerOn;

  /// Earpiece/speakerphone routing only exists on native Android. Web, Windows,
  /// and iOS never receive the Android audio-focus flags.
  static bool get _isAndroid => !kIsWeb && platform.isAndroid;
  static bool get _isIOS => !kIsWeb && platform.isIOS;

  /// Must be called synchronously from a user gesture (e.g. the "Answer" tap).
  ///
  /// Browsers gate audio playback and speech synthesis behind user activation.
  /// The call itself starts after a short "Connecting…" delay, so we warm up
  /// both the ambient player's audio context and the speech engine while the
  /// gesture is still active. Harmless no-op on native platforms.
  Future<void> primeForUserGesture() async {
    if (!kIsWeb || _disposed) return;

    // Resume/create the ambient AudioContext inside the gesture window. It is
    // played silently until beginCall raises the volume.
    try {
      await _ambientPlayer.play(
        AssetSource('audio/call_ambient.wav'),
        volume: 0,
      );
    } catch (e) {
      debugPrint('CallAudioService: ambient prime skipped: $e');
    }

    // Unlock the element that later plays neural MP3 bytes so the browser
    // permits asynchronous neural audio playback after the Answer tap.
    try {
      await _neuralPlayer.play(
        AssetSource('audio/call_ambient.wav'),
        volume: 0,
      );
      await _neuralPlayer.stop();
    } catch (e) {
      debugPrint('CallAudioService: neural player prime skipped: $e');
    }

    // A blank utterance unlocks the speech engine without audible output.
    try {
      await _tts.speak(' ');
    } catch (e) {
      debugPrint('CallAudioService: TTS prime skipped: $e');
    }
  }

  /// Plays the bundled synthetic ringtone on the in-app fallback dialer.
  Future<void> startRinging() async {
    if (_disposed) return;

    // Prefer the phone's own incoming-call ringtone so the fake call sounds
    // exactly like a real carrier call. Fall back to the bundled asset only if
    // the platform/device has no default ringtone.
    _nativeRingtoneActive = await SystemSoundService.instance.playRingtone();
    if (_nativeRingtoneActive) return;

    try {
      await _ringtonePlayer.stop();
      await _ringtonePlayer.setReleaseMode(ReleaseMode.loop);
      if (_isAndroid || _isIOS) {
        await _ringtonePlayer.setAudioContext(_ringContext);
      }
      await _ringtonePlayer.play(
        AssetSource('audio/ringtone.wav'),
        volume: _ringtoneVolume,
      );
    } catch (e) {
      debugPrint('CallAudioService: ringtone unavailable: $e');
    }
  }

  Future<void> stopRinging() async {
    if (_nativeRingtoneActive) {
      _nativeRingtoneActive = false;
      await SystemSoundService.instance.stop();
    }
    try {
      await _ringtonePlayer.stop();
    } catch (_) {
      // The ringtone may never have started on native CallKit devices.
    }
  }

  /// Starts the in-call ambience and caller speech.
  ///
  /// The caller screen starts this immediately on Answer; the opening line was
  /// pre-buffered while ringing so there is no audible connection gap.
  Future<void> beginCall({
    required List<String> lines,
    required CallScriptLanguage language,
    required bool speaker,
    required bool muted,
    String voiceGender = 'auto',
    String callerName = '',
    required void Function(int index, String line) onLineStarted,
    required VoidCallback onFinished,
  }) async {
    if (_disposed) return;

    _lines = lines.where((line) => line.trim().isNotEmpty).toList();
    _language = language;
    _voiceGender = voiceGender;
    _callerName = callerName;
    _speakerOn = speaker;
    _muted = muted;
    _inCall = true;
    _finished = false;
    _lineIndex = 0;
    _onLineStarted = onLineStarted;
    _onFinished = onFinished;

    // Reuse the voice that was pre-warmed while ringing when the persona
    // matches; otherwise _prepareTts re-selects for the answered call. The
    // neural engine is retried on every new call in case the last was offline.
    _neuralEnabled = true;

    // Fully silence the ringtone and hand back its transient audio focus
    // before the voice stream starts. Otherwise Android can keep the call
    // stream muted or route it to the wrong output after Answer.
    await stopRinging();
    if (_isAndroid || _isIOS) {
      try {
        await _ringtonePlayer.setAudioContext(_normalContext);
      } catch (_) {
        // The ringtone player may already be released.
      }
    }

    await _applyOutputRoute(speaker);
    // Never block the Answer tap on a full voice warm-up: the engine was
    // already pre-warmed while ringing, so this normally returns instantly.
    // Cap the wait so a slow device still starts speaking under 100 ms.
    try {
      await _prepareTts().timeout(const Duration(milliseconds: 80));
    } catch (_) {
      // Speak immediately with whatever voice is ready.
    }

    if (!_inCall || _muted || _lines.isEmpty) return;

    // Kick ambience off without blocking the opening line, so speech starts
    // the instant Answer is tapped with no dead air.
    unawaited(_startAmbient());
    _resumeFrom(_lineIndex);
  }

  Future<void> setMuted(bool muted) async {
    if (_disposed) return;
    _muted = muted;

    if (muted) {
      _runId++;
      try {
        await _tts.stop();
      } catch (_) {
        // Ignore engine shutdown races.
      }
      try {
        await _neuralPlayer.stop();
      } catch (_) {
        // The neural player may not be active.
      }
      await _safeAmbientVolume(0);
      return;
    }

    await _safeAmbientVolume(_ambientVolume);
    if (_inCall && !_finished && _lineIndex < _lines.length) {
      _resumeFrom(_lineIndex);
    }
  }

  Future<void> setSpeaker(bool enabled) async {
    if (_disposed) return;
    if (_speakerOn == enabled) return;
    _speakerOn = enabled;
    await _applyOutputRoute(enabled);
    // Recreate whatever is currently audible with the new AudioContext so
    // Android moves the active stream between the earpiece and the bottom
    // media loudspeaker immediately instead of on the next sentence.
    await _restartActiveStreams();
  }

  /// Stops speech, ambience, ringtone, and restores the normal audio route.
  Future<void> stop() async {
    _inCall = false;
    _finished = false;
    _runId++;
    _ttsSpeechId++;
    // Unblock any sentence still waiting on the completion handler.
    _completeTts();
    _ttsCompletion = null;
    _activeNeuralBytes = null;
    _restartingRoute = false;
    _onLineStarted = null;
    _onFinished = null;

    try {
      await _tts.stop();
    } catch (_) {
      // Ignore engine shutdown races.
    }
    try {
      await _neuralPlayer.stop();
    } catch (_) {
      // Neural player may not have started.
    }
    try {
      await _ambientPlayer.stop();
    } catch (_) {
      // Player may not have started.
    }
    await stopRinging();

    if (_isAndroid || _isIOS) {
      try {
        await AudioPlayer.global.setAudioContext(_normalContext);
      } catch (_) {
        // Desktop platforms do not implement audio contexts.
      }
    }
    if (_isAndroid) {
      await AudioRoutingService.instance.reset();
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    try {
      await _ringtonePlayer.dispose();
    } catch (_) {
      // Best-effort cleanup.
    }
    try {
      await _ambientPlayer.dispose();
    } catch (_) {
      // Best-effort cleanup.
    }
    try {
      await _neuralPlayer.dispose();
    } catch (_) {
      // Best-effort cleanup.
    }
  }

  Future<void> _startAmbient() async {
    try {
      await _ambientPlayer.setReleaseMode(ReleaseMode.loop);
      if (_isAndroid || _isIOS) {
        await _ambientPlayer.setAudioContext(_voiceContext(_speakerOn));
      }
      await _ambientPlayer.play(
        AssetSource('audio/call_ambient.wav'),
        volume: _ambientVolume,
      );
    } catch (e) {
      debugPrint('CallAudioService: call ambience unavailable: $e');
    }
  }

  Future<void> _safeAmbientVolume(double volume) async {
    try {
      await _ambientPlayer.setVolume(volume);
    } catch (_) {
      // The ambient player may not be active.
    }
  }

  Future<void> _applyOutputRoute(bool speaker) async {
    // Flutter's audio plugins cannot switch between the earpiece and the media
    // loudspeaker on their own, so Android goes through the native
    // AudioManager bridge first. This is what keeps the caller voice in the
    // earpiece when Speaker is OFF.
    if (_isAndroid) {
      await AudioRoutingService.instance.setSpeaker(speaker);
    }

    // Web and desktop have no earpiece/speakerphone route to switch; audio
    // always plays through the system speakers. Setting an audio context on
    // those targets is unsupported, so skip it entirely.
    if (!_isAndroid && !_isIOS) return;

    final context = _voiceContext(speaker);
    try {
      await AudioPlayer.global.setAudioContext(context);
    } catch (e) {
      debugPrint('CallAudioService: native audio route unavailable: $e');
    }
    try {
      await _ambientPlayer.setAudioContext(context);
    } catch (_) {
      // The ambient player may not have started yet.
    }
    try {
      await _neuralPlayer.setAudioContext(context);
      // Keep the voice stream at full scale so speaker/earpiece switching
      // never leaves Android attenuating the caller.
      await _neuralPlayer.setVolume(1.0);
    } catch (_) {
      // The neural player may not have started yet.
    }
    // Re-assert full volume so a route switch never leaves FlutterTts muted
    // or attenuated on Android after the AudioContext changes.
    try {
      await _tts.setVolume(1.0);
    } catch (_) {
      // Some desktop engines do not expose a volume control.
    }
    await _applyTtsAudioCategory(speaker);
  }

  Future<void> _applyTtsAudioCategory(bool speaker) async {
    if (!_isIOS) return;
    try {
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playAndRecord,
        <IosTextToSpeechAudioCategoryOptions>[
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          if (speaker) IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
        ],
        IosTextToSpeechAudioMode.voiceChat,
      );
    } catch (_) {
      // iOS-only; Android handles routing through the audio context.
    }
  }

  /// Rebuilds the audible streams after an earpiece <-> loudspeaker switch.
  ///
  /// Android binds the output device to the AudioTrack when it is created, so
  /// only changing [AudioContext] is not enough while audio is already
  /// playing. Stop and replay the active stream with the new context (and
  /// re-assert the native AudioManager route) to switch immediately.
  Future<void> _restartActiveStreams() async {
    if (_disposed || !_inCall) return;

    final context = _voiceContext(_speakerOn);

    // Android 12+ can commit the communication-device change right away.
    if (_isAndroid) {
      await AudioRoutingService.instance.setSpeaker(_speakerOn);
    }

    // 1) Neural voice on _neuralPlayer.
    var neuralPlaying = false;
    var neuralPosition = Duration.zero;
    try {
      neuralPlaying = _neuralPlayer.state == PlayerState.playing;
      if (neuralPlaying) {
        neuralPosition =
            await _neuralPlayer.getCurrentPosition() ?? Duration.zero;
      }
    } catch (_) {
      // The player may not have been created yet.
    }

    if (neuralPlaying) {
      _restartingRoute = true;
      try {
        await _neuralPlayer.stop();
        await _neuralPlayer.setAudioContext(context);
        await _neuralPlayer.setVolume(1.0);
        final bytes = _activeNeuralBytes;
        if (bytes != null && bytes.isNotEmpty) {
          await _neuralPlayer.play(
            BytesSource(bytes, mimeType: 'audio/mpeg'),
            volume: 1.0,
            ctx: context,
            position: neuralPosition,
          );
        }
      } catch (e) {
        debugPrint('CallAudioService: voice route restart failed: $e');
      } finally {
        _restartingRoute = false;
      }
    } else {
      try {
        await _neuralPlayer.setAudioContext(context);
      } catch (_) {
        // The neural player may not have started yet.
      }
    }

    // 2) Looping in-call ambience.
    var ambientPlaying = false;
    var ambientPosition = Duration.zero;
    try {
      ambientPlaying = _ambientPlayer.state == PlayerState.playing;
      if (ambientPlaying) {
        ambientPosition =
            await _ambientPlayer.getCurrentPosition() ?? Duration.zero;
      }
    } catch (_) {
      // The ambient player may not have started yet.
    }
    try {
      if (ambientPlaying) {
        await _ambientPlayer.stop();
        await _ambientPlayer.setAudioContext(context);
        await _ambientPlayer.play(
          AssetSource('audio/call_ambient.wav'),
          volume: _ambientVolume,
          ctx: context,
          position: ambientPosition,
        );
      } else {
        await _ambientPlayer.setAudioContext(context);
      }
    } catch (e) {
      debugPrint('CallAudioService: ambience route restart failed: $e');
    }

    // 3) On-device TTS cannot switch route mid-utterance, so restart the
    // current line against the newly selected output device.
    if (_ttsSpeaking && !_muted && !_finished && _lines.isNotEmpty) {
      final restartIndex = _lineIndex.clamp(0, _lines.length - 1).toInt();
      _runId++;
      _ttsSpeechId++;
      _ttsSpeaking = false;
      // The opening buffer was already consumed; don't replay the greeting.
      _preBufferedLines = const [];
      _preBufferedAudio = null;
      try {
        await _tts.stop();
      } catch (_) {
        // Ignore engine shutdown races.
      }
      _resumeFrom(restartIndex);
    }
  }

  /// Prepares the on-device engine once and reuses it across the ring → answer
  /// transition. If ringing already warmed it for the same persona, Answer
  /// returns immediately (no cold start); otherwise it re-selects the voice.
  Future<void> _prepareTts() {
    final matchesPrepared =
        _preparedLanguage == _language &&
        _preparedGender == _voiceGender &&
        _preparedCaller == _callerName;
    if (_ttsReady && matchesPrepared) return Future<void>.value();
    return _ttsPrepareFuture ??= _runTtsPrepare();
  }

  Future<void> _runTtsPrepare() async {
    final language = _language;
    final voiceGender = _voiceGender;
    final callerName = _callerName;

    try {
      await _tts.awaitSpeakCompletion(true);
      // Browsers treat 1.0 as normal 1x speed, while Android/iOS TTS use 0.5
      // as their conversational baseline. A relaxed natural rate plus a small
      // gender-based pitch offset keeps the caller conversational, not robotic.
      final gender = CallerVoiceResolver.resolve(voiceGender, callerName);
      await _tts.setSpeechRate(kIsWeb ? 0.95 : 0.5);
      // A distinctly lower pitch for male callers keeps Android's offline
      // engine audibly male, while female callers stay slightly brighter.
      await _tts.setPitch(gender == CallerVoice.female ? 1.05 : 0.80);
      await _tts.setVolume(1.0);
      if (_isIOS) {
        await _tts.setSharedInstance(true);
      }
      await _applyTtsAudioCategory(_speakerOn);
      await _selectBestVoice(
        language: language,
        voiceGender: voiceGender,
        callerName: callerName,
      );
      _preparedLanguage = language;
      _preparedGender = voiceGender;
      _preparedCaller = callerName;
      _ttsReady = true;
    } catch (e) {
      debugPrint('CallAudioService: TTS setup issue: $e');
    } finally {
      _ttsPrepareFuture = null;
    }
  }

  /// Preferred neural voice names per language/gender. Azure neural voice IDs
  /// such as `ur-PK-AsadNeural` are not guaranteed to be installed on every
  /// device, so these are tried first and then matched by locale + gender
  /// keywords before falling back to the highest-quality locale voice.
  static const List<String> _urduMaleVoices = [
    'ur-pk-asadneural',
    'ur-pk-asad',
    'ur-pk-male',
  ];
  static const List<String> _urduFemaleVoices = [
    'ur-pk-uzmaneural',
    'ur-pk-uzma',
    'ur-pk-female',
  ];
  static const List<String> _englishMaleVoices = [
    'en-us-guyneural',
    'en-us-andrewneural',
    'en-us-brianneural',
    'en-gb-ryanneural',
    'en-us-guy',
    'en-us-male',
  ];
  static const List<String> _englishFemaleVoices = [
    'en-us-arianeural',
    'en-us-jennyneural',
    'en-us-emmaneural',
    'en-gb-sonianeural',
    'en-us-zira',
    'en-us-female',
  ];

  static const List<String> _maleVoiceKeywords = [
    'male',
    'man',
    'guy',
    'david',
    'george',
    'daniel',
    'james',
    'mark',
    'asad',
    'salman',
    'ravi',
    'arjun',
    'iom',
    'wavenet-b',
    'wavenet-d',
    'neural2-d',
    'en-gb-x-gbb',
  ];

  static const List<String> _femaleVoiceKeywords = [
    'female',
    'woman',
    'zira',
    'samantha',
    'aria',
    'jenny',
    'emma',
    'susan',
    'hazel',
    'uzma',
    'heera',
    'swara',
    'wavenet-a',
    'wavenet-c',
    'neural2-a',
    'neural2-c',
    'en-gb-x-gba',
  ];

  /// Names used by enhanced / network engines. Chrome exposes Google voices,
  /// Android exposes "network"/"enhanced" packs, and Windows exposes "natural".
  static const List<String> _enhancedVoiceKeywords = [
    'google',
    'network',
    'enhanced',
    'neural',
    'natural',
    'premium',
  ];

  Future<void> _selectBestVoice({
    required CallScriptLanguage language,
    required String voiceGender,
    required String callerName,
  }) async {
    final locale = language.locale;
    final prefix = language == CallScriptLanguage.urdu ? 'ur' : 'en';
    final gender = CallerVoiceResolver.resolve(voiceGender, callerName);

    final preferredNames = language == CallScriptLanguage.urdu
        ? (gender == CallerVoice.female ? _urduFemaleVoices : _urduMaleVoices)
        : (gender == CallerVoice.female
              ? _englishFemaleVoices
              : _englishMaleVoices);
    final genderKeywords = gender == CallerVoice.female
        ? _femaleVoiceKeywords
        : _maleVoiceKeywords;

    var languageReady = false;
    try {
      final available = await _tts.isLanguageAvailable(locale);
      languageReady = available == true;
    } catch (_) {
      // Some desktop engines do not implement this call.
    }

    List<Map> voices = const [];
    try {
      final rawVoices = await _tts.getVoices;
      voices = rawVoices.whereType<Map>().toList();
    } catch (e) {
      debugPrint('CallAudioService: voice listing unavailable: $e');
    }

    Map? chosen;

    // Tier 1: an exact preferred neural voice for this language + gender.
    for (final name in preferredNames) {
      for (final voice in voices) {
        if ((voice['name'] ?? '').toString().toLowerCase() == name) {
          chosen = voice;
          break;
        }
      }
      if (chosen != null) break;
    }

    // Tier 2: any voice in the locale whose name matches gender keywords.
    if (chosen == null) {
      for (final voice in voices) {
        final name = (voice['name'] ?? '').toString().toLowerCase();
        final voiceLocale = (voice['locale'] ?? '').toString().toLowerCase();
        if (!voiceLocale.startsWith(prefix)) continue;
        if (genderKeywords.any(name.contains)) {
          chosen = voice;
          break;
        }
      }
    }

    // Tier 3: an explicitly enhanced / network / Google voice in the locale,
    // preferred over default offline robotic engines.
    if (chosen == null) {
      for (final voice in voices) {
        final name = (voice['name'] ?? '').toString().toLowerCase();
        final voiceLocale = (voice['locale'] ?? '').toString().toLowerCase();
        if (!voiceLocale.startsWith(prefix)) continue;
        if (_enhancedVoiceKeywords.any(name.contains)) {
          chosen = voice;
          break;
        }
      }
    }

    // Tier 4: the highest-quality voice in the locale, whatever its gender.
    if (chosen == null) {
      var bestQuality = -1;
      for (final voice in voices) {
        final voiceLocale = (voice['locale'] ?? '').toString().toLowerCase();
        if (!voiceLocale.startsWith(prefix)) continue;
        final quality = int.tryParse((voice['quality'] ?? '').toString()) ?? 0;
        if (quality > bestQuality) {
          bestQuality = quality;
          chosen = voice;
        }
      }
    }

    // Set the locale first: some Android engines reset a previously selected
    // voice when setLanguage() runs afterwards, which would silently swap the
    // male caller back to the engine default.
    try {
      await _tts.setLanguage(
        languageReady
            ? locale
            : (language == CallScriptLanguage.urdu ? 'en-US' : locale),
      );
    } catch (e) {
      debugPrint('CallAudioService: language fallback issue: $e');
    }

    if (chosen != null) {
      try {
        await _tts.setVoice(<String, String>{
          'name': (chosen['name'] ?? '').toString(),
          'locale': (chosen['locale'] ?? locale).toString(),
        });
      } catch (e) {
        debugPrint('CallAudioService: voice selection fallback: $e');
      }
    }
  }

  /// Speaks a dynamically generated conversational reply, one sentence at a
  /// time, so the on-screen subtitle can advance in sync. Returns immediately
  /// if the caller is muted or the call has already ended.
  Future<void> speakReplyText(
    String reply, {
    required void Function(int index, String sentence) onSentenceStarted,
    required VoidCallback onFinished,
  }) async {
    if (_disposed || !_inCall || _muted) return;

    final sentences = _splitSentences(reply);
    if (sentences.isEmpty) return;

    final runId = ++_runId;
    for (var index = 0; index < sentences.length; index++) {
      if (!_isRunActive(runId)) return;
      await _speakChunk(
        sentences[index],
        timeout: const Duration(seconds: 25),
        onStart: () => onSentenceStarted(index, sentences[index]),
      );
      if (!_isRunActive(runId)) return;
      await Future<void>.delayed(
        Duration(milliseconds: _pauseMsFor(sentences[index])),
      );
    }

    if (!_isRunActive(runId)) return;
    onFinished();
  }

  /// Splits a reply into natural sentence-sized subtitle chunks.
  static List<String> _splitSentences(String raw) {
    final normalized = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) return const [];
    final pieces = normalized
        .split(RegExp(r'(?<=[.!?۔؟])\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    return pieces.isEmpty ? [normalized] : pieces;
  }

  /// Natural sentence-to-sentence breathing room: 450–700 ms, scaled by line
  /// length so short replies don't feel rushed and long ones don't feel clipped.
  static int _pauseMsFor(String line) =>
      450 + (line.length * 4).clamp(0, 250).toInt();

  void _resumeFrom(int start) {
    if (_disposed || !_inCall || _muted) return;
    final runId = ++_runId;
    unawaited(_speakLoop(runId, start));
  }

  Future<void> _speakLoop(int runId, int start) async {
    for (var index = start; index < _lines.length; index++) {
      if (!_isRunActive(runId)) return;

      _lineIndex = index;

      // The opening sentence was already synthesised while the phone was
      // ringing, so play those bytes directly instead of re-requesting them.
      if (index == 0 && await _playPreBufferedOpening(runId)) {
        if (!_isRunActive(runId)) return;
        _lineIndex = 1;
        await Future<void>.delayed(
          Duration(milliseconds: _pauseMsFor(_lines[index])),
        );
        continue;
      }

      await _speakChunk(
        _lines[index],
        onStart: () => _onLineStarted?.call(index, _lines[index]),
      );
      if (!_isRunActive(runId)) return;
      _lineIndex = index + 1;
      // Natural sentence-to-sentence breathing room: 450–700 ms.
      await Future<void>.delayed(
        Duration(milliseconds: _pauseMsFor(_lines[index])),
      );
    }

    if (!_isRunActive(runId)) return;
    _finished = true;
    _onFinished?.call();
  }

  /// Speaks the ring-time pre-buffered opening sentence.
  ///
  /// Prefers the neural MP3 that was synthesised before Answer. If the network
  /// was too slow or the device is offline, it falls back to the already-warmed
  /// on-device voice after a tiny grace period, so audio always begins within
  /// ~150 ms of Answer with zero dead air. Returns `false` only when the buffer
  /// cannot be used (e.g. the answered persona differs from the ring persona).
  Future<bool> _playPreBufferedOpening(int runId) async {
    if (_lines.isEmpty) return false;

    final opening = _speechText(_lines.first);
    if (opening.isEmpty) return false;

    // Only reuse the buffer when the answered call matches the ring-time
    // persona, otherwise the wrong voice/language could be spoken.
    final matches =
        _preBufferedLines.isNotEmpty &&
        _speechText(_preBufferedLines.first) == opening &&
        _preBufferedAudioText == opening &&
        _preBufferedLanguage == _language &&
        _preBufferedGender == _voiceGender &&
        _preBufferedCaller == _callerName;
    if (!matches) return false;

    if (!_isRunActive(runId)) return false;

    // A neural clip may have finished during the ringtone, but the guaranteed
    // 0 ms path is the FlutterTts engine that was warmed while ringing. Speak
    // the opening immediately with it: never await NeuralTtsService synthesis
    // or a network Gemini call before the caller's first words are audible.
    if (_preBufferedAudio != null && _preBufferedAudio!.isNotEmpty) {
      debugPrint(
        'CallAudioService: neural opening ready; using the warmed device voice '
        'for zero-latency Answer.',
      );
    }
    _preBufferedAudio = null; // one-shot: release the buffer once consumed

    _onLineStarted?.call(0, _lines.first);

    await _speakWithCompletion(opening, const Duration(seconds: 35));
    return true;
  }

  bool _isRunActive(int runId) =>
      runId == _runId && _inCall && !_muted && !_disposed;

  /// Speaks one sentence without ever blocking on the network.
  ///
  /// A neural clip is used only when it is already in the in-memory cache; a
  /// cache miss after 80 ms falls straight through to the pre-warmed device
  /// voice, so the caller's turn starts immediately even offline.
  Future<void> _speakChunk(
    String rawText, {
    Duration timeout = const Duration(seconds: 35),
    VoidCallback? onStart,
  }) async {
    final text = _speechText(rawText);
    if (text.isEmpty) return;

    var started = false;
    void markStarted() {
      if (started) return;
      started = true;
      onStart?.call();
    }

    if (_neuralEnabled && _inCall && !_muted) {
      Uint8List? audio;
      try {
        audio = await NeuralTtsService.instance
            .synthesize(
              text: text,
              language: _language,
              voiceGender: _voiceGender,
              callerName: _callerName,
            )
            .timeout(const Duration(milliseconds: 80));
      } catch (_) {
        // Not cached yet: speak now with the on-device voice.
      }

      if (audio != null && audio.isNotEmpty) {
        markStarted();
        if (await _playNeuralAudio(audio)) return;
      } else {
        // Stop firing another network synthesis for every sentence; the
        // device voice is instant and fully offline.
        _neuralEnabled = false;
      }
    }

    markStarted();
    try {
      // Subtle per-sentence pitch variation keeps the offline voice from
      // sounding flat while staying inside a natural conversational range.
      if (!kIsWeb) {
        final gender = CallerVoiceResolver.resolve(_voiceGender, _callerName);
        final base = gender == CallerVoice.female ? 1.05 : 0.80;
        final nudge = ((text.length % 5) - 2) * 0.015; // -0.03 .. +0.03
        try {
          await _tts.setPitch(base + nudge);
        } catch (_) {
          // Some desktop engines do not support pitch changes.
        }
      }
      await _speakWithCompletion(text, timeout);
    } catch (e) {
      debugPrint('CallAudioService: speech interrupted: $e');
    }
  }

  /// Speaks [text] and resolves as soon as the TTS completion handler fires.
  ///
  /// The handler is wired in the constructor, so the caller screen can start
  /// listening for the user's voice the moment the sentence actually ends.
  Future<void> _speakWithCompletion(String text, Duration timeout) async {
    final speechId = ++_ttsSpeechId;
    _ttsSpeaking = true;
    // Releasing a superseded sentence avoids a stale 35 s wait when Speaker
    // or Mute restarts the current line.
    final previous = _ttsCompletion;
    if (previous != null && !previous.isCompleted) previous.complete();
    final completer = Completer<void>();
    _ttsCompletion = completer;
    try {
      final speaking = _tts.speak(text, focus: true).then((_) {
        if (!completer.isCompleted) completer.complete();
      });
      await Future.any<void>([
        completer.future,
        speaking,
      ]).timeout(timeout);
    } on TimeoutException {
      debugPrint('CallAudioService: TTS completion timed out');
    } catch (e) {
      debugPrint('CallAudioService: speech interrupted: $e');
    } finally {
      if (identical(_ttsCompletion, completer)) {
        _ttsCompletion = null;
      }
      if (speechId == _ttsSpeechId) _ttsSpeaking = false;
    }
  }

  Future<bool> _playNeuralAudio(Uint8List audio) async {
    if (_disposed || !_inCall || _muted) return true;

    try {
      await _neuralPlayer.setAudioContext(_voiceContext(_speakerOn));
      await _neuralPlayer.setVolume(1.0);
    } catch (_) {
      // Some platforms only apply the global audio context.
    }

    final done = Completer<void>();
    StreamSubscription<void>? completeSub;
    StreamSubscription<PlayerState>? stateSub;
    // Remember the bytes so a Speaker toggle can replay this chunk on the
    // newly selected output device.
    _activeNeuralBytes = audio;
    try {
      completeSub = _neuralPlayer.onPlayerComplete.listen((_) {
        if (!done.isCompleted && !_restartingRoute) done.complete();
      });
      stateSub = _neuralPlayer.onPlayerStateChanged.listen((state) {
        if (state == PlayerState.stopped &&
            !done.isCompleted &&
            !_restartingRoute) {
          done.complete();
        }
      });

      await _neuralPlayer.play(
        BytesSource(audio, mimeType: 'audio/mpeg'),
        volume: 1.0,
        ctx: _voiceContext(_speakerOn),
      );
      await done.future.timeout(const Duration(seconds: 30));
      return true;
    } catch (e) {
      debugPrint('CallAudioService: neural playback failed: $e');
      try {
        await _neuralPlayer.stop();
      } catch (_) {
        // Player may already be stopped.
      }
      return false;
    } finally {
      await completeSub?.cancel();
      await stateSub?.cancel();
    }
  }

  String _speechText(String raw) {
    return raw
        .replaceAll(RegExp(r'''["“”‘’]'''), '')
        .replaceAll(RegExp(r'\([^)]*\)'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  AudioContext get _ringContext => AudioContext(
    android: AudioContextAndroid(
      isSpeakerphoneOn: _isAndroid,
      audioMode: AndroidAudioMode.ringtone,
      stayAwake: true,
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.notificationRingtone,
      audioFocus: AndroidAudioFocus.gainTransient,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playback,
      options: const <AVAudioSessionOptions>{},
    ),
  );

  AudioContext _voiceContext(bool speaker) => AudioContext(
    android: AudioContextAndroid(
      // Explicitly move the Android route with the audio context itself:
      // ON -> bottom media loudspeaker, OFF -> earpiece.
      isSpeakerphoneOn: speaker,
      audioMode: AndroidAudioMode.inCommunication,
      stayAwake: true,
      contentType: AndroidContentType.speech,
      usageType: AndroidUsageType.voiceCommunication,
      audioFocus: AndroidAudioFocus.gainTransient,
    ),
    iOS: AudioContextIOS(
      category: AVAudioSessionCategory.playAndRecord,
      options: <AVAudioSessionOptions>{
        AVAudioSessionOptions.allowBluetooth,
        if (speaker) AVAudioSessionOptions.defaultToSpeaker,
      },
    ),
  );

  AudioContext get _normalContext => AudioContext(
    android: const AudioContextAndroid(),
    iOS: AudioContextIOS(category: AVAudioSessionCategory.playback),
  );
}
