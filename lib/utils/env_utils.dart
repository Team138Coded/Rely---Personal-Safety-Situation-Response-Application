import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;

/// Loads environment variables from the bundled `.env` asset, with a
/// compile-time fallback for Web deployments (e.g. Netlify) where dotfiles
/// such as `assets/.env` are blocked from being served over HTTP.
class Env {
  static final Map<String, String> _values = {};
  static bool _loaded = false;

  // Compile-time values baked in by:
  //   flutter build web --release --dart-define-from-file=.env
  // Web/Netlify cannot fetch the `.env` asset, so these are the source of
  // truth there. On mobile/desktop the asset load normally wins.
  static const String _builtInSupabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
  );
  static const String _builtInSupabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );
  static const String _builtInGeminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
  );
  static const String _builtInDemoContact = String.fromEnvironment(
    'DEMO_CONTACT',
  );
  static const String _builtInViteSupabaseUrl = String.fromEnvironment(
    'VITE_SUPABASE_URL',
  );
  static const String _builtInViteSupabaseAnonKey = String.fromEnvironment(
    'VITE_SUPABASE_ANON_KEY',
  );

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
      optional('SUPABASE_URL') ??
      optional('VITE_SUPABASE_URL') ??
      _usable(_builtInSupabaseUrl) ??
      _usable(_builtInViteSupabaseUrl);

  static String? get supabaseAnonKey =>
      optional('SUPABASE_ANON_KEY') ??
      optional('VITE_SUPABASE_ANON_KEY') ??
      _usable(_builtInSupabaseAnonKey) ??
      _usable(_builtInViteSupabaseAnonKey);

  /// Gemini key is compiled in from `--dart-define-from-file=.env`
  /// (`const String.fromEnvironment`). The `.env` file is intentionally NOT
  /// bundled in `pubspec.yaml`, so no secret file ships in the app bundle.
  static String? get geminiApiKey =>
      _usable(_builtInGeminiApiKey.trim()) ?? optional('GEMINI_API_KEY');

  /// Demo/test phone number from `.env`, or the compiled `--dart-define`
  /// fallback used by Web deployments. When null/empty, settings provide it.
  static String? get demoContact {
    final raw = optional('DEMO_CONTACT') ?? _builtInDemoContact;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// True when auth keys are available from either the asset or compile-time
  /// defines. Useful for startup diagnostics.
  static bool get hasSupabaseConfig =>
      (supabaseUrl?.isNotEmpty ?? false) &&
      (supabaseAnonKey?.isNotEmpty ?? false);

  static String? _usable(String value) => value.isEmpty ? null : value;
}
