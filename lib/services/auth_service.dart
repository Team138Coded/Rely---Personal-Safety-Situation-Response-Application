import 'package:flutter/foundation.dart';
import 'package:relyapp/utils/validators.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthService {
  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Gets the current authenticated user from Supabase auth.
  User? getCurrentUser() => _client?.auth.currentUser;

  /// Checks if there is an active authenticated user.
  bool hasUser() => getCurrentUser() != null;

  /// Gets the authentication state stream when Supabase is initialized.
  Stream<AuthState> get authStateChanges =>
      _client?.auth.onAuthStateChange ?? const Stream<AuthState>.empty();

  /// Signs up a new user with email, password, and username.
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String username,
  }) async {
    final trimmedEmail = email.trim();
    final trimmedUsername = username.trim();

    final emailError = AppValidators.validateEmail(trimmedEmail);
    if (emailError != null) throw Exception(emailError);

    final usernameError = AppValidators.validateUsername(trimmedUsername);
    if (usernameError != null) throw Exception(usernameError);

    final passwordError = AppValidators.validateStrongPassword(password);
    if (passwordError != null) throw Exception(passwordError);

    final client = _client;
    if (client == null) {
      throw Exception('Backend not initialized. Check .env configuration.');
    }

    try {
      final response = await client.auth.signUp(
        email: trimmedEmail,
        password: password,
        data: {'username': trimmedUsername, 'full_name': trimmedUsername},
      );

      final user = response.user;
      if (user != null && response.session != null) {
        await _ensureUserProfile(client, user, trimmedUsername);
      }
      await _logSignupAttempt(
        client,
        // Without a session (email confirmation pending) RLS cannot match
        // auth.uid() to this user id, so log the attempt anonymously.
        userId: response.session != null ? user?.id : null,
        email: trimmedEmail,
        username: trimmedUsername,
        status: user != null ? 'success' : 'failed',
      );
      return response;
    } on AuthException catch (e) {
      await _logSignupAttempt(
        client,
        email: trimmedEmail,
        username: trimmedUsername,
        status: 'failed',
      );
      _throwAuthException(e);
    }
  }

  /// Signs in an existing user with email and password.
  Future<User> signIn({required String email, required String password}) async {
    final trimmedEmail = email.trim();
    final emailError = AppValidators.validateEmail(trimmedEmail);
    if (emailError != null) throw Exception(emailError);

    final passwordError = AppValidators.validateLoginPassword(password);
    if (passwordError != null) throw Exception(passwordError);

    final client = _client;
    if (client == null) {
      throw Exception('Backend not initialized. Check .env configuration.');
    }

    try {
      final response = await client.auth.signInWithPassword(
        email: trimmedEmail,
        password: password,
      );
      final user = response.user;
      if (user == null) {
        throw Exception('Authentication failed. Please try again.');
      }

      final fallbackUsername =
          user.userMetadata?['username']?.toString() ??
          trimmedEmail.split('@').first;
      await _ensureUserProfile(client, user, fallbackUsername);
      await _logLoginAttempt(
        client,
        userId: user.id,
        email: trimmedEmail,
        status: 'success',
      );
      return user;
    } on AuthException catch (e) {
      _throwAuthException(e);
    }
  }

  /// Fetches the current user's profile summary for drawer/header display.
  Future<Map<String, String>> getUserProfile() async {
    final user = getCurrentUser();
    if (user == null) {
      return {
        'username': 'Guest',
        'full_name': 'Guest User',
        'email': 'Not signed in',
        'initials': 'GU',
      };
    }

    final email = user.email ?? '';
    String username =
        user.userMetadata?['username']?.toString() ?? email.split('@').first;
    String fullName = user.userMetadata?['full_name']?.toString() ?? username;

    final client = _client;
    if (client != null) {
      try {
        final row = await client
            .from('users')
            .select('username, full_name')
            .eq('id', user.id)
            .maybeSingle();
        if (row != null) {
          username = (row['username'] as String?) ?? username;
          fullName = (row['full_name'] as String?) ?? username;
        }
      } catch (e) {
        // Fall back gracefully to auth metadata if profile row isn't readable.
        debugPrint('AuthService: profile read failed (non-blocking): $e');
      }
    }

    return {
      'username': username,
      'full_name': fullName,
      'email': email,
      'initials': _computeInitials(fullName),
    };
  }

  String _computeInitials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'RL';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _ensureUserProfile(
    SupabaseClient client,
    User user,
    String username,
  ) async {
    final now = DateTime.now().toUtc().toIso8601String();
    try {
      final existing = await client
          .from('users')
          .select('username, full_name')
          .eq('id', user.id)
          .maybeSingle();

      if (existing == null) {
        await client.from('users').insert({
          'id': user.id,
          'username': username,
          'full_name': username,
          'email_verified': user.emailConfirmedAt != null,
          'last_login_at': now,
        });
        return;
      }

      // Update in place instead of upserting the requested username. The DB
      // trigger may have suffixed a duplicate username, and re-writing it here
      // would silently violate the UNIQUE constraint.
      await client
          .from('users')
          .update({
            'email_verified': user.emailConfirmedAt != null,
            'last_login_at': now,
            if ((existing['full_name'] ?? '').toString().trim().isEmpty)
              'full_name': username,
          })
          .eq('id', user.id);
    } catch (e) {
      debugPrint('AuthService: profile sync failed (non-blocking): $e');
    }
  }

  Future<void> _logLoginAttempt(
    SupabaseClient client, {
    required String userId,
    required String email,
    required String status,
  }) async {
    try {
      await client.from('user_login_history').insert({
        'user_id': userId,
        'email': email,
        'login_status': status,
      });
    } catch (e) {
      // Non-blocking audit log.
      debugPrint('AuthService: login history insert failed: $e');
    }
  }

  Future<void> _logSignupAttempt(
    SupabaseClient client, {
    String? userId,
    required String email,
    required String username,
    required String status,
  }) async {
    try {
      await client.from('user_signup_history').insert({
        'user_id': ?userId,
        'email': email,
        'username': username,
        'signup_status': status,
      });
    } catch (e) {
      // Non-blocking audit log.
      debugPrint('AuthService: signup history insert failed: $e');
    }
  }

  Never _throwAuthException(AuthException e) {
    switch (e.code) {
      case 'invalid_credentials':
      case 'invalid_login':
        throw Exception(
          'Invalid email or password. Please check your credentials.',
        );
      case 'user_not_found':
        throw Exception(
          'No account found with this email address. Please sign up first.',
        );
      case 'email_not_confirmed':
        throw Exception('Please verify your email address before signing in.');
      case 'user_banned':
      case 'user_blocked':
        throw Exception(
          'Your account has been temporarily locked. Try again later.',
        );
      case 'email_exists':
      case 'user_already_exists':
      case 'email_already_in_use':
        throw Exception('An account already exists with this email address.');
      case 'weak_password':
        throw Exception(
          'Password is too weak. Please choose a stronger password.',
        );
      default:
        throw Exception(
          e.message.isNotEmpty ? e.message : 'Authentication failed.',
        );
    }
  }

  /// Signs out the current user.
  Future<void> signOut() async {
    final client = _client;
    if (client == null) return;
    await client.auth.signOut();
  }

  /// Sends a password reset link to the user's email.
  Future<void> resetPassword({required String email}) async {
    final trimmedEmail = email.trim();
    final emailError = AppValidators.validateEmail(trimmedEmail);
    if (emailError != null) throw Exception(emailError);

    final client = _client;
    if (client == null) {
      throw Exception('Backend not initialized.');
    }
    await client.auth.resetPasswordForEmail(trimmedEmail);
  }

  /// Resends the signup email verification link.
  Future<void> resendConfirmationEmail({required String email}) async {
    final trimmedEmail = email.trim();
    final emailError = AppValidators.validateEmail(trimmedEmail);
    if (emailError != null) throw Exception(emailError);

    final client = _client;
    if (client == null) {
      throw Exception('Backend not initialized.');
    }
    await client.auth.resend(type: OtpType.signup, email: trimmedEmail);
  }
}
