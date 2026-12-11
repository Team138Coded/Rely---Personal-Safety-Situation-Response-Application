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
      'Hey, it\'s {name}. Where are you? Can you talk for a minute?',
      'The gate lock is stuck and the keys are inside.',
      'Come home quickly, I\'m waiting at the gate.',
    ],
    'unwanted conversation': [
      '{name} here. I\'m outside your building. Where are you?',
      'It has been ten minutes and the guard is asking me to move the car.',
      'Come down now, I can\'t park here much longer.',
    ],
    'family gathering': [
      'Hey, {name} here. Everyone is waiting outside the hall.',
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

  /// Replies already produced by the offline fallback in this session. This is
  /// what guarantees the local generator never repeats a message that was
  /// already spoken or texted in the current thread.
  final Set<String> _usedFallbackReplies = <String>{};

  /// Single fast model. A sequential 3-model loop made every failed request
  /// take 3 × timeout before the fallback appeared, which is exactly the 10–15s
  /// spinner this service now avoids.
  static const String _geminiModel = 'gemini-2.5-flash';

  /// Resolves the Gemini key from every supported source so a compile-time
  /// `--dart-define=GEMINI_API_KEY=...` is never missed, even when the bundled
  /// `.env` asset is unavailable (e.g. on Web).
  static String? _resolveApiKey() {
    const builtIn = String.fromEnvironment('GEMINI_API_KEY');
    final builtInKey = builtIn.trim();
    if (builtInKey.isNotEmpty) return builtInKey;
    final envKey = Env.geminiApiKey?.trim();
    if (envKey != null && envKey.isNotEmpty) return envKey;
    return null;
  }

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

    final apiKey = _resolveApiKey();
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
      return _contextualFallback(scenario: scenario, history: history);
    }

    final persona = scenario.activePersona;
    final relationship = _relationshipFor(persona);
    final isUrduScenario = scenario.language == CallScriptLanguage.urdu;
    final languageRule = isUrduScenario
        ? 'Reply ONLY in natural conversational Urdu / Roman Urdu.'
        : 'Reply ONLY in natural conversational English. '
              'NEVER use Urdu or Roman Urdu words.';
    final fillerRule = isUrduScenario
        ? 'Natural Urdu fillers are welcome ("hmm", "acha", "yaar", "bas", "theek hai").'
        : 'Natural English fillers are welcome ("hmm", "okay", "listen", "right").';
    final opening = scenario.scriptLines
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join('\n');

    final systemInstruction =
        '''
You are $persona ($relationship) texting/talking to your family member who is in an uncomfortable social situation and needs a believable excuse to leave. Directly answer what they just said—never repeat canned phrases.
Situation / reason for the call: ${scenario.situation}
${scenario.headline}

Your opening lines in this call were:
$opening

Rules:
- $languageRule
- Always reply directly to what the USER just said, as $persona.
- Always identify yourself as $persona if a name is used; never say another name.
- 1 or 2 very short spoken sentences, like a real phone call.
- $fillerRule
- Never narrate, never use quotation marks, emojis, or stage directions.
- Keep the safety excuse believable and consistent.
- If the user says they are coming or ending the call, acknowledge it briefly.
- Never repeat your previous line; every reply must react to the newest user turn.

Respond ONLY with valid JSON: {"reply": "your spoken reply"}
''';

    final reply = await _requestConversationReply(
      apiKey: _resolveApiKey(),
      systemInstruction: systemInstruction,
      history: history,
      userMessage: transcript,
      maxOutputTokens: 160,
    );
    if (reply != null && reply.isNotEmpty) {
      return _enforcePersonaName(reply, persona);
    }

    return _contextualFallback(scenario: scenario, history: history);
  }

  /// Context-aware local reply used whenever Gemini is unavailable (offline,
  /// missing key, quota/429, or a safety-filtered prompt). It reads the newest
  /// user turn so the caller still answers the actual question, in the selected
  /// persona's voice, instead of replaying a static line.
  ///
  /// Strict language separation is enforced here too: English mode only ever
  /// returns English strings, while Urdu mode returns Urdu. Every candidate is
  /// checked against the visible thread and the session's used-reply set so a
  /// fallback message is never repeated.
  String _contextualFallback({
    required UncertaintyResponse scenario,
    required List<Map<String, String>> history,
  }) {
    final persona = scenario.activePersona;
    final isUrdu = scenario.language == CallScriptLanguage.urdu;
    final gender = CallerVoiceResolver.resolve(scenario.voiceGender, persona);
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

    String select(List<String> pool) =>
        _pickUnusedFallback(pool, isUrdu: isUrdu, history: history);

    // "Which car / number?" → describe the car concretely.
    if (said('car') ||
        said('gaadi') ||
        said('gari') ||
        said('number') ||
        said('plate') ||
        said('گاڑی') ||
        said('نمبر')) {
      return select(_carReplies(isUrdu: isUrdu));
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
      return select(_whereReplies(isUrdu: isUrdu, isFemale: isFemale));
    }

    // "What time / when?" → give a believable timing.
    if (said('time') ||
        said('when') ||
        said('kab') ||
        said('kitna') ||
        said('kitni') ||
        said('وقت') ||
        said('کب') ||
        said('کتنی')) {
      return select(_timeReplies(isUrdu: isUrdu, isFemale: isFemale));
    }

    // "I can't come right now." → reassure but keep the reason urgent.
    if (said("can't come") ||
        said('cannot come') ||
        said('cant come') ||
        said('not coming') ||
        said('not now') ||
        said('busy') ||
        said('later') ||
        said('abhi nahi') ||
        said('nahi aa') ||
        said('نہیں آ') ||
        said('مصروف') ||
        said('ابھی نہیں')) {
      return select(_busyReplies(isUrdu: isUrdu, isFemale: isFemale));
    }

    // "I'm coming / okay." → acknowledge and keep the urgency.
    if (said('coming') ||
        said('on my way') ||
        said('aa rah') ||
        said('a raha') ||
        said('a rahi') ||
        said('آ رہا') ||
        said('آ رہی') ||
        said('پہنچ') ||
        said('okay') ||
        said('ok') ||
        said('theek') ||
        said('thik') ||
        said('fine') ||
        said('ٹھیک') ||
        said('اچھا')) {
      return select(_comingReplies(isUrdu: isUrdu, isFemale: isFemale));
    }

    // "Who is this?" → identify as the selected persona.
    if (said('who is') ||
        said('who are') ||
        said('kaun') ||
        said('kon') ||
        said('کون')) {
      return select(
        _whoReplies(isUrdu: isUrdu, isFemale: isFemale, persona: persona),
      );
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
      return select(_whyReplies(isUrdu: isUrdu, isFemale: isFemale));
    }

    // No keyword matched: advance through the scenario script without
    // repeating any line that was already spoken in this thread.
    final lines = scenario.scriptLines
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (lines.isNotEmpty) {
      final userTurns = history
          .where((entry) => entry['role'] == 'user')
          .length;
      final start = (userTurns - 1).clamp(0, lines.length - 1).toInt();
      final spoken = <String>{
        for (final entry in history)
          if (entry['role'] != 'user')
            (entry['text'] ?? '').trim().toLowerCase(),
      }..remove('');
      for (var offset = 0; offset < lines.length; offset++) {
        final candidate = lines[(start + offset) % lines.length];
        final key = candidate.toLowerCase();
        if (!_usedFallbackReplies.contains(key) && !spoken.contains(key)) {
          _usedFallbackReplies.add(key);
          return candidate;
        }
      }
    }

    return select(_genericReplies(isUrdu: isUrdu, isFemale: isFemale));
  }

  /// Returns the first reply in [pool] that has not already appeared in this
  /// session or in the visible thread. When every base variant is exhausted it
  /// builds a fresh natural combination so the same sentence is never repeated.
  String _pickUnusedFallback(
    List<String> pool, {
    required bool isUrdu,
    required List<Map<String, String>> history,
  }) {
    final spoken = <String>{
      for (final entry in history)
        if (entry['role'] != 'user') (entry['text'] ?? '').trim().toLowerCase(),
    }..remove('');

    bool available(String value) {
      final key = value.trim().toLowerCase();
      return key.isNotEmpty &&
          !_usedFallbackReplies.contains(key) &&
          !spoken.contains(key);
    }

    for (final candidate in pool) {
      if (available(candidate)) {
        _usedFallbackReplies.add(candidate.trim().toLowerCase());
        return candidate;
      }
    }

    final leads = isUrdu
        ? const ['سنو،', 'ارے،', 'دیکھو،', 'ٹھیک ہے،']
        : const ['Look,', 'Listen,', 'Okay,', 'Hey,'];
    final tails = isUrdu
        ? const [
            'ذرا جلدی آ جاؤ۔',
            'میں یہیں ہوں۔',
            'جتنی جلدی ہو سکے آ جاؤ۔',
            'ابھی آ جاؤ۔',
          ]
        : const [
            'Please hurry.',
            'I am right here.',
            'Come as soon as you can.',
            'Just come out now.',
          ];

    final base = pool.isEmpty ? '' : pool.first.trim();
    if (base.isNotEmpty) {
      for (final lead in leads) {
        for (final tail in tails) {
          final candidate = '$lead $base $tail';
          if (available(candidate)) {
            _usedFallbackReplies.add(candidate.toLowerCase());
            return candidate;
          }
        }
      }
    }
    return base;
  }

  List<String> _carReplies({required bool isUrdu}) {
    if (isUrdu) {
      return const [
        'سفید گاڑی گیٹ کے بالکل باہر کھڑی ہے۔ تمہیں دکھ جائے گی۔',
        'میں سفید گاڑی میں ہوں، مین گیٹ کے سامنے۔ جلدی آؤ۔',
        'گاڑی گیٹ سے آگے بائیں طرف ہے۔ سیدھے باہر آ جاؤ۔',
        'سفید گاڑی دیکھو، عمارت کے بالکل سامنے۔',
      ];
    }
    return const [
      'It is a white car parked right outside the gate. You cannot miss it.',
      'I am in the white car near the main entrance. Hurry up.',
      'The car is just past the gate on the left. Come straight out.',
      'Look for the white car right in front of the building.',
    ];
  }

  List<String> _whereReplies({required bool isUrdu, required bool isFemale}) {
    if (isUrdu) {
      return [
        isFemale
            ? 'میں مین گیٹ کے باہر کھڑی ہوں، سفید گاڑی کے پاس۔ جلدی آ جاؤ۔'
            : 'میں مین گیٹ کے باہر کھڑا ہوں، سفید گاڑی کے پاس۔ جلدی آ جاؤ۔',
        'میں مین گیٹ کے قریب ہوں، سیکیورٹی گارڈ کے پاس۔ تم آ جاؤ۔',
        'میں عمارت کے سامنے ہوں، گیٹ سے بالکل قریب۔',
        isFemale
            ? 'میں باہر کھڑی ہوں اور تمہارا انتظار کر رہی ہوں۔'
            : 'میں باہر کھڑا ہوں اور تمہارا انتظار کر رہا ہوں۔',
      ];
    }
    return const [
      'I am waiting outside the main gate, near the white car. Come quickly.',
      'I am right by the main entrance. Can you see me?',
      'I am parked just outside the gate, in the white car.',
      'I am standing near the security guard at the main gate.',
    ];
  }

  List<String> _timeReplies({required bool isUrdu, required bool isFemale}) {
    if (isUrdu) {
      return [
        'دس منٹ سے یہاں ہوں، ابھی آ جاؤ۔',
        isFemale
            ? 'بس دو منٹ کی بات ہے، زیادہ دیر نہیں رک سکتی۔'
            : 'بس دو منٹ کی بات ہے، زیادہ دیر نہیں رک سکتا۔',
        isFemale
            ? 'پانچ منٹ بعد میں جا رہی ہوں، جلدی کرو۔'
            : 'پانچ منٹ بعد میں جا رہا ہوں، جلدی کرو۔',
        isFemale
            ? 'ابھی آ جاؤ، میں انتظار کر رہی ہوں۔'
            : 'ابھی آ جاؤ، میں انتظار کر رہا ہوں۔',
      ];
    }
    return const [
      'I have been here about ten minutes. Please come now.',
      'Just a couple of minutes, but I cannot wait much longer.',
      'I am leaving in five minutes, so please hurry.',
      'Right now would be perfect. I am waiting for you.',
    ];
  }

  List<String> _busyReplies({required bool isUrdu, required bool isFemale}) {
    if (isUrdu) {
      return [
        isFemale
            ? 'سمجھ رہی ہوں، مگر بات ضروری ہے۔ صرف دو منٹ کے لیے باہر آ جاؤ۔'
            : 'سمجھ رہا ہوں، مگر بات ضروری ہے۔ صرف دو منٹ کے لیے باہر آ جاؤ۔',
        isFemale
            ? 'براہ کرم ایک لمحے کے لیے باہر آ جاؤ، یہ انتظار نہیں کر سکتی۔'
            : 'براہ کرم ایک لمحے کے لیے باہر آ جاؤ، یہ انتظار نہیں کر سکتا۔',
        'مجھے تمہاری ضرورت ہے، جلدی آ جاؤ۔',
        'صرف ایک منٹ کے لیے باہر آ جاؤ، پھر واپس چلے جانا۔',
      ];
    }
    return const [
      'I know, but this is important. Just two minutes, please.',
      'Please try to come out for a moment. It really cannot wait.',
      'I understand, but I need you here quickly. It is urgent.',
      'Just step out for a minute, then you can go back.',
    ];
  }

  List<String> _comingReplies({required bool isUrdu, required bool isFemale}) {
    if (isUrdu) {
      return [
        'ٹھیک ہے، میں یہیں ہوں۔ جلدی آ جاؤ۔',
        isFemale
            ? 'اچھا، میں انتظار کر رہی ہوں۔ جلدی کرو۔'
            : 'اچھا، میں انتظار کر رہا ہوں۔ جلدی کرو۔',
        'ٹھیک ہے، ایک منٹ میں ملو۔',
        'اچھا، زیادہ دیر نہ کرو۔',
      ];
    }
    return const [
      'Okay, I am right here. Come quickly.',
      'Good, I will wait for you. Hurry up.',
      'Alright, see you in a minute.',
      'Okay, do not take too long.',
    ];
  }

  List<String> _whoReplies({
    required bool isUrdu,
    required bool isFemale,
    required String persona,
  }) {
    if (isUrdu) {
      return [
        'میں $persona ہوں، جلدی باہر آ جاؤ۔',
        'یہ میں ہوں، $persona۔ ابھی آ جاؤ۔',
        isFemale
            ? '$persona بول رہی ہوں، ایک منٹ کے لیے باہر آ جاؤ۔'
            : '$persona بول رہا ہوں، ایک منٹ کے لیے باہر آ جاؤ۔',
        'میں $persona، ذرا جلدی آ جاؤ۔',
      ];
    }
    return [
      'It is $persona. Please come quickly.',
      'It is me, $persona. Can you come out now?',
      '$persona here. I need you outside for a minute.',
      'It is $persona. Listen, come out for a moment.',
    ];
  }

  List<String> _whyReplies({required bool isUrdu, required bool isFemale}) {
    if (isUrdu) {
      return [
        'بس ایک ضروری کام آ گیا ہے، ابھی آ جاؤ۔',
        isFemale
            ? 'باہر آ کر بتاتی ہوں، جلدی آ جاؤ۔'
            : 'باہر آ کر بتاتا ہوں، جلدی آ جاؤ۔',
        isFemale
            ? 'یہاں ایک مسئلہ ہے، میں اکیلی نہیں سنبھال سکتی۔'
            : 'یہاں ایک مسئلہ ہے، میں اکیلا نہیں سنبھال سکتا۔',
        'چھوٹی سی ایمرجنسی ہے، باہر آؤ تو بتاؤں۔',
      ];
    }
    return const [
      'Something urgent came up and I need your help right now.',
      'I will explain outside, but please come quickly.',
      'There is a problem here and I cannot handle it alone.',
      'Just a small emergency. Come out and I will tell you.',
    ];
  }

  List<String> _genericReplies({required bool isUrdu, required bool isFemale}) {
    if (isUrdu) {
      return [
        isFemale
            ? 'ہاں بیٹا، سن رہی ہوں۔ تم بتاؤ، کہاں ہو؟'
            : 'ہاں بیٹا، سن رہا ہوں۔ تم بتاؤ، کہاں ہو؟',
        'میں یہیں ہوں، جلدی آ جاؤ۔',
        isFemale
            ? 'بس ذرا جلدی کرو، میں انتظار کر رہی ہوں۔'
            : 'بس ذرا جلدی کرو، میں انتظار کر رہا ہوں۔',
        'ٹھیک ہے، جتنی جلدی ہو سکے آ جاؤ۔',
      ];
    }
    return const [
      'I am still here. Please come when you can.',
      'Take your time, but I really need you outside.',
      'Just let me know when you are coming.',
      'I am waiting for you. Please hurry.',
    ];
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

    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$_geminiModel:generateContent?key=$apiKey',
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
          .timeout(const Duration(seconds: 4));

      if (response.statusCode != 200) {
        debugPrint(
          'GEMINI_ERROR: status=${response.statusCode} body=${response.body}',
        );
        return null;
      }

      final parsed = _parseReplyText(_extractGeminiText(response.body));
      if (parsed != null && parsed.isNotEmpty) {
        return parsed;
      }
    } catch (e) {
      debugPrint('GEMINI_ERROR: status=0 body=$e');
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
    final isUrduScenario = scenario.language == CallScriptLanguage.urdu;
    final languageLabel = isUrduScenario
        ? 'everyday spoken Pakistani Urdu / Roman Urdu'
        : 'natural conversational English only (no Urdu, no Roman Urdu words)';
    final languageRule = isUrduScenario
        ? 'Reply ONLY in natural conversational Urdu / Roman Urdu.'
        : 'Reply ONLY in natural conversational English. NEVER use Urdu or '
              'Roman Urdu words.';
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
- $languageRule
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
      apiKey: _resolveApiKey(),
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
      return _contextualFallback(scenario: scenario, history: history);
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
        : 'natural conversational English only — never Urdu or Roman Urdu';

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

    final fillerExamples = language == CallScriptLanguage.urdu
        ? '"hmm", "acha", "yaar", "bas", "..."'
        : '"hmm", "okay", "listen", "..."';

    final formatInstructions = switch (format) {
      UncertaintyFormat.call =>
        'scriptLines must contain only the caller\'s spoken words as 2–4 very short turns '
            '(1–2 sentences each), exactly like a real phone call. '
            'Use natural spoken fillers and pauses such as $fillerExamples where they fit. '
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
- English style: natural, casual conversational English with a warm family tone.
  Use English words only — never Urdu or Roman Urdu words.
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
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$_geminiModel:generateContent?key=$apiKey',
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
              'generationConfig': {'temperature': 0.8, 'maxOutputTokens': 360},
            }),
          )
          .timeout(const Duration(seconds: 4));

      if (response.statusCode != 200) {
        debugPrint(
          'GEMINI_ERROR: status=${response.statusCode} body=${response.body}',
        );
        return null;
      }
      rawText = _extractGeminiText(response.body);
    } catch (e) {
      debugPrint('GEMINI_ERROR: status=0 body=$e');
      return null;
    }

    if (rawText.trim().isEmpty) return null;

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
