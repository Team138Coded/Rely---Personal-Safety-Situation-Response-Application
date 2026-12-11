import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:relyapp/services/history_service.dart';
import 'package:relyapp/utils/env_utils.dart';
import 'package:relyapp/utils/validators.dart';

enum UncertaintyFormat { call, message, reminder }

/// Language used for the generated caller script / message content.
enum CallScriptLanguage { english, urdu }

extension CallScriptLanguageDetails on CallScriptLanguage {
  String get label => switch (this) {
    CallScriptLanguage.english => 'English',
    CallScriptLanguage.urdu => 'اردو',
  };

  String get locale => switch (this) {
    CallScriptLanguage.english => 'en-US',
    CallScriptLanguage.urdu => 'ur-PK',
  };
}

/// Voice gender for the synthesized caller. `auto` infers it from the persona.
enum CallerVoice { auto, male, female }

extension CallerVoiceDetails on CallerVoice {
  String get wire => switch (this) {
    CallerVoice.auto => 'auto',
    CallerVoice.male => 'male',
    CallerVoice.female => 'female',
  };

  String get label => switch (this) {
    CallerVoice.auto => 'Auto',
    CallerVoice.male => 'Male',
    CallerVoice.female => 'Female',
  };
}

/// Persona-based gender inference so "Abu" never gets a female voice.
class CallerVoiceResolver {
  const CallerVoiceResolver._();

  static const _maleKeywords = [
    'abu',
    'abbu',
    'baba',
    'bhai',
    'bhaiya',
    'driver',
    'sir',
    'chacha',
    'nana',
    'dada',
    'ahmed',
    'hassan',
    'usman',
    'bilal',
    'office',
    'guard',
  ];

  static const _femaleKeywords = [
    'ammi',
    'ammee',
    'mama',
    'mami',
    'aapi',
    'api',
    'baji',
    'baji',
    'sister',
    'khala',
    'nani',
    'dadi',
    'zara',
    'ayesha',
    'fatima',
    'sana',
  ];

  static CallerVoice fromName(String name) {
    final lower = name.toLowerCase();
    if (_femaleKeywords.any(lower.contains)) return CallerVoice.female;
    if (_maleKeywords.any(lower.contains)) return CallerVoice.male;
    return CallerVoice.male;
  }

  static CallerVoice parse(String wire) {
    return switch (wire.toLowerCase()) {
      'male' => CallerVoice.male,
      'female' => CallerVoice.female,
      _ => CallerVoice.auto,
    };
  }

  static CallerVoice resolve(String requested, String callerName) {
    final parsed = parse(requested);
    if (parsed != CallerVoice.auto) return parsed;
    return fromName(callerName);
  }
}

class UncertaintyResponse {
  const UncertaintyResponse({
    required this.situation,
    required this.format,
    required this.callerOrSender,
    required this.phoneOrSubtitle,
    required this.headline,
    required this.scriptLines,
    required this.isFromAi,
    this.language = CallScriptLanguage.english,
    this.voiceGender = 'auto',
    this.persona = '',
  });

  final String situation;
  final UncertaintyFormat format;
  final String callerOrSender;
  final String phoneOrSubtitle;
  final String headline;
  final List<String> scriptLines;
  final bool isFromAi;
  final CallScriptLanguage language;
  final String voiceGender;

  /// The explicit persona chosen by the user (`Ammi`, `Abu`, `Bhai`, `Aapi`).
  /// Falls back to [callerOrSender] when empty.
  final String persona;

  /// Persona used for prompts and fallback replies.
  String get activePersona =>
      persona.trim().isNotEmpty ? persona.trim() : callerOrSender;
}

class _CallerProfile {
  const _CallerProfile({
    required this.name,
    required this.phone,
    required this.headline,
  });

  final String name;
  final String phone;
  final String headline;
}

/// Pre-written fallback responses for Uncertainty Mode (used if Gemini fails or times out).
class FallbackResponses {
  static const Map<String, _CallerProfile> _profiles = {
    'meeting': _CallerProfile(
      name: 'Ammi',
      phone: 'Mobile • +92 300 5129044',
      headline: 'Urgent call from home',
    ),
    'unwanted conversation': _CallerProfile(
      name: 'Bhai',
      phone: 'Mobile • +92 321 8841209',
      headline: 'Waiting outside for you',
    ),
    'family gathering': _CallerProfile(
      name: 'Abu',
      phone: 'Mobile • +92 333 4901122',
      headline: 'Family is waiting outside',
    ),
    'unwanted visitor': _CallerProfile(
      name: 'Home',
      phone: 'Mobile • +92 300 8841221',
      headline: 'Someone is at the gate',
    ),
    'custom': _CallerProfile(
      name: 'Home',
      phone: 'Mobile • +92 345 7729013',
      headline: 'Need you back home',
    ),
  };

