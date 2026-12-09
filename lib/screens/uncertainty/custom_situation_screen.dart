import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:relyapp/screens/uncertainty/fake_response_screen.dart';
import 'package:relyapp/services/response_service.dart';

/// Collects a free-form situation and generates its AI scenario.
///
/// The controller and all state are initialised before the first `build()`
/// frame (no `late` fields, no nullable data force-unwrapped) so the screen
/// can never flash a red `ErrorWidget` while the Gemini request is in flight.
/// A dark loading panel is shown for the whole request instead.
class CustomSituationScreen extends StatefulWidget {
  const CustomSituationScreen({
    super.key,
    required this.format,
    required this.language,
    required this.voiceGender,
    this.persona = '',
    this.delay = Duration.zero,
  });

  final UncertaintyFormat format;
  final CallScriptLanguage language;
  final String voiceGender;
  final String persona;
  final Duration delay;

  @override
  State<CustomSituationScreen> createState() => _CustomSituationScreenState();
}

class _CustomSituationScreenState extends State<CustomSituationScreen> {
  static const _scaffold = Color(0xFF0A0A0A);
  static const _card = Color(0xFF161616);
  static const _accent = Color(0xFFFF1E00);

  // Created eagerly (before initState/build) so there is never a frame where a
  // widget reads an uninitialised controller.
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ResponseService _responseService = ResponseService();

  bool _generating = false;
  String _error = '';

  @override
  void dispose() {
    // Disposing here runs after the route's exit animation, unlike disposing a
    // dialog controller from the caller immediately after showDialog resolves.
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    if (_generating) return;

    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Describe the situation first.');
      return;
    }

    setState(() {
      _generating = true;
      _error = '';
    });

    try {
      final response = await _responseService.generateResponse(
        situation: 'Custom',
        customText: text,
        format: widget.format,
        language: widget.language,
        voiceGender: widget.voiceGender,
        persona: widget.persona,
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) =>
              FakeResponseScreen(response: response, delay: widget.delay),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _generating = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _scaffold,
      appBar: AppBar(
        backgroundColor: _scaffold,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Custom Situation',
          style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: _generating ? _buildLoading() : _buildForm(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm() {
    return Container(
      key: const ValueKey<String>('custom-situation-form'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Describe your situation',
            style: GoogleFonts.montserrat(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Rely will generate a believable AI exit scenario for '
            '${widget.format.name}, in ${widget.language.label}.',
            style: GoogleFonts.montserrat(
              color: Colors.white60,
              fontSize: 12,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            focusNode: _focusNode,
            autofocus: true,
            minLines: 3,
            maxLines: 6,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => unawaited(_generate()),
            style: GoogleFonts.montserrat(color: Colors.white),
            cursorColor: _accent,
            decoration: InputDecoration(
              hintText:
                  'e.g. I am stuck with a colleague who will not let me leave.',
              hintStyle: GoogleFonts.montserrat(
                color: Colors.white38,
                fontSize: 13,
              ),
              filled: true,
              fillColor: _scaffold,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: Colors.white.withValues(alpha: 0.10),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _accent),
              ),
            ),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _error,
              style: GoogleFonts.montserrat(
                color: _accent,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _generate,
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: Text(
                'Generate',
                style: GoogleFonts.montserrat(fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoading() {
    return Container(
      key: const ValueKey<String>('custom-situation-loading'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 42),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 42,
            height: 42,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: _accent,
              backgroundColor: Color(0xFF2A2A2C),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Generating your scenario…',
            textAlign: TextAlign.center,
            style: GoogleFonts.montserrat(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Asking Gemini for a realistic exit script.',
            textAlign: TextAlign.center,
            style: GoogleFonts.montserrat(color: Colors.white54, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
