import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:relyapp/services/response_service.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Online neural TTS streamer for the fake call.
///
/// Primary engine: Microsoft Edge Read Aloud neural voices, which include the
/// native Pakistani voices `ur-PK-AsadNeural` (male) and `ur-PK-UzmaNeural`
/// (female). Audio arrives as MP3 chunks over a websocket and is cached per
/// sentence before playback.
///
/// Secondary engine: Google Translate's online speech endpoint (also natural,
/// but not gender-selectable).
///
/// Returns `null` only when every online engine fails, which lets
/// [CallAudioService] fall back to the best on-device voice.
class NeuralTtsService {
  NeuralTtsService._();

  static final NeuralTtsService instance = NeuralTtsService._();

  static const String _trustedClientToken =
      '6A5AA1D4EAFF4E9FB37E23D68491D6F4';
  static const String _edgeVersion = '1-130.0.2849.68';
  static const String _edgeHost = 'speech.platform.bing.com';
  static const String _outputFormat =
      'audio-24khz-48kbitrate-mono-mp3';

  static const Duration _edgeTimeout = Duration(seconds: 14);
  static const Duration _googleTimeout = Duration(seconds: 10);

  static const String _urduMaleVoice = 'ur-PK-AsadNeural';
  static const String _urduFemaleVoice = 'ur-PK-UzmaNeural';
  static const String _englishMaleVoice = 'en-US-AndrewNeural';
  static const String _englishFemaleVoice = 'en-US-AvaNeural';

  /// Recently synthesised lines stay in memory so a timer-triggered call can
  /// start its pre-warmed greeting without another network round-trip.
  static const int _cacheLimit = 24;
  final Map<String, Uint8List> _audioCache = <String, Uint8List>{};