  static const Map<String, List<String>> _englishCallScripts = {
    'meeting': [
      'Hey beta, it\'s {name}. Where are you? Can you talk for a minute?',
      'The gate lock is stuck and the keys are inside.',
      'Come home quickly, I\'m waiting at the gate.',
    ],
    'unwanted conversation': [
      '{name} here. I\'m outside your building. Kahan ho tum?',
      'Ten minutes ho gaye, the guard is asking me to move the car.',
      'Come down now, I can\'t park here much longer.',
    ],
    'family gathering': [
      'Beta, {name} here. Everyone is waiting outside the hall.',
      'The family has arrived and everyone is asking where you are.',
      'Come out quickly, otherwise we\'ll start without you.',
    ],
    'unwanted visitor': [
      'Hello, it\'s {name}. There\'s a delivery rider at the main gate.',
      'He says the parcel needs your signature in person.',
      'Come down and collect it, I\'m not opening the gate.',
    ],
    'custom': [
      'Hey, it\'s {name}. Something came up at the apartment.',
      'The water pipe is leaking and I need a hand right now.',
      'Can you head back soon? I\'m trying to stop the water.',
    ],
  };

  static const Map<String, List<String>> _urduCallScripts = {
    'meeting': [
      'ہیلو بیٹا؟ یہ {name} ہوں۔ کدھر ہو تم؟ ذرا جلدی گھر آ جاؤ۔',
      'گیٹ کا تالا پھنس گیا ہے، چابیاں اندر رہ گئی ہیں۔',
      'جلدی آ جاؤ بیٹا، میں گیٹ پر ہوں۔',
    ],
    'unwanted conversation': [
      'یہ {name} ہوں، میں تمہاری بلڈنگ کے باہر ہوں۔ تم کہاں ہو؟',
      'دس منٹ ہو گئے، گارڈ گاڑی ہٹانے کو کہہ رہا ہے۔',
      'ابھی نیچے آ جاؤ، زیادہ دیر نہیں رک سکتا۔',
    ],
    'family gathering': [
      'بیٹا، یہ {name} ہوں۔ سب ہال کے باہر تمہارا انتظار کر رہے ہیں۔',
      'فیملی آ گئی ہے، سب پوچھ رہے ہیں تم کہاں ہو۔',
      'جلدی باہر آ جاؤ، ورنہ ہم شروع کر دیں گے۔',
    ],
    'unwanted visitor': [
      'ہیلو، یہ {name} ہوں۔ مین گیٹ پر ایک ڈیلیوری رائیڈر ہے۔',
      'کہہ رہا ہے پارسل پر خود دستخط چاہیے۔',
      'نیچے آ کر پارسل لے لو، گیٹ بند ہے۔',
    ],
    'custom': [
      'ہیلو، یہ {name} ہوں۔ اپارٹمنٹ میں ذرا مسئلہ ہو گیا ہے۔',
      'پانی کی پائپ لیک ہو رہی ہے، جلد آؤ۔',
      'واپس آنے میں کتنی دیر لگے گی؟',
    ],
  };

