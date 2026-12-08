import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:relyapp/services/audio_routing_service.dart';
import 'package:relyapp/services/neural_tts_service.dart';
import 'package:relyapp/services/response_service.dart';
import 'package:relyapp/utils/platform_utils.dart' as platform;

/// Owns the fake-call audio experience:
/// * a looping ringtone for the in-app fallback dialer,
/// * routed in-call ambience (earpiece by default, speaker on demand),
/// * and a sequential neural TTS call script in Urdu or English.
class CallAudioService {
  CallAudioService() {
    _tts.setErrorHandler((message) {
      debugPrint('CallAudioService: TTS error: $message');
    });
  }

  final AudioPlayer _ringtonePlayer = AudioPlayer(playerId: 'rely-ringtone');
  final AudioPlayer _ambientPlayer = AudioPlayer(playerId: 'rely-call-ambient');
  final AudioPlayer _neuralPlayer = AudioPlayer(playerId: 'rely-neural-voice');
  final FlutterTts _tts = FlutterTts();

  static const double _ringtoneVolume = 0.7;
  static const double _ambientVolume = 0.34;

  /// First spoken line pre-buffered at incoming-call start so Answer-tap
  /// yields playback in under 150 ms.
  List<String> _preBufferedLines = const [];
  CallScriptLanguage _preBufferedLanguage = CallScriptLanguage.english;

  Future<void> preBufferFirstLine(List<String> lines, CallScriptLanguage language) async {
    if (_disposed) return;
    _preBufferedLines = lines.where((line) => line.trim().isNotEmpty).toList();
    _preBufferedLanguage = language;
    // Prime TTS without starting audible playback.
    await _prepareTts();
    await _selectBestVoice();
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
    try {
      await _ringtonePlayer.stop();
    } catch (_) {
      // The ringtone may never have started on native CallKit devices.
    }
  }

  /// Starts the in-call ambience and caller speech.
  ///
  /// The caller screen owns the 1.5-second answer delay so it can show a
  /// "Connecting…" state before audio begins.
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

    // Each call may use a different language/gender, so voices are re-selected
    // once per answered call instead of being cached forever. The neural
    // engine is retried on every new call in case the previous call was offline.
    _ttsReady = false;
    _neuralEnabled = true;

    await _applyOutputRoute(speaker);
    await _prepareTts();

    if (!_inCall || _muted || _lines.isEmpty) return;

    await _startAmbient();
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
    _speakerOn = enabled;
    await _applyOutputRoute(enabled);
  }

  /// Stops speech, ambience, ringtone, and restores the normal audio route.
  Future<void> stop() async {
    _inCall = false;
    _finished = false;
    _runId++;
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
    } catch (_) {
      // The neural player may not have started yet.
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

  Future<void> _prepareTts() async {
    if (_ttsReady) return;

    try {
      await _tts.awaitSpeakCompletion(true);
      // Browsers treat 1.0 as normal 1x speed, while Android/iOS TTS use 0.5
      // as their conversational baseline. 0.95 on Web and 0.52 on Android
      // keeps the caller sounding like a relaxed phone conversation rather
      // than the default clipped pace.
      await _tts.setSpeechRate(kIsWeb ? 0.95 : 0.52);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      if (_isIOS) {
        await _tts.setSharedInstance(true);
      }
      await _applyTtsAudioCategory(_speakerOn);
      await _selectBestVoice();
    } catch (e) {
      debugPrint('CallAudioService: TTS setup issue: $e');
    }

    _ttsReady = true;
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
    'ravi',
    'arjun',
    'iom',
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

  Future<void> _selectBestVoice() async {
    final locale = _language.locale;
    final prefix = _language == CallScriptLanguage.urdu ? 'ur' : 'en';
    final gender = CallerVoiceResolver.resolve(_voiceGender, _callerName);

    final preferredNames = _language == CallScriptLanguage.urdu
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
        final quality =
            int.tryParse((voice['quality'] ?? '').toString()) ?? 0;
        if (quality > bestQuality) {
          bestQuality = quality;
          chosen = voice;
        }
      }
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

    try {
      await _tts.setLanguage(
        languageReady
            ? locale
            : (_language == CallScriptLanguage.urdu ? 'en-US' : locale),
      );
    } catch (e) {
      debugPrint('CallAudioService: language fallback issue: $e');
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
      final pauseMs =
          450 + (sentences[index].length * 4).clamp(0, 250).toInt();
      await Future<void>.delayed(Duration(milliseconds: pauseMs));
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

  void _resumeFrom(int start) {
    if (_disposed || !_inCall || _muted) return;
    final runId = ++_runId;
    unawaited(_speakLoop(runId, start));
  }

  Future<void> _speakLoop(int runId, int start) async {
    for (var index = start; index < _lines.length; index++) {
      if (!_isRunActive(runId)) return;

      _lineIndex = index;

      await _speakChunk(
        _lines[index],
        onStart: () => _onLineStarted?.call(index, _lines[index]),
      );
      if (!_isRunActive(runId)) return;
      _lineIndex = index + 1;
      // Natural sentence-to-sentence breathing room: 450-700 ms, scaled by
      // how long the line was so short replies don't feel rushed and long
      // ones don't feel clipped.
      final pauseMs = 450 + (_lines[index].length * 4).clamp(0, 250).toInt();
      await Future<void>.delayed(Duration(milliseconds: pauseMs));
    }

    if (!_isRunActive(runId)) return;
    _finished = true;
    _onFinished?.call();
  }

  bool _isRunActive(int runId) =>
      runId == _runId && _inCall && !_muted && !_disposed;

  /// Speaks one sentence with the online neural engine first, falling back to
  /// the best installed device voice only when the network engine is
  /// unavailable (typically offline).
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
            .timeout(const Duration(seconds: 16));
      } catch (e) {
        debugPrint('CallAudioService: neural synthesis failed: $e');
      }

      if (audio != null && audio.isNotEmpty) {
        markStarted();
        if (await _playNeuralAudio(audio)) return;
      }

      // If neither online engine produced audio this call, stop retrying on
      // every sentence and use the enhanced on-device voice for the remainder.
      _neuralEnabled = false;
    }

    markStarted();
    try {
      await _tts.speak(text, focus: true).timeout(timeout);
    } catch (e) {
      debugPrint('CallAudioService: speech interrupted: $e');
    }
  }

  Future<bool> _playNeuralAudio(Uint8List audio) async {
    if (_disposed || !_inCall || _muted) return true;

    try {
      await _neuralPlayer.setAudioContext(_voiceContext(_speakerOn));
    } catch (_) {
      // Some platforms only apply the global audio context.
    }

    final done = Completer<void>();
    StreamSubscription<void>? completeSub;
    StreamSubscription<PlayerState>? stateSub;
    try {
      completeSub = _neuralPlayer.onPlayerComplete.listen((_) {
        if (!done.isCompleted) done.complete();
      });
      stateSub = _neuralPlayer.onPlayerStateChanged.listen((state) {
        if (state == PlayerState.stopped && !done.isCompleted) {
          done.complete();
        }
      });

      await _neuralPlayer.play(
        BytesSource(audio, mimeType: 'audio/mpeg'),
        volume: 1.0,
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
      // Only Android can route to the earpiece vs. the loudspeaker.
      isSpeakerphoneOn: _isAndroid && speaker,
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
