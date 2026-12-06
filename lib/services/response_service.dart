import 'dart:convert';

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
  });

  final String situation;
  final UncertaintyFormat format;
  final String callerOrSender;
  final String phoneOrSubtitle;
  final String headline;
  final List<String> scriptLines;
  final bool isFromAi;
  final CallScriptLanguage language;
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
      name: 'Ali (Roommate)',
      phone: 'Mobile • +92 345 7729013',
      headline: 'Need you back home',
    ),
  };

  static const Map<String, List<String>> _englishCallScripts = {
    'meeting': [
      'Ammi here, beta. Sorry to call suddenly — are you able to talk for a minute?',
      'The main gate lock is jammed and the keys are stuck inside.',
      'Please come home as soon as you can. I am waiting by the gate.',
    ],
    'unwanted conversation': [
      'Bhai, I am outside your building. Where are you?',
      'I have been waiting for ten minutes and the guard is asking me to move.',
      'Please come down now, I can only park here for a little while.',
    ],
    'family gathering': [
      'Abu here. We are all waiting outside the hall.',
      'The family has already arrived and everyone is asking for you.',
      'Come out as soon as you can, otherwise we will start without you.',
    ],
    'unwanted visitor': [
      'Hello, this is Home. There is a delivery rider at the main gate.',
      'He says the parcel needs your signature in person.',
      'Please come downstairs and collect it, I am not opening the gate.',
    ],
    'custom': [
      "Hey, it's Ali. Something came up at the apartment.",
      'The water pipe is leaking and I need a hand right now.',
      'Can you head back soon? I am trying to stop the water.',
    ],
  };

  static const Map<String, List<String>> _urduCallScripts = {
    'meeting': [
      'بیٹا، امی بول رہی ہوں۔ معاف کرنا، ذرا سی بات ہے، ایک منٹ بات کر سکتے ہو؟',
      'گھر کے مین گیٹ کا تالا پھنس گیا ہے اور چابیاں اندر رہ گئی ہیں۔',
      'براہ کرم جتنی جلدی ہو سکے گھر آ جاؤ، میں گیٹ کے پاس انتظار کر رہی ہوں۔',
    ],
    'unwanted conversation': [
      'بھائی، میں تمہاری عمارت کے باہر کھڑا ہوں۔ تم کہاں ہو؟',
      'میں دس منٹ سے انتظار کر رہا ہوں اور گارڈ مجھے گاڑی ہٹانے کو کہہ رہا ہے۔',
      'ابھی نیچے آ جاؤ، میں زیادہ دیر یہاں گاڑی نہیں رکھ سکتا۔',
    ],
    'family gathering': [
      'ابو بول رہے ہیں۔ ہم سب ہال کے باہر تمہارا انتظار کر رہے ہیں۔',
      'فیملی آ چکی ہے اور سب تمہارے بارے میں پوچھ رہے ہیں۔',
      'جتنی جلدی ہو سکے باہر آ جاؤ، ورنہ ہم تمہارے بغیر شروع کر دیں گے۔',
    ],
    'unwanted visitor': [
      'السلام علیکم، گھر سے بات کر رہے ہیں۔ مین گیٹ پر ایک ڈیلیوری رائیڈر کھڑا ہے۔',
      'وہ کہہ رہا ہے کہ پارسل پر خود دستخط کرنے ہوں گے۔',
      'براہ کرم نیچے آ کر پارسل لے لو، میں گیٹ نہیں کھول رہی۔',
    ],
    'custom': [
      'ہیلو، میں علی بول رہا ہوں۔ اپارٹمنٹ میں کچھ مسئلہ ہو گیا ہے۔',
      'پانی کی پائپ لیک ہو رہی ہے اور مجھے مدد کی ضرورت ہے۔',
      'کیا تم جلد واپس آ سکتے ہو؟ میں پانی روکنے کی کوشش کر رہا ہوں۔',
    ],
  };

  static UncertaintyResponse getFallback({
    required String situation,
    required UncertaintyFormat format,
    String customText = '',
    CallScriptLanguage language = CallScriptLanguage.english,
  }) {
    final key = situation.trim().toLowerCase();
    final profile = _profiles[key] ?? _profiles['custom']!;
    final safeKey = _profiles.containsKey(key) ? key : 'custom';
    final context = customText.trim();

    switch (format) {
      case UncertaintyFormat.call:
        final scripts = language == CallScriptLanguage.urdu
            ? _urduCallScripts
            : _englishCallScripts;
        final lines = List<String>.from(scripts[safeKey] ?? scripts['custom']!);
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
          callerOrSender: profile.name,
          phoneOrSubtitle: profile.phone,
          headline: profile.headline,
          scriptLines: lines,
          isFromAi: false,
          language: language,
        );
      case UncertaintyFormat.message:
        return UncertaintyResponse(
          situation: situation,
          format: UncertaintyFormat.message,
          callerOrSender: profile.name,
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
        );
    }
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

  Future<UncertaintyResponse> generateResponse({
    required String situation,
    String customText = '',
    UncertaintyFormat format = UncertaintyFormat.call,
    CallScriptLanguage language = CallScriptLanguage.english,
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

  Future<UncertaintyResponse?> _fetchFromGemini({
    required String apiKey,
    required String situation,
    required String customText,
    required UncertaintyFormat format,
    required CallScriptLanguage language,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=$apiKey',
    );

    final formatLabel = switch (format) {
      UncertaintyFormat.call => 'incoming phone call',
      UncertaintyFormat.message => 'urgent SMS text message',
      UncertaintyFormat.reminder => 'calendar reminder notification',
    };

    final languageLabel = language == CallScriptLanguage.urdu
        ? 'natural conversational Urdu written in Urdu (Arabic) script'
        : 'natural Pakistani English';

    final formatInstructions = switch (format) {
      UncertaintyFormat.call =>
        'scriptLines must contain only the caller\'s spoken words — 2 or 3 short, natural sentences. '
            'Never include the user\'s replies, stage directions, quotation marks, or emojis. '
            'The caller should sound like a close family member or friend calling with a believable reason.',
      UncertaintyFormat.message =>
        'scriptLines must contain the message body as 2 short, natural sentences. '
            'Do not add quotation marks or emojis.',
      UncertaintyFormat.reminder =>
        'scriptLines must contain 1–2 short reminder lines with a clear reason and urgency. '
            'Do not add quotation marks or emojis.',
    };

    final phoneInstruction = switch (format) {
      UncertaintyFormat.call => 'phoneOrSubtitle must be "Mobile • +92 3XX XXXXXXX" using a realistic Pakistani mobile number.',
      UncertaintyFormat.message => 'phoneOrSubtitle must be "SMS • Just now".',
      UncertaintyFormat.reminder => 'phoneOrSubtitle must be "Reminder • Now".',
    };

    final prompt =
        '''
You write believable, calm, polite exit scripts for a personal safety app so the user can leave an uncomfortable situation naturally.
Situation: $situation
Format: $formatLabel
Language: $languageLabel
Optional user context: ${customText.isEmpty ? 'None' : customText}

Requirements:
- Use a realistic close-contact identity such as Ammi, Bhai, Abu, Home, Khala, Ali, or Office.
- Keep the language simple, conversational, and safe for text-to-speech.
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

    final response = await _httpClient
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt},
                ],
              },
            ],
            'generationConfig': {'temperature': 0.8, 'maxOutputTokens': 360},
          }),
        )
        .timeout(const Duration(seconds: 7));

    if (response.statusCode != 200) return null;

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = body['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) return null;

    final content = candidates.first['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>?;
    if (parts == null || parts.isEmpty) return null;

    var rawText = (parts.first['text'] ?? '').toString().trim();
    rawText = rawText
        .replaceAll(RegExp(r'^```json\s*', multiLine: true), '')
        .replaceAll(RegExp(r'^```\s*', multiLine: true), '')
        .replaceAll(RegExp(r'```$', multiLine: true), '')
        .trim();

    final parsed = jsonDecode(rawText);
    if (parsed is! Map<String, dynamic>) return null;

    final linesRaw = parsed['scriptLines'];
    final lines = linesRaw is List
        ? linesRaw
              .map((e) => _cleanScriptLine(e.toString()))
              .where((s) => s.isNotEmpty)
              .toList()
        : <String>[];
    if (lines.isEmpty) return null;

    final fallback = FallbackResponses.getFallback(
      situation: situation,
      format: format,
      customText: customText,
      language: language,
    );

    final rawPhone = (parsed['phoneOrSubtitle'] ?? fallback.phoneOrSubtitle)
        .toString()
        .trim();

    return UncertaintyResponse(
      situation: situation,
      format: format,
      callerOrSender: (parsed['callerOrSender'] ?? fallback.callerOrSender)
          .toString()
          .trim(),
      phoneOrSubtitle: format == UncertaintyFormat.call
          ? _normalizeCallNumber(rawPhone)
          : rawPhone,
      headline: (parsed['headline'] ?? fallback.headline).toString().trim(),
      scriptLines: lines,
      isFromAi: true,
      language: language,
    );
  }

  static String _cleanScriptLine(String raw) {
    var line = raw.trim();
    line = line.replaceAll(RegExp(r'''^[\s"“”‘’'`]+'''), '');
    line = line.replaceAll(RegExp(r'''[\s"“”‘’'`]+$'''), '');
    return line.trim();
  }

  static String _normalizeCallNumber(String raw) {
    final match = RegExp(r'\+92[\d\s-]{7,}').firstMatch(raw);
    if (match == null) return 'Mobile • +92 300 5129044';
    return 'Mobile • ${match.group(0)!.trim()}';
  }
}
