import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;

/// Loads environment variables from the bundled `.env` asset.
class Env {
  static final Map<String, String> _values = {};
  static bool _loaded = false;

  static bool get isLoaded => _loaded;

  /// Loads `.env` from Flutter asset bundle. Safe across mobile, desktop, and web.
  static Future<void> load({String assetPath = '.env'}) async {
    for (final candidate in {assetPath, 'assets/$assetPath'}) {
      try {
        final raw = await rootBundle.loadString(candidate);
        _parseAndStore(raw);
        _loaded = true;
        return;
      } catch (e) {
        debugPrint('Env: failed to load $candidate: $e');
      }
    }
    _loaded = false;
  }

  static void _parseAndStore(String raw) {
    for (final originalLine in raw.split('\n')) {
      final line = originalLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final idx = line.indexOf('=');
      if (idx <= 0) continue;
      final key = line.substring(0, idx).trim();
      var value = line.substring(idx + 1).trim();
      if ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'"))) {
        if (value.length >= 2) {
          value = value.substring(1, value.length - 1);
        }
      }
      if (key.isNotEmpty) {
        _values[key] = value;
      }
    }
  }

  /// Injects test values during automated tests.
  static void setTestValues(Map<String, String> values) {
    _values
      ..clear()
      ..addAll(values);
    _loaded = true;
  }

  /// Gets an environment variable or throws if not found.
  static String get(String key) {
    final value = optional(key);
    if (value == null || value.isEmpty) {
      throw Exception('Environment variable $key not found');
    }
    return value;
  }

  /// Gets an environment variable optionally.
  static String? optional(String key) {
    final direct = _values[key];
    if (direct != null && direct.isNotEmpty) return direct;
    return null;
  }

  static String? get supabaseUrl =>
      optional('SUPABASE_URL') ?? optional('VITE_SUPABASE_URL');

  static String? get supabaseAnonKey =>
      optional('SUPABASE_ANON_KEY') ?? optional('VITE_SUPABASE_ANON_KEY');

  static String? get geminiApiKey => optional('GEMINI_API_KEY');
}
