import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/screens/auth/login.dart';
import 'package:relyapp/screens/auth/signup.dart';
import 'package:relyapp/screens/home/home.dart';
import 'package:relyapp/screens/splash/splash.dart';
import 'package:relyapp/services/checkin_notification_service.dart';
import 'package:relyapp/services/checkin_service.dart';
import 'package:relyapp/services/fake_event_notification_service.dart';
import 'package:relyapp/utils/app_messenger.dart';
import 'package:relyapp/utils/env_utils.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Route<dynamic> _generateRoute(RouteSettings settings) {
  switch (settings.name) {
    case '/splash':
      return MaterialPageRoute<void>(builder: (_) => const SplashScreen());
    case '/signup':
      return MaterialPageRoute<void>(builder: (_) => const SignUpScreen());
    case '/login':
      return MaterialPageRoute<void>(builder: (_) => const LoginScreen());
    case '/home':
      return MaterialPageRoute<void>(builder: (_) => const HomeScreen());
    default:
      return MaterialPageRoute<void>(builder: (_) => const SplashScreen());
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Env.load();

  final supabaseUrl = Env.supabaseUrl;
  final supabaseAnonKey = Env.supabaseAnonKey;
  if (supabaseUrl != null &&
      supabaseUrl.isNotEmpty &&
      supabaseAnonKey != null &&
      supabaseAnonKey.isNotEmpty) {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseAnonKey,
      );
      debugPrint(
        'Rely: Supabase initialized from '
        '${Env.isLoaded ? 'asset .env' : 'compile-time --dart-define values'}.',
      );
    } catch (e) {
      debugPrint('Rely: Supabase initialization failed: $e');
    }
  } else {
    debugPrint(
      'Rely: Supabase is not configured. Add SUPABASE_URL and '
      'SUPABASE_ANON_KEY to .env, or build web with '
      '`flutter build web --release --dart-define-from-file=.env`.',
    );
  }

  // Demo Mode safety default: .env / --dart-define DEMO_CONTACT wins, and the
  // Settings demo number is used when no env value is supplied.
  final demoContact = Env.demoContact;
  debugPrint(
    demoContact == null || demoContact.isEmpty
        ? 'Rely: DEMO_CONTACT not set; falling back to the Settings demo number.'
        : 'Rely: DEMO_CONTACT configured for Demo Mode interception.',
  );

  await CheckInNotificationService.instance.initialize();
  await FakeEventNotificationService.instance.initialize();
  await CheckInService.instance.restoreActiveTimer();
  await CheckInNotificationService.instance.handleLaunchDetails();
  runApp(const RelyApp());
}

class RelyApp extends StatelessWidget {
  const RelyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rely',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFF0A0A0A),
        textTheme: GoogleFonts.montserratTextTheme(ThemeData.dark().textTheme),
        colorScheme: const ColorScheme.dark(
          surface: Color(0xFF161616),
          onSurface: Color(0xFFE5E1E4),
          primary: Color(0xFFFF1E00),
          secondary: Color(0xFFFF5940),
        ),
      ),
      initialRoute: '/splash',
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      onGenerateRoute: _generateRoute,
    );
  }
}