  /// Synthesizes [text] into MP3 bytes using a natural neural voice.
  Future<Uint8List?> synthesize({
    required String text,
    required CallScriptLanguage language,
    required String voiceGender,
    required String callerName,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return null;

    final gender = CallerVoiceResolver.resolve(voiceGender, callerName);
    final cacheKey = '${language.name}|${gender.name}|$clean';
    final cached = _audioCache[cacheKey];
    if (cached != null && cached.isNotEmpty) return cached;

    final voiceName = _voiceNameFor(language, gender);
    final ssml = _buildSsml(
      voiceName: voiceName,
      text: clean,
      language: language,
      gender: gender,
    );

    final edgeAudio = await _synthesizeEdge(ssml);
    if (edgeAudio != null && edgeAudio.isNotEmpty) {
      _remember(cacheKey, edgeAudio);
      return edgeAudio;
    }

    final googleAudio = await _synthesizeGoogle(clean, language);
    if (googleAudio != null && googleAudio.isNotEmpty) {
      _remember(cacheKey, googleAudio);
    }
    return googleAudio;
  }

  void _remember(String key, Uint8List audio) {
    if (_audioCache.length >= _cacheLimit) {
      _audioCache.remove(_audioCache.keys.first);
    }
    _audioCache[key] = audio;
  }

  static String _voiceNameFor(
    CallScriptLanguage language,
    CallerVoice gender,
  ) {
    if (language == CallScriptLanguage.urdu) {
      return gender == CallerVoice.female ? _urduFemaleVoice : _urduMaleVoice;
    }
    return gender == CallerVoice.female
        ? _englishFemaleVoice
        : _englishMaleVoice;
  }

  static String _buildSsml({
    required String voiceName,
    required String text,
    required CallScriptLanguage language,
    required CallerVoice gender,
  }) {
    final langTag = language == CallScriptLanguage.urdu ? 'ur-PK' : 'en-US';
    // Subtle prosody shaping: a slightly relaxed rate, plus a small pitch lift
    // for female callers and dip for male callers. This is what keeps the
    // delivery conversational rather than flat/robotic.
    final rate = language == CallScriptLanguage.urdu ? '-3%' : '-2%';
    final pitch = gender == CallerVoice.female ? '+2Hz' : '-2Hz';
    final escaped = _escapeXml(text);
    return "<speak version='1.0' "
        "xmlns='http://www.w3.org/2001/10/synthesis' "
        "xml:lang='$langTag'>"
        "<voice name='$voiceName'>"
        "<prosody rate='$rate' pitch='$pitch' volume='+0%'>$escaped</prosody>"
        '</voice></speak>';
  }

  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  Future<Uint8List?> _synthesizeEdge(String ssml) async {
    WebSocketChannel? channel;
    try {
      final connectionId = _randomHex(32);
      final uri = Uri.parse(
        'wss://$_edgeHost/consumer/speech/synthesize/readaloud/edge/v1'
        '?TrustedClientToken=$_trustedClientToken'
        '&ConnectionId=$connectionId'
        '&Sec-MS-GEC=${_secMsGec()}'
        '&Sec-MS-GEC-Version=$_edgeVersion',
      );

      channel = WebSocketChannel.connect(uri);
      await channel.ready.timeout(_edgeTimeout);

      channel.sink.add(_configMessage());
      channel.sink.add(_ssmlMessage(ssml));

      final audio = BytesBuilder(copy: false);
      await for (final message in channel.stream.timeout(
        const Duration(seconds: 12),
      )) {
        if (message is String) {
          if (message.contains('Path:turn.end')) break;
          continue;
        }
        if (message is ByteData) {
          _appendAudioFrame(audio, message.buffer.asUint8List());
          continue;
        }
        if (message is List<int>) {
          _appendAudioFrame(audio, Uint8List.fromList(message));
        }
      }

      final bytes = audio.takeBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (e) {
      debugPrint('NeuralTtsService: Edge synthesis unavailable: $e');
      return null;
    } finally {
      try {
        await channel?.sink.close();
      } catch (_) {
        // Connection already closed.
      }
    }
  }

  /// Removes the binary frame header and appends the MP3 payload.
  static void _appendAudioFrame(BytesBuilder audio, Uint8List frame) {
    if (frame.length < 2) return;
    final headerLength = (frame[0] << 8) | frame[1];
    final audioStart = 2 + headerLength;
    if (audioStart >= frame.length) return;
    final header = utf8.decode(
      frame.sublist(2, audioStart),
      allowMalformed: true,
    );
    if (!header.contains('Path:audio')) return;
    audio.add(frame.sublist(audioStart));
  }

  static String _configMessage() {
    final timestamp = _edgeTimestamp();
    const payload =
        '{"context":{"synthesis":{"audio":{"metadataoptions":'
        '{"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"false"},'
        '"outputFormat":"$_outputFormat"}}}}';
    return 'X-Timestamp:$timestamp\r\n'
        'Content-Type:application/json; charset=utf-8\r\n'
        'Path:speech.config\r\n\r\n'
        '$payload';
  }

  static String _ssmlMessage(String ssml) {
    final timestamp = _edgeTimestamp();
    final requestId = _randomHex(32);
    return 'X-RequestId:$requestId\r\n'
        'Content-Type:application/ssml+xml\r\n'
        'X-Timestamp:$timestamp\r\n'
        'Path:ssml\r\n\r\n'
        '$ssml';
  }

  /// Microsoft's anti-abuse token: SHA-256 of the current Windows epoch time
  /// (rounded to 5 minutes) followed by the public client token.
  static String _secMsGec() {
    final unixSeconds =
        DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final windowsEpochSeconds = unixSeconds + 11644473600;
    final rounded = windowsEpochSeconds - (windowsEpochSeconds % 300);
    final ticks = rounded * 10000000;
    return sha256
        .convert(utf8.encode('$ticks$_trustedClientToken'))
        .toString()
        .toUpperCase();
  }

  static String _edgeTimestamp() {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final now = DateTime.now().toUtc();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${weekdays[now.weekday - 1]} ${months[now.month - 1]} '
        '${two(now.day)} ${now.year} '
        '${two(now.hour)}:${two(now.minute)}:${two(now.second)} '
        'GMT+0000 (Coordinated Universal Time)';
  }

  static String _randomHex(int length) {
    final random = math.Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(random.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }

  /// Cross-platform online fallback. Google returns short MP3 clips for the
  /// requested language, so the call still sounds natural if Edge is blocked.
  Future<Uint8List?> _synthesizeGoogle(
    String text,
    CallScriptLanguage language,
  ) async {
    final langCode = language == CallScriptLanguage.urdu ? 'ur' : 'en';
    try {
      final uri = Uri.https(
        'translate.google.com',
        '/translate_tts',
        {
          'ie': 'UTF-8',
          'q': text,
          'tl': langCode,
          'client': 'tw-ob',
        },
      );
      final response = await http
          .get(
            uri,
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 14; Redmi 13) '
                  'AppleWebKit/537.36 (KHTML, like Gecko) '
                  'Chrome/130.0.0.0 Mobile Safari/537.36',
              'Referer': 'https://translate.google.com/',
            },
          )
          .timeout(_googleTimeout);
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        return response.bodyBytes;
      }
    } catch (e) {
      debugPrint('NeuralTtsService: Google synthesis unavailable: $e');
    }
    return null;
  }
}
