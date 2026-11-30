import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/auth_repository.dart';
import '../../data/demo_data.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'login_screen.dart' show goAfterSignIn;

/// One-time code (docs/design/screens/Otp.dc.html). UI only: verification
/// goes through [AuthRepository], the in-memory demo until Stage 6.
class OtpScreen extends StatefulWidget {
  const OtpScreen({
    super.key,
    required this.auth,
    this.session,
    this.partner = false,
    this.purpose = AuthPurpose.login,
    this.resendSeconds = 60,
  });

  final AuthRepository auth;

  /// Needed for delivery-partner mode (remembered until "Log out").
  final AppSession? session;

  /// Delivery partner: after the code, go straight to DeliveryList.
  final bool partner;

  /// What the code is for (r8): log in, sign up, reset or partner set-up.
  final AuthPurpose purpose;
  final int resendSeconds;

  static const codeLength = 6;

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  late int _secondsLeft;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() => _error = null));
    _focus.addListener(() => setState(() {}));
    _startCountdown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _timer?.cancel();
    _secondsLeft = widget.resendSeconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _secondsLeft--);
      if (_secondsLeft <= 0) timer.cancel();
    });
  }

  Future<void> _resend() async {
    if (widget.auth.isDemo) {
      _snack('Demo: no code was sent.');
      setState(_startCountdown);
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.auth.resendOtp(); // server mode (A1)
      if (!mounted) return;
      _snack(AuthCopy.codeResent);
      setState(_startCountdown);
    } on AuthException catch (error) {
      if (mounted) _snack(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.login);
    }
  }

  Future<void> _verify() async {
    if (_busy) return;
    if (_code.text.length != OtpScreen.codeLength) {
      setState(() => _error = 'Enter all 6 digits of the code.');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.auth.verifyOtp(_code.text);
      if (!mounted) return;
      _next();
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// After a correct code (r8).
  void _next() {
    final session = widget.session ?? AppSession();
    switch (widget.purpose) {
      case AuthPurpose.signup:
        // New account: name + password next, then Consent (FLOW.md).
        context.go(AppRoutes.signupDetails);
      case AuthPurpose.reset || AuthPurpose.setup:
        context.go(AppRoutes.newPasswordFor(widget.purpose, partner: widget.partner));
      case AuthPurpose.login:
        goAfterSignIn(context, session, partner: widget.partner);
    }
  }

  @override
  Widget build(BuildContext context) {
    final masked = widget.auth.pendingMaskedMobile;
    final minutes = _secondsLeft ~/ 60;
    final seconds = (_secondsLeft % 60).toString().padLeft(2, '0');

    return ScreenScaffold(
      onBack: _back,
      backLabel: 'Back to log in',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 20),
          Text('ONE-TIME CODE', style: GeoText.eyebrow),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            child: Text('Check your messages', style: GeoText.display),
          ),
          const SizedBox(height: 10),
          Text(
            'We sent a 6-digit code to ${masked ?? 'your mobile number'}. '
            'It works for 10 minutes.',
            style: GeoText.bodyGrey.copyWith(height: 1.45),
          ),
          if (widget.auth.isDemo) ...[
            const SizedBox(height: 20),
            const DemoNotice(
              title: 'Demo sign-in',
              text: DemoCopy.signInNotice,
            ),
          ],
          const SizedBox(height: 24),
          _CodeBoxes(
            controller: _code,
            focusNode: _focus,
            hasError: _error != null,
            onCompleted: _verify,
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: GeoText.note.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_secondsLeft > 0)
                Text(
                  'Resend code in $minutes:$seconds',
                  style: GeoText.body.copyWith(
                    fontSize: 13.5,
                    color: GeoColors.grey,
                  ),
                )
              else
                TextButton(
                  onPressed: _resend,
                  style: TextButton.styleFrom(
                    foregroundColor: GeoColors.text,
                    padding: EdgeInsets.zero,
                  ),
                  child: const Text('Resend code'),
                ),
              TextButton(
                onPressed: _back,
                style: TextButton.styleFrom(foregroundColor: GeoColors.grey),
                child: const Text(
                  'Change number',
                  style: TextStyle(
                    decoration: TextDecoration.underline,
                    decorationColor: GeoColors.grey,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          const SizedBox(height: 24),
          PrimaryPillButton(
            label: 'Verify and continue',
            loading: _busy,
            onPressed: _verify,
          ),
          const SizedBox(height: 16),
          const Center(
            child: LockNote(
              'GEOPOST never asks for this code by call or chat.',
            ),
          ),
        ],
      ),
    );
  }
}

/// Six visual boxes driven by one hidden text field, so paste and SMS
/// code autofill work and screen readers see a single "6-digit code" field.
class _CodeBoxes extends StatelessWidget {
  const _CodeBoxes({
    required this.controller,
    required this.focusNode,
    required this.hasError,
    required this.onCompleted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasError;
  final VoidCallback onCompleted;

  @override
  Widget build(BuildContext context) {
    final code = controller.text;
    final errorColor = Theme.of(context).colorScheme.error;

    // AutofillGroup so the phone can offer the SMS code above the keyboard.
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: Stack(
        children: [
          ExcludeSemantics(
            child: GestureDetector(
              onTap: focusNode.requestFocus,
              child: Row(
                children: [
                  for (var i = 0; i < OtpScreen.codeLength; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 60,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: GeoColors.card,
                          borderRadius: BorderRadius.circular(GeoRadii.field),
                          border: Border.all(
                            color: hasError
                                ? errorColor
                                : focusNode.hasFocus &&
                                      i == code.length.clamp(0, 5)
                                ? GeoColors.ink
                                : GeoColors.stone,
                            width:
                                focusNode.hasFocus &&
                                    i == code.length.clamp(0, 5)
                                ? 1.5
                                : 1,
                          ),
                        ),
                        child: FittedBox(
                          child: Text(
                            i < code.length ? code[i] : '',
                            style: GeoText.input
                                .withWeight(FontWeight.w500)
                                .copyWith(fontSize: 24),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // The real input: invisible, covering the boxes.
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              // Keep the field visible to screen readers ("6-digit code").
              alwaysIncludeSemantics: true,
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                autofocus: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                showCursor: false,
                enableInteractiveSelection: false,
                maxLength: OtpScreen.codeLength,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (value) {
                  if (value.length == OtpScreen.codeLength) onCompleted();
                },
                decoration: const InputDecoration(
                  labelText: '6-digit code',
                  counterText: '',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
