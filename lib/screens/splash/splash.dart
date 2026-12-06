import 'dart:async';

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
  late final AnimationController _lottieController;
  Timer? _fallbackTimer;
  bool _navigated = false;
  bool _animationLoaded = false;

  @override
  void initState() {
    super.initState();
    _lottieController = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _navigateNext();
        }
      });

    // Last-resort guard: only used if the Lottie composition never loads.
    // The normal path is driven purely by the animation completing, so slow
    // devices are never cut off mid-animation.
    _fallbackTimer = Timer(const Duration(seconds: 20), () {
      if (!_animationLoaded) _navigateNext();
    });
  }

  void _onAnimationLoaded(LottieComposition composition) {
    if (!mounted || _navigated) return;
    _animationLoaded = true;
    _fallbackTimer?.cancel();
    _lottieController
      ..duration = composition.duration
      ..forward();
  }

  void _onAnimationError() {
    // The controller cannot run without a composition; leave the static logo
    // visible briefly, then move on.
    _animationLoaded = true;
    _fallbackTimer?.cancel();
    _fallbackTimer = Timer(const Duration(milliseconds: 600), _navigateNext);
  }

  void _navigateNext() {
    if (!mounted || _navigated) return;
    _navigated = true;
    _fallbackTimer?.cancel();
    final targetRoute = AuthService().hasUser() ? '/home' : '/login';
    Navigator.of(context).pushNamedAndRemoveUntil(targetRoute, (_) => false);
  }

  @override
  void dispose() {
    _fallbackTimer?.cancel();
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
            onLoaded: _onAnimationLoaded,
            errorBuilder: (_, _, _) {
              _onAnimationError();
              return Center(
                child: SvgPicture.asset(
                  'assets/vectors/Logo Concept 1 (variable).svg',
                  width: 180,
                  height: 180,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
