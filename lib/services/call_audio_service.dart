import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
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
  final FlutterTts _tts = FlutterTts();

  static const double _ringtoneVolume = 0.7;
  static const double _ambientVolume = 0.34;

  List<String> _lines = const [];
  CallScriptLanguage _language = CallScriptLanguage.english;
  bool _speakerOn = false;
  bool _muted = false;
  bool _inCall = false;
  bool _finished = false;
  bool _ttsReady = false;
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
    required void Function(int index, String line) onLineStarted,
    required VoidCallback onFinished,
  }) async {
    if (_disposed) return;

    _lines = lines.where((line) => line.trim().isNotEmpty).toList();
    _language = language;
    _speakerOn = speaker;
    _muted = muted;
    _inCall = true;
    _finished = false;
    _lineIndex = 0;
    _onLineStarted = onLineStarted;
    _onFinished = onFinished;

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
      await _tts.setSpeechRate(
        _language == CallScriptLanguage.urdu ? 0.42 : 0.48,
      );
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

  Future<void> _selectBestVoice() async {
    final locale = _language.locale;
    final prefix = _language == CallScriptLanguage.urdu ? 'ur' : 'en';
    var languageReady = false;

    try {
      final available = await _tts.isLanguageAvailable(locale);
      languageReady = available == true;
    } catch (_) {
      // Some desktop engines do not implement this call.
    }

    if (languageReady) {
      try {
        final voices = await _tts.getVoices;
        Map? bestVoice;
        var bestQuality = -1;

        for (final rawVoice in voices) {
          if (rawVoice is! Map) continue;
          final voiceLocale = (rawVoice['locale'] ?? '')
              .toString()
              .toLowerCase();
          if (!voiceLocale.startsWith(prefix)) continue;
          final quality =
              int.tryParse((rawVoice['quality'] ?? '').toString()) ?? 0;
          if (quality > bestQuality) {
            bestQuality = quality;
            bestVoice = rawVoice;
          }
        }

        if (bestVoice != null) {
          await _tts.setVoice(<String, String>{
            'name': (bestVoice['name'] ?? '').toString(),
            'locale': (bestVoice['locale'] ?? locale).toString(),
          });
        }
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

  void _resumeFrom(int start) {
    if (_disposed || !_inCall || _muted) return;
    final runId = ++_runId;
    unawaited(_speakLoop(runId, start));
  }

  Future<void> _speakLoop(int runId, int start) async {
    for (var index = start; index < _lines.length; index++) {
      if (!_isRunActive(runId)) return;

      _lineIndex = index;
      _onLineStarted?.call(index, _lines[index]);

      try {
        await _tts
            .speak(_speechText(_lines[index]), focus: true)
            .timeout(const Duration(seconds: 35));
      } catch (e) {
        debugPrint('CallAudioService: speech interrupted: $e');
      }

      if (!_isRunActive(runId)) return;
      _lineIndex = index + 1;
      await Future<void>.delayed(const Duration(milliseconds: 450));
    }

    if (!_isRunActive(runId)) return;
    _finished = true;
    _onFinished?.call();
  }

  bool _isRunActive(int runId) =>
      runId == _runId && _inCall && !_muted && !_disposed;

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