  static UncertaintyResponse getFallback({
    required String situation,
    required UncertaintyFormat format,
    String customText = '',
    CallScriptLanguage language = CallScriptLanguage.english,
    String voiceGender = 'auto',
    String persona = '',
  }) {
    final key = situation.trim().toLowerCase();
    final profile = _profiles[key] ?? _profiles['custom']!;
    final safeKey = _profiles.containsKey(key) ? key : 'custom';
    final context = customText.trim();
    final selectedPersona = persona.trim();
    final resolvedName = selectedPersona.isNotEmpty
        ? selectedPersona
        : profile.name;
    final gender = CallerVoiceResolver.resolve(voiceGender, resolvedName);

    switch (format) {
      case UncertaintyFormat.call:
        final scripts = language == CallScriptLanguage.urdu
            ? _urduCallScripts
            : _englishCallScripts;
        final lines = _personalize(
          List<String>.from(scripts[safeKey] ?? scripts['custom']!),
          resolvedName,
        );
        if (context.isNotEmpty) {
          lines.add(
            language == CallScriptLanguage.urdu
                ? 'صورتحال یہ ہے: $context'
                : 'The situation is: $context',
          );
        }
        return UncertaintyResponse(
          situation: situation,
          format: UncertaintyFormat.call,
          callerOrSender: resolvedName,
          phoneOrSubtitle: profile.phone,
          headline: profile.headline,
          scriptLines: lines,
          isFromAi: false,
          language: language,
          voiceGender: gender.wire,
          persona: selectedPersona,
        );
      case UncertaintyFormat.message:
        return UncertaintyResponse(
          situation: situation,
          format: UncertaintyFormat.message,
          callerOrSender: resolvedName,
          phoneOrSubtitle: 'SMS • Just now',
          headline: profile.headline,
          scriptLines: language == CallScriptLanguage.urdu
              ? [
                  'السلام علیکم، اچانک ایک ضروری کام آ گیا ہے۔ براہ کرم باہر آ کر مجھ سے مل لیں۔',
                  if (context.isNotEmpty) 'صورتحال: $context' else 'میں مین گیٹ کے قریب انتظار کر رہا ہوں، آتے ہی مجھے بتا دیں۔',
                ]
              : [
                  if (context.isNotEmpty) 'Context: $context' else 'Hey, something urgent came up. Please step out and call me as soon as you see this.',
                  'I am waiting outside near the main entrance — let me know when you are coming.',
                ],
          isFromAi: false,
          language: language,
          voiceGender: gender.wire,
          persona: selectedPersona,
        );
      case UncertaintyFormat.reminder:
        return UncertaintyResponse(
          situation: situation,
          format: UncertaintyFormat.reminder,
          callerOrSender: language == CallScriptLanguage.urdu
              ? 'کیلنڈر الرٹ'
              : 'Calendar Alert',
          phoneOrSubtitle: language == CallScriptLanguage.urdu
              ? 'اہم یاد دہانی • ابھی'
              : 'Priority Reminder • Now',
          headline: language == CallScriptLanguage.urdu
              ? 'شیڈول شدہ ملاقات کا وقت آ گیا ہے'
              : 'Scheduled Call / Appointment Due',
          scriptLines: language == CallScriptLanguage.urdu
              ? [
                  'پانچ منٹ میں آپ کی لازمی چیک اِن میٹنگ شروع ہو رہی ہے۔',
                  if (context.isNotEmpty) 'نوٹ: $context' else 'مقام: مین بلاک یا آن لائن ویڈیو کال — بروقت پہنچنے کے لیے ابھی نکلیں۔',
                ]
              : [
                  'You have a mandatory check-in appointment starting in 5 minutes.',
                  if (context.isNotEmpty) 'Note: $context' else 'Location: Main Block / Online Video Call — leave now to arrive on time.',
                ],
          isFromAi: false,
          language: language,
          voiceGender: gender.wire,
          persona: selectedPersona,
        );
    }
  }
  /// Substitutes the selected caller's real name into a script template.
  ///
  /// Every bundled script uses `{name}` instead of a fixed person, so an
  /// "Ammi" caller can never speak a different caller's line.
  static List<String> _personalize(List<String> lines, String resolvedName) {
    final name = resolvedName.trim();
    return lines
        .map((line) => line.replaceAll('{name}', name).trim())
        .where((line) => line.isNotEmpty)
        .toList();
  }
}

/// Generates realistic Uncertainty Mode exit responses via Gemini API,
/// with automatic pre-written fallback if offline, missing key, or timed out.
class ResponseService {
  ResponseService({http.Client? httpClient, HistoryService? historyService})
    : _httpClient = httpClient ?? http.Client(),
      _historyService = historyService ?? HistoryService();

  final http.Client _httpClient;
  final HistoryService _historyService;

  /// Gemini models tried in order, matching the live 1-on-1 call chain: the
  /// `latest` alias first, then the lightweight and stable fallbacks used when
  /// a model returns any non-200 (retired alias, quota, bad request, or auth).
  /// Every failure logs its exact HTTP status/body to the debug console so
  /// key/quota problems are never silent.
  static const List<String> _geminiModels = [
    'gemini-flash-latest',
    'gemini-2.5-flash-lite',
    'gemini-2.5-flash',
  ];

