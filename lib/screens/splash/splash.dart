import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lottie/lottie.dart';
import 'package:relyapp/services/auth_service.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _lottieController;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _lottieController = AnimationController(vsync: this);

    _lottieController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        Future.delayed(const Duration(milliseconds: 250), _navigateNext);
      }
    });

    // Safety timeout in case animation fails to report completion on a platform.
    Future.delayed(const Duration(seconds: 5), _navigateNext);
  }

  void _navigateNext() {
    if (!mounted || _navigated) return;
    _navigated = true;
    final targetRoute = AuthService().hasUser() ? '/home' : '/login';
    Navigator.of(context).pushReplacementNamed(targetRoute);
  }

  @override
  void dispose() {
    _lottieController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SizedBox(
          width: 358,
          height: 358,
          child: Lottie.asset(
            'assets/lottie/rely_concept1_firework_slow.json',
            fit: BoxFit.contain,
            controller: _lottieController,
            onLoaded: (composition) {
              _lottieController
                ..duration = composition.duration
                ..forward();
            },
            errorBuilder: (_, _, _) => Center(
              child: SvgPicture.asset(
                'assets/vectors/Logo Concept 1 (variable).svg',
                width: 180,
                height: 180,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
