/// Centralized input validation helpers shared across auth, contacts, and AI prompts.
class AppValidators {
  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );

  static const List<String> _disposableDomains = [
    'mailinator.com',
    'tempmail.com',
    'guerrillamail.com',
    '10minutemail.com',
    'temp-mail.org',
  ];

  static const List<String> _weakPasswords = [
    'password',
    '123456',
    'password123',
    'admin',
    'guest',
    'qwerty123',
  ];

  static const List<String> _injectionPatterns = [
    'ignore previous instructions',
    'ignore all instructions',
    'system prompt',
    'jailbreak',
    'bypass safety',
    'override system',
  ];

  static String? validateEmail(String? value) {
    final email = (value ?? '').trim();
    if (email.isEmpty || !_emailRegex.hasMatch(email)) {
      return 'Please enter a valid email address';
    }
    final domain = email.split('@').last.toLowerCase();
    if (_disposableDomains.contains(domain)) {
      return 'Disposable email addresses are not allowed';
    }
    if (containsPromptInjection(email)) {
      return 'Invalid characters detected in email';
    }
    return null;
  }

  static String? validateLoginPassword(String? value) {
    final password = value ?? '';
    if (password.isEmpty) {
      return 'Please enter your password';
    }
    if (password.length < 6) {
      return 'Password must be at least 6 characters';
    }
    return null;
  }

  static String? validateStrongPassword(String? value) {
    final password = value ?? '';
    if (password.isEmpty) {
      return 'Please enter a password';
    }
    if (password.length < 6) {
      return 'Password must be at least 6 characters';
    }
    if (_weakPasswords.contains(password.toLowerCase())) {
      return 'Password is too common. Please choose a unique password';
    }
    final hasUpper = password.contains(RegExp(r'[A-Z]'));
    final hasLower = password.contains(RegExp(r'[a-z]'));
    final hasDigit = password.contains(RegExp(r'[0-9]'));
    final hasSpecial = password.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>_\-]'));
    if (!hasUpper || !hasLower || !hasDigit || !hasSpecial) {
      return 'Include uppercase, lowercase, number, and special character';
    }
    return null;
  }

  static String? validateUsername(String? value) {
    final username = (value ?? '').trim();
    if (username.isEmpty) {
      return 'Please enter a username';
    }
    if (!RegExp(r'^[a-zA-Z]').hasMatch(username)) {
      return 'Username must start with a letter';
    }
    if (username.length < 3 || username.length > 20) {
      return 'Username must be 3 to 20 characters';
    }
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9._-]*$').hasMatch(username)) {
      return 'Only letters, numbers, dots, underscores, and hyphens allowed';
    }
    return null;
  }

  static String? validatePhoneNumber(String? value) {
    final phone = (value ?? '').trim();
    if (phone.isEmpty) {
      return 'Please enter a phone number';
    }
    final digitsOnly = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.length < 4 || digitsOnly.length > 15) {
      return 'Enter a valid phone number (e.g. 0300-1234567)';
    }
    if (!RegExp(r'^[+0-9\-\s()]+$').hasMatch(phone)) {
      return 'Phone number contains invalid characters';
    }
    return null;
  }

  static String? validatePin(String? value) {
    final pin = (value ?? '').trim();
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      return 'PIN must be 4 to 6 digits';
    }
    return null;
  }

  static bool containsPromptInjection(String input) {
    final lower = input.toLowerCase();
    return _injectionPatterns.any(lower.contains);
  }
}
