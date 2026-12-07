import 'package:flutter/material.dart';

/// Root messenger so services can surface safety-critical notices (such as a
/// Demo Mode emergency redirect) even when no widget context is available,
/// for example during an automatic Check-In escalation.
final GlobalKey<ScaffoldMessengerState> rootScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

void showGlobalSnackBar(String message) {
  final messenger = rootScaffoldMessengerKey.currentState;
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 5),
      ),
    );
}
