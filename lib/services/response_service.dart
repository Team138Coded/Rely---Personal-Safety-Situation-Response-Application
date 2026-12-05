import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:relyapp/services/history_service.dart';
import 'package:relyapp/utils/env_utils.dart';
import 'package:relyapp/utils/validators.dart';

enum UncertaintyFormat { call, message, reminder }

class UncertaintyResponse {
  const UncertaintyResponse({
    required this.situation,
    required this.format,
    required this.callerOrSender,
    required this.phoneOrSubtitle,
    required this.headline,
    required this.scriptLines,
    required this.isFromAi,
  });

  final String situation;
  final UncertaintyFormat format;
  final String callerOrSender;
  final String phoneOrSubtitle;
  final String headline;
  final List<String> scriptLines;
  final bool isFromAi;
}

/// Pre-written fallback responses for Uncertainty Mode (used if Gemini fails or times out).
class FallbackResponses {
  static Map<String, UncertaintyResponse> get _callDefaults => {
        'meeting': const UncertaintyResponse(
          situation: 'Meeting',
          format: UncertaintyFormat.call,
          callerOrSender: 'Mom',
          phoneOrSubtitle: 'Mobile • +92 300 5129044',
          headline: 'Urgent call from home',
          scriptLines: [
            '"Hey, sorry to interrupt — are you free right now?"',
            '"The keys got locked inside and I need you to come by ASAP."',
            '"Okay, I\'ll wrap up here and head out in two minutes."',
          ],
          isFromAi: false,
        ),
        'unwanted conversation': const UncertaintyResponse(
          situation: 'Unwanted conversation',
          format: UncertaintyFormat.call,
          callerOrSender: 'Dad',
          phoneOrSubtitle: 'Mobile • +92 321 8841209',
          headline: 'Incoming call — Dad',
          scriptLines: [
            '"Hi! Wait, you\'re already outside waiting?"',
            '"Give me two minutes, I\'m just finishing up here."',
            '"Alright, walking toward the gate now."',
          ],
          isFromAi: false,
        ),
        'family gathering': const UncertaintyResponse(
          situation: 'Family gathering',
          format: UncertaintyFormat.call,
          callerOrSender: 'Work Coordinator',
          phoneOrSubtitle: 'Work • +92 51 8432910',
          headline: 'Urgent work update required',
          scriptLines: [
            '"Hi, sorry — the client moved the deadline up to tonight."',
            '"Can you hop on a quick 10-minute call from a quiet spot?"',
            '"Sure, let me step outside right now and grab my laptop."',
          ],
          isFromAi: false,
        ),
        'unwanted visitor': const UncertaintyResponse(
          situation: 'Unwanted visitor',
          format: UncertaintyFormat.call,
          callerOrSender: 'Building Security',
          phoneOrSubtitle: 'Gate Desk • Ext. 104',
          headline: 'Parcel & vehicle check at gate',
          scriptLines: [
            '"Hello, your delivery rider is waiting at the main gate."',
            '"They need your signature in person right now."',
            '"Got it, coming downstairs right away."',
          ],
          isFromAi: false,
        ),
        'custom': const UncertaintyResponse(
          situation: 'Custom',
          format: UncertaintyFormat.call,
          callerOrSender: 'Alex (Roommate)',
          phoneOrSubtitle: 'Mobile • +92 333 4901122',
          headline: 'Need you back home quickly',
          scriptLines: [
            '"Hey, where are you? Something came up at the apartment."',
            '"Can you head back soon? I need a hand with this."',
            '"Yes, leaving right now — see you in 10 minutes."',
          ],
          isFromAi: false,
        ),
      };

  static UncertaintyResponse getFallback({
    required String situation,
    required UncertaintyFormat format,
    String customText = '',
  }) {
    final key = situation.trim().toLowerCase();
    final base = _callDefaults[key] ?? _callDefaults['custom']!;

    switch (format) {
      case UncertaintyFormat.call:
        return base;
      case UncertaintyFormat.message:
        return UncertaintyResponse(
          situation: situation,
          format: UncertaintyFormat.message,
          callerOrSender: base.callerOrSender,
          phoneOrSubtitle: 'SMS • Just now',
          headline: base.headline,
          scriptLines: [
            if (customText.trim().isNotEmpty)
              'Context: ${customText.trim()}'
            else
              'Hey, something urgent came up. Please step out and call me as soon as you see this.',
            'I am waiting outside near the main entrance — let me know when you are coming.',
          ],
          isFromAi: false,
        );
      case UncertaintyFormat.reminder:
        return UncertaintyResponse(
          situation: situation,
          format: UncertaintyFormat.reminder,
          callerOrSender: 'Calendar Alert',
          phoneOrSubtitle: 'Priority Reminder • Now',
          headline: 'Scheduled Call / Appointment Due',
          scriptLines: [
            'You have a mandatory check-in appointment starting in 5 minutes.',
            if (customText.trim().isNotEmpty)
              'Note: ${customText.trim()}'
            else
              'Location: Main Block / Online Video Call — leave now to arrive on time.',
          ],
          isFromAi: false,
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
    );

    final apiKey = Env.geminiApiKey;
    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final aiResult = await _fetchFromGemini(
          apiKey: apiKey,
          situation: situation,
          customText: sanitizedCustom,
          format: format,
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
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=$apiKey',
    );

    final formatLabel = switch (format) {
      UncertaintyFormat.call => 'incoming phone call with short dialogue cues',
      UncertaintyFormat.message => 'urgent SMS text message',
      UncertaintyFormat.reminder => 'calendar reminder notification',
    };

    final prompt = '''
Generate a believable, calm, polite excuse for a personal safety app so the user can exit an uncomfortable situation naturally.
Situation: $situation
Format: $formatLabel
Optional user context: ${customText.isEmpty ? 'None' : customText}

Respond ONLY with valid JSON (no markdown fences) matching this exact schema:
{
  "callerOrSender": "Realistic name or label (e.g. Mom, Sarah, Clinic Desk)",
  "phoneOrSubtitle": "Short subtitle (e.g. Mobile • +92 300 4128901 or SMS • Now)",
  "headline": "Short realistic 4-8 word reason",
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
            'generationConfig': {
              'temperature': 0.7,
              'maxOutputTokens': 260,
            },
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
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .toList()
        : <String>[];
    if (lines.isEmpty) return null;

    return UncertaintyResponse(
      situation: situation,
      format: format,
      callerOrSender: (parsed['callerOrSender'] ?? 'Mom').toString(),
      phoneOrSubtitle:
          (parsed['phoneOrSubtitle'] ?? 'Mobile • Incoming').toString(),
      headline: (parsed['headline'] ?? 'Need you right away').toString(),
      scriptLines: lines,
      isFromAi: true,
    );
  }
}