  Future<UncertaintyResponse> generateResponse({
    required String situation,
    String customText = '',
    UncertaintyFormat format = UncertaintyFormat.call,
    CallScriptLanguage language = CallScriptLanguage.english,
    String voiceGender = 'auto',
    String persona = '',
  }) async {
    final sanitizedCustom = customText.trim();
    if (sanitizedCustom.isNotEmpty &&
        AppValidators.containsPromptInjection(sanitizedCustom)) {
      throw Exception('Invalid input detected. Please rephrase your context.');
    }

    UncertaintyResponse result = FallbackResponses.getFallback(
      situation: situation,
      format: format,
      customText: sanitizedCustom,
      language: language,
      voiceGender: voiceGender,
      persona: persona,
    );

    final apiKey = Env.geminiApiKey;
    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final aiResult = await _fetchFromGemini(
          apiKey: apiKey,
          situation: situation,
          customText: sanitizedCustom,
          format: format,
          language: language,
          voiceGender: voiceGender,
          persona: persona,
        );
        if (aiResult != null) {
          result = aiResult;
        }
      } catch (_) {
        // Fall back silently to pre-written realistic response per NFR 2.
      }
    }

    await _historyService.recordLocal(
      category: 'uncertainty',
      title: '${result.format.name.toUpperCase()}: ${result.situation}',
      subtitle: '${result.callerOrSender} — ${result.headline}',
      status: result.isFromAi ? 'ai_generated' : 'fallback',
    );

    return result;
  }

  /// Generates the caller's next short spoken turn in the live two-way call.
  ///
  /// [history] is chronological and alternates between `caller` and `user`
  /// entries. The reply stays in character, in the scenario language, and is
  /// deliberately one or two sentences so the subtitle can stay in sync.
  Future<String?> generateConversationReply({
    required UncertaintyResponse scenario,
    required String userTranscript,
    required List<Map<String, String>> history,
  }) async {
    final transcript = userTranscript.trim();
    if (transcript.isEmpty) return null;

    if (AppValidators.containsPromptInjection(transcript)) {
      return _contextualFallback(
        scenario: scenario,
        history: history,
      );
    }

    final persona = scenario.activePersona;
    final relationship = _relationshipFor(persona);
    final languageLabel = scenario.language == CallScriptLanguage.urdu
        ? 'Urdu'
        : 'English';
    final opening = scenario.scriptLines
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join('\n');

    final systemInstruction =
        '''
You are $persona ($relationship) texting/talking to your family member who is in an uncomfortable social situation and needs a believable excuse to leave. Reply naturally in 1-2 short conversational sentences in $languageLabel. Directly answer what they just said—never repeat canned phrases.
Situation / reason for the call: ${scenario.situation}
${scenario.headline}

Your opening lines in this call were:
$opening

Rules:
- Always reply directly to what the USER just said, as $persona.
- Always identify yourself as $persona if a name is used; never say another name.
- 1 or 2 very short spoken sentences, like a real phone call.
- Natural fillers are welcome ("hmm", "acha", "yaar", "bas", "theek hai").
- Never narrate, never use quotation marks, emojis, or stage directions.
- Keep the safety excuse believable and consistent.
- If the user says they are coming or ending the call, acknowledge it briefly.
- Never repeat your previous line; every reply must react to the newest user turn.

Respond ONLY with valid JSON: {"reply": "your spoken reply"}
''';

    final reply = await _requestConversationReply(
      apiKey: Env.geminiApiKey,
      systemInstruction: systemInstruction,
      history: history,
      userMessage: transcript,
      maxOutputTokens: 160,
    );
    if (reply != null && reply.isNotEmpty) {
      return _enforcePersonaName(reply, persona);
    }

    return _contextualFallback(
      scenario: scenario,
      history: history,
    );
  }

  /// Context-aware local reply used whenever Gemini is unavailable (offline,
  /// missing key, quota/429, or a safety-filtered prompt). It reads the newest
  /// user turn so the caller still answers the actual question, in the selected
  /// persona's voice, instead of replaying a static line.
  String _contextualFallback({
    required UncertaintyResponse scenario,
    required List<Map<String, String>> history,
  }) {
    final persona = scenario.activePersona;
    final isUrdu = scenario.language == CallScriptLanguage.urdu;
    final gender = CallerVoiceResolver.resolve(
      scenario.voiceGender,
      persona,
    );
    final isFemale = gender == CallerVoice.female;

    // The newest thing the user said drives the reply.
    var latest = '';
    for (final entry in history.reversed) {
      if (entry['role'] == 'user') {
        latest = (entry['text'] ?? '').toLowerCase().trim();
        break;
      }
    }

    bool said(String needle) {
      final lower = needle.toLowerCase().trim();
      if (lower.isEmpty) return false;
      final isSingleAsciiWord = RegExp(r'^[a-z]+$').hasMatch(lower);
      if (isSingleAsciiWord) {
        final pattern = RegExp('(?<![a-z])${RegExp.escape(lower)}(?![a-z])');
        return pattern.hasMatch(latest);
      }
      return latest.contains(lower);
    }

    // "Where are you?" → give a concrete, believable location.
    if (said('where') ||
        said('kahan') ||
        said('kidhar') ||
        said('kaha') ||
        said('location') ||
        said('gate') ||
        said('کہاں') ||
        said('کدھر')) {
      const englishFemale =
          'Main gate ke bahar khari hoon, white car ke paas. Jaldi aa jao.';
      const englishMale =
          'Main gate ke bahar khara hoon, white car ke paas. Jaldi aa jao.';
      const urduFemale =
          'میں مین گیٹ کے باہر کھڑی ہوں، سفید گاڑی کے پاس۔ جلدی آ جاؤ۔';
      const urduMale =
          'میں مین گیٹ کے باہر کھڑا ہوں، سفید گاڑی کے پاس۔ جلدی آ جاؤ۔';
      return isUrdu
          ? (isFemale ? urduFemale : urduMale)
          : (isFemale ? englishFemale : englishMale);
    }

    // "I can't come right now." → reassure but keep the reason urgent.
    if (said("can't come") ||
        said('cannot come') ||
        said('cant come') ||
        said('not now') ||
        said('busy') ||
        said('later') ||
        said('abhi nahi') ||
        said('nahi aa') ||
        said('نہیں آ') ||
        said('مصروف') ||
        said('ابھی نہیں')) {
      return isUrdu
          ? 'ٹھیک ہے، بس 2 منٹ کے لیے باہر آ جاؤ، ضروری بات ہے۔'
          : 'Theek hai, bas 2 minute ke liye bahar aa jao, zaroori baat hai.';
    }

    // "I'm coming." → acknowledge and keep the urgency.
    if (said('coming') ||
        said('on my way') ||
        said('aa rah') ||
        said('a raha') ||
        said('a rahi') ||
        said('آ رہا') ||
        said('آ رہی') ||
        said('پہنچ')) {
      return isUrdu
          ? 'ٹھیک ہے، میں یہیں ہوں۔ جلدی آ جاؤ۔'
          : 'Theek hai, main yahin hoon. Jaldi aa jao.';
    }

    // "Who is this?" → identify as the selected persona.
    if (said('who is') ||
        said('who are') ||
        said('kaun') ||
        said('kon') ||
        said('کون')) {
      return isUrdu
          ? 'میں $persona ہوں، جلدی بات کرو۔'
          : 'Main $persona hoon, jaldi baat karo.';
    }

    // "Why? / What happened?" → give a consistent reason.
    if (said('why') ||
        said('what happen') ||
        said('what happened') ||
        said('kya hua') ||
        said('kyun') ||
        said('kyu') ||
        said('کیوں') ||
        said('کیا ہوا')) {
      if (isUrdu) {
        return 'بس ایک ضروری کام آ گیا ہے، جلدی آ جاؤ۔';
      }
      final reason = scenario.headline.trim().isEmpty
          ? 'ek zaroori kaam aa gaya hai'
          : scenario.headline.trim();
      return 'Bas $reason. Jaldi aa jao.';
    }

    // Short acknowledgements.
    if (said('okay') ||
        said('ok') ||
        said('theek') ||
        said('thik') ||
        said('fine') ||
        said('ٹھیک') ||
        said('اچھا')) {
      return isUrdu ? 'ہاں بیٹا، جلدی آ جاؤ۔' : 'Haan beta, jaldi aa jao.';
    }

    // No keyword matched: advance through the scenario script without
    // repeating the line the caller just said.
    final lines = scenario.scriptLines
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isNotEmpty) {
      final userTurns = history.where((entry) => entry['role'] == 'user').length;
      final index = (userTurns - 1).clamp(0, lines.length - 1).toInt();
      final candidate = lines[index];
      String? previous;
      for (final entry in history.reversed) {
        if (entry['role'] != 'user') {
          previous = (entry['text'] ?? '').trim();
          break;
        }
      }
      if (candidate != previous) return candidate;
      if (lines.length > 1) return lines[(index + 1) % lines.length];
      return candidate;
    }

    if (isUrdu) {
      return 'ہاں بیٹا، سن رہا ہوں۔ تم بتاؤ، کہاں ہو؟';
    }
    return 'Haan beta, sun raha hoon. Tum batao, kahan ho?';
  }

  /// Sends a real multi-turn conversation to Gemini.
  ///
  /// [history] becomes the `contents` array (`user` / `model` turns) and the
  /// persona/language briefing becomes `systemInstruction`, so every user
  /// reply gets a fresh contextual answer instead of a cached one-liner.
  Future<String?> _requestConversationReply({
    required String? apiKey,
    required String systemInstruction,
    required List<Map<String, String>> history,
    required String userMessage,
    required int maxOutputTokens,
  }) async {
    if (apiKey == null || apiKey.isEmpty) {
      debugPrint('GEMINI_ERROR: status=0 body=missing GEMINI_API_KEY');
      return null;
    }

    final contents = _buildConversationContents(history, userMessage);
    if (contents.isEmpty) return null;

    for (final model in _geminiModels) {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
      );
      try {
        final response = await _httpClient
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'systemInstruction': {
                  'parts': [
                    {'text': systemInstruction},
                  ],
                },
                'contents': contents,
                'generationConfig': {
                  'temperature': 0.95,
                  'maxOutputTokens': maxOutputTokens,
                },
              }),
            )
            .timeout(const Duration(seconds: 12));

        if (response.statusCode != 200) {
          // Any non-200 (bad request, retired alias, quota, auth) retries the
          // next model and logs the exact failure body for diagnosis.
          debugPrint(
            'GEMINI_ERROR: status=${response.statusCode} body=${response.body}',
          );
          continue;
        }

        final parsed = _parseReplyText(_extractGeminiText(response.body));
        if (parsed != null && parsed.isNotEmpty) {
          return parsed;
        }
      } catch (e) {
        // Network error or malformed response: try the next model.
        debugPrint('GEMINI_ERROR: status=0 body=$e');
      }
    }
    return null;
  }

  /// Converts the visible thread into alternating Gemini turns.
  ///
  /// The opening scripted lines live in the system instruction, so a thread
  /// that starts with the persona is trimmed until the first user turn.
  static List<Map<String, dynamic>> _buildConversationContents(
    List<Map<String, String>> history,
    String userMessage,
  ) {
    final contents = <Map<String, dynamic>>[];

    void addTurn(String role, String text) {
      final value = text.trim();
      if (value.isEmpty) return;
      // Gemini multi-turn requests must start with a user turn.
      if (contents.isEmpty && role == 'model') return;
      if (contents.isNotEmpty && contents.last['role'] == role) {
        final parts = contents.last['parts'] as List<Map<String, String>>;
        final previous = parts.first['text'] ?? '';
        parts[0] = {'text': '$previous\n$value'};
        return;
      }
      contents.add({
        'role': role,
        'parts': [
          {'text': value},
        ],
      });
    }

    for (final entry in history) {
      addTurn(entry['role'] == 'user' ? 'user' : 'model', entry['text'] ?? '');
    }

    final last = history.isEmpty ? null : history.last;
    final alreadyIncluded =
        last != null &&
        last['role'] == 'user' &&
        (last['text'] ?? '').trim() == userMessage.trim();
    if (!alreadyIncluded) addTurn('user', userMessage);

    if (contents.isEmpty) {
      addTurn('user', userMessage.isEmpty ? 'Hello?' : userMessage);
    } else if (contents.last['role'] == 'model') {
      addTurn('user', '...');
    }
    return contents;
  }

  static String _extractGeminiText(String body) {
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) return '';
    final content = candidates.first['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>?;
    if (parts == null || parts.isEmpty) return '';
    return (parts.first['text'] ?? '').toString().trim();
  }

  static String? _parseReplyText(String raw) {
    if (raw.trim().isEmpty) return null;
    final cleaned = raw
        .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
        .replaceAll(RegExp(r'```$', multiLine: true), '')
        .trim();
    if (cleaned.isEmpty) return null;
    try {
      final parsed = jsonDecode(cleaned);
      if (parsed is Map<String, dynamic>) {
        for (final key in const ['reply', 'message', 'text']) {
          final value = _cleanScriptLine((parsed[key] ?? '').toString());
          if (value.isNotEmpty) return value;
        }
      }
    } catch (_) {
      // A truncated JSON object is not a usable reply.
      if (cleaned.startsWith('{') || cleaned.startsWith('[')) return null;
      final reply = _cleanScriptLine(cleaned);
      if (reply.isNotEmpty) return reply;
    }
    return null;
  }

  /// Generates the sender's next SMS reply in the interactive message thread.
  ///
  /// [history] contains the whole visible thread in chronological order, with
  /// `role` set to `caller` (incoming) or `user` (outgoing).
  Future<String?> generateSmsReply({
    required UncertaintyResponse scenario,
    required String userMessage,
    required List<Map<String, String>> history,
    String contactName = '',
  }) async {
    final message = userMessage.trim();
    if (message.isEmpty) return null;

    // Prompt-injection attempts are never sent to Gemini. Still answer with a
    // safe in-character fallback so the chat never shows a dead connection.
    if (AppValidators.containsPromptInjection(message)) {
      return _contextualFallback(scenario: scenario, history: history);
    }

    final persona = contactName.trim().isNotEmpty
        ? contactName.trim()
        : scenario.activePersona;
    final languageLabel = scenario.language == CallScriptLanguage.urdu
        ? 'everyday spoken Pakistani Urdu in Urdu (Arabic) script'
        : 'casual Pakistani English with Roman Urdu words allowed';
    final opening = scenario.scriptLines
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join('\n');

    final systemInstruction =
        '''
You are $persona, the sender in a realistic 1-on-1 SMS conversation for a personal safety app.
Selected contact name: $persona
Sender persona: $persona
Situation / reason: ${scenario.situation}
${scenario.headline}
Language: $languageLabel

The messages you already sent were:
$opening

Rules:
- Always reply directly to my newest message, as $persona.
- Always identify yourself as $persona if a name is used; never say another name.
- 1 or 2 short casual text messages.
- Match the persona and keep the safety excuse consistent.
- Everyday texting tone, no quotation marks, no emojis, no narration.
- If I say I am on my way or ending the chat, acknowledge briefly.
- Never repeat your previous message; react to what I just said.

Respond ONLY with valid JSON: {"reply": "your SMS reply"}
''';

    final reply = await _requestConversationReply(
      apiKey: Env.geminiApiKey,
      systemInstruction: systemInstruction,
      history: history,
      userMessage: message,
      maxOutputTokens: 160,
    );
    final safeReply = (reply ?? '').trim();
    if (safeReply.isEmpty) {
      // Offline, missing key, quota hit, or an empty Gemini candidate: keep the
      // 1-on-1 conversation alive with a context-aware local reply. The UI text
      // stays clean; the exact API failure is only sent to the debug console.
      return _contextualFallback(
        scenario: scenario,
        history: history,
      );
    }
    return _enforcePersonaName(safeReply, persona);
  }

  /// Exposes the context-aware local reply so screens can keep a conversation
  /// alive even if a network reply unexpectedly comes back empty.
  String localFallbackReply({
    required UncertaintyResponse scenario,
    required List<Map<String, String>> history,
  }) {
    return _contextualFallback(scenario: scenario, history: history);
  }

  Future<UncertaintyResponse?> _fetchFromGemini({
    required String apiKey,
    required String situation,
    required String customText,
    required UncertaintyFormat format,
    required CallScriptLanguage language,
    required String voiceGender,
    required String persona,
  }) async {
    final selectedPersona = persona.trim();

    final formatLabel = switch (format) {
      UncertaintyFormat.call => 'incoming phone call',
      UncertaintyFormat.message => 'urgent SMS text message',
      UncertaintyFormat.reminder => 'calendar reminder notification',
    };

    final languageLabel = language == CallScriptLanguage.urdu
        ? 'everyday spoken Pakistani Urdu, written in Urdu (Arabic) script'
        : 'natural, casual Pakistani English';

    final voiceHint = switch (CallerVoiceResolver.parse(voiceGender)) {
      CallerVoice.male => 'The caller is male — use a male persona/name.',
      CallerVoice.female => 'The caller is female — use a female persona/name.',
      CallerVoice.auto => 'Choose a persona whose gender is obvious from the name (Ammi = female, Abu = male).',
    };

    final personaGender = CallerVoiceResolver.resolve(
      voiceGender,
      selectedPersona,
    );
    final personaGenderLabel = personaGender == CallerVoice.female
        ? 'female'
        : 'male';

    final formatInstructions = switch (format) {
      UncertaintyFormat.call =>
        'scriptLines must contain only the caller\'s spoken words as 2–4 very short turns '
            '(1–2 sentences each), exactly like a real phone call. '
            'Use natural fillers and pauses such as "hmm", "acha", "yaar", "bas", "..." where they fit. '
            'Never write a formal announcement, speech, monologue, or textbook sentence. '
            'Never include the user\'s replies, stage directions, quotation marks, or emojis. '
            'The caller must sound like a close family member or friend calling for a believable reason.',
      UncertaintyFormat.message =>
        'scriptLines must contain the sender\'s SMS messages as 2–3 short, casual chat bubbles. '
            'Use everyday texting tone (not formal). Do not add quotation marks or emojis.',
      UncertaintyFormat.reminder =>
        'scriptLines must contain 1–2 short reminder lines with a clear reason and urgency. '
            'Do not add quotation marks or emojis.',
    };

    final phoneInstruction = switch (format) {
      UncertaintyFormat.call => 'phoneOrSubtitle must be "Mobile • +92 3XX XXXXXXX" using a realistic Pakistani mobile number.',
      UncertaintyFormat.message => 'phoneOrSubtitle must be "SMS • Just now".',
      UncertaintyFormat.reminder => 'phoneOrSubtitle must be "Reminder • Now".',
    };

    final urduStyleRule = language == CallScriptLanguage.urdu
        ? '''
- Urdu style: write exactly how a Pakistani family member actually talks on the phone, not literary Urdu.
  Good example: "ہیلو؟ کدھر رہ گئے ہو، جلدی گھر آ جاؤ، سب انتظار کر رہے ہیں۔"
  Bad example: "براہ کرم فوری طور پر گھر تشریف لائیں، ہم آپ کے منتظر ہیں۔"
  Prefer words like: ہاں، ارے، او، بس، تو، ذرا، ابھی، جلد، ٹھیک ہے. Use commas and "..." for natural pauses.'''
        : '''
- English style: casual Pakistani English text-speak, e.g. "Hey, kahan ho? Jaldi ghar ajao, sab wait kar rahe hain."
  Avoid formal phrases like "Please kindly proceed" or long monologues.''';

    final personaInstruction = selectedPersona.isNotEmpty
        ? 'The caller/sender persona must be "$selectedPersona" '
              '($personaGenderLabel). Use exactly this name in every line '
              'and never substitute another name.'
        : 'Use a realistic close-contact identity such as Ammi, Abu, Bhai, '
              'Aapi, Home, Khala, or Office.';

    final nameRule = selectedPersona.isNotEmpty
        ? 'Whenever a name is spoken or signed, it must be exactly '
              '"$selectedPersona" — never another name.'
        : 'Pick one realistic name and keep it identical across every line.';

    final prompt =
        '''
You write believable, calm exit scripts for a personal safety app so the user can leave an uncomfortable situation naturally.
Situation: $situation
Format: $formatLabel
Language: $languageLabel
Optional user context: ${customText.isEmpty ? 'None' : customText}

Requirements:
- $personaInstruction
- $nameRule
- $voiceHint
- Keep every line short, spoken, and safe for text-to-speech.
$urduStyleRule
- $formatInstructions
- $phoneInstruction
- headline must be a short, realistic 4–8 word reason.
- Return only the JSON object, with no markdown fences or commentary.

Respond ONLY with valid JSON matching this exact schema:
{
  "callerOrSender": "Realistic name or label",
  "phoneOrSubtitle": "Subtitle as instructed above",
  "headline": "Short realistic reason",
  "scriptLines": ["Line 1", "Line 2", "Line 3"]
}
''';

    String? rawText;
    for (final model in _geminiModels) {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
      );
      try {
        final response = await _httpClient
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'role': 'user',
                    'parts': [
                      {'text': prompt},
                    ],
                  },
                ],
                'generationConfig': {
                  'temperature': 0.8,
                  'maxOutputTokens': 360,
                },
              }),
            )
            .timeout(const Duration(seconds: 12));

        if (response.statusCode != 200) {
          // Try the stable fallback model on any failure and log the exact
          // response so key/quota/model problems are never silent.
          debugPrint(
            'GEMINI_ERROR: status=${response.statusCode} body=${response.body}',
          );
          continue;
        }
        rawText = _extractGeminiText(response.body);
        if (rawText.trim().isNotEmpty) break;
      } catch (e) {
        // Try the next model.
        debugPrint('GEMINI_ERROR: status=0 body=$e');
      }
    }

    if (rawText == null || rawText.trim().isEmpty) return null;

    final cleanText = rawText
        .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
        .replaceAll(RegExp(r'```$', multiLine: true), '')
        .trim();

    final parsed = jsonDecode(cleanText);
    if (parsed is! Map<String, dynamic>) return null;

    final linesRaw = parsed['scriptLines'];
    final lines = linesRaw is List
        ? linesRaw
              .map((e) => _cleanScriptLine(e.toString()))
              .where((s) => s.isNotEmpty)
              .map((line) => _enforcePersonaName(line, selectedPersona))
              .toList()
        : <String>[];
    if (lines.isEmpty) return null;

    final fallback = FallbackResponses.getFallback(
      situation: situation,
      format: format,
      customText: customText,
      language: language,
      voiceGender: voiceGender,
      persona: selectedPersona,
    );

    final rawPhone = (parsed['phoneOrSubtitle'] ?? fallback.phoneOrSubtitle)
        .toString()
        .trim();
    final aiName = (parsed['callerOrSender'] ?? fallback.callerOrSender)
        .toString()
        .trim();
    final callerName =
        selectedPersona.isNotEmpty && format != UncertaintyFormat.reminder
        ? selectedPersona
        : aiName;
    final resolvedGender = CallerVoiceResolver.resolve(voiceGender, callerName);

    return UncertaintyResponse(
      situation: situation,
      format: format,
      callerOrSender: callerName,
      phoneOrSubtitle: format == UncertaintyFormat.call
          ? _normalizeCallNumber(rawPhone)
          : rawPhone,
      headline: (parsed['headline'] ?? fallback.headline).toString().trim(),
      scriptLines: lines,
      isFromAi: true,
      language: language,
      voiceGender: resolvedGender.wire,
      persona: selectedPersona,
    );
  }

  /// Human-readable relationship used in the live-reply system instruction.
  static String _relationshipFor(String persona) {
    final lower = persona.toLowerCase();
    if (lower.contains('ammi') ||
        lower.contains('ammee') ||
        lower.contains('mama') ||
        lower.contains('mami')) {
      return 'mother';
    }
    if (lower.contains('abu') ||
        lower.contains('abbu') ||
        lower.contains('baba')) {
      return 'father';
    }
    if (lower.contains('bhai') || lower.contains('bhaiya')) return 'brother';
    if (lower.contains('aapi') ||
        lower.contains('api') ||
        lower.contains('baji')) {
      return 'sister';
    }
    if (lower.contains('khala')) return 'aunt';
    if (lower.contains('nani') || lower.contains('dadi')) return 'grandmother';
    if (lower.contains('nana') || lower.contains('dada')) return 'grandfather';
    return 'family member';
  }

  static String _cleanScriptLine(String raw) {
    var line = raw.trim();
    line = line.replaceAll(RegExp(r'''^[\s"“”‘’'`]+'''), '');
    line = line.replaceAll(RegExp(r'''[\s"“”‘’'`]+$'''), '');
    return line.trim();
  }

  /// Last line of defence against a model slipping in another caller name.
  /// Only replaces well-known persona labels, leaving ordinary text intact.
  static String _enforcePersonaName(String text, String persona) {
    final name = persona.trim();
    if (name.isEmpty || text.trim().isEmpty) return text;
    var result = text;
    for (final other in const ['Ammi', 'Abu', 'Bhai', 'Aapi', 'Khala']) {
      if (other.toLowerCase() == name.toLowerCase()) continue;
      result = result.replaceAll(
        RegExp(
          '(?<![A-Za-z])${RegExp.escape(other)}(?![A-Za-z])',
          caseSensitive: false,
        ),
        name,
      );
    }
    return result;
  }

  static String _normalizeCallNumber(String raw) {
    final match = RegExp(r'\+92[\d\s-]{7,}').firstMatch(raw);
    if (match == null) return 'Mobile • +92 300 5129044';
    return 'Mobile • ${match.group(0)!.trim()}';
  }
}
