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

/// Log in (docs/design/screens/Login.dc.html). UI only: sign-in goes through
/// [AuthRepository], which is the in-memory demo until Stage 6.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.auth,
    required this.session,
    this.partner = false,
  });

  final AuthRepository auth;
  final AppSession session;

  /// Delivery-partner sign-in: after sign-in go straight to DeliveryList
  /// (no Consent, no HomeNew).
  final bool partner;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

/// When a field may show its error: never on first open; after the user
/// types in it and leaves it; or after a submit. Once a field has been
/// validated it re-validates as the user types, so a fixed error clears.
class _FieldValidation {
  _FieldValidation(this._onChanged) {
    focusNode.addListener(_onFocusChange);
  }

  final VoidCallback _onChanged;
  final key = GlobalKey<FormFieldState<String>>();
  final focusNode = FocusNode();
  bool _typed = false;
  AutovalidateMode mode = AutovalidateMode.disabled;

  void markTyped() => _typed = true;

  /// Switches to live validation and validates now.
  bool validate() {
    if (mode != AutovalidateMode.onUserInteraction) {
      mode = AutovalidateMode.onUserInteraction;
      _onChanged();
    }
    return key.currentState?.validate() ?? false;
  }

  void _onFocusChange() {
    if (!focusNode.hasFocus && _typed) validate();
  }

  void dispose() => focusNode.dispose();
}

class _LoginScreenState extends State<LoginScreen> {
  final _mobile = TextEditingController();
  final _password = TextEditingController();
  late final _mobileField = _FieldValidation(_refresh);
  late final _passwordField = _FieldValidation(_refresh);
  bool _showPassword = false;
  bool _busy = false;

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _mobile.dispose();
    _password.dispose();
    _mobileField.dispose();
    _passwordField.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on AuthException catch (error) {
      if (mounted) _message(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _logIn() {
    // Validate both (no short-circuit) so every error shows at once.
    final mobileOk = _mobileField.validate();
    final passwordOk = _passwordField.validate();
    if (!mobileOk || !passwordOk) return;
    _run(() async {
      await widget.auth.signInWithPassword(
        mobile: _mobile.text,
        password: _password.text,
      );
      if (!mounted) return;
      if (widget.partner) {
        widget.session.startDeliveryPartner();
        context.go(AppRoutes.deliveryList);
        return;
      }
      // FLOW.md: Consent comes before the first Home.
      context.go(
        !widget.session.consentGiven
            ? AppRoutes.consent
            : widget.session.registered
            ? AppRoutes.home
            : AppRoutes.homeNew,
      );
    });
  }

  void _logInWithCode() {
    // Only the mobile number is needed to send a code.
    if (!_mobileField.validate()) return;
    _run(() async {
      await widget.auth.requestOtp(_mobile.text);
      if (mounted) {
        context.push(
          widget.partner ? '${AppRoutes.otp}?as=partner' : AppRoutes.otp,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      fillViewport: true,
      // The resident's or partner's own sign-in: the phone may offer its
      // saved number. The app never asks Android to save new autofill data.
      body: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Form(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 28),
              Text(
                widget.partner ? 'DELIVERY PARTNER' : 'LOG IN',
                style: GeoText.eyebrow,
              ),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(
                  widget.partner ? 'Delivery partner sign in' : 'Welcome home',
                  style: GeoText.display.copyWith(
                    fontSize: widget.partner ? 40 : 46,
                    height: 1.05,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                widget.partner
                    ? 'Use the mobile number your delivery company registered for you.'
                    : 'Use the mobile number you registered your house with.',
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
              _FieldLabel('Mobile number'),
              const SizedBox(height: 8),
              MobileNumberField(
                fieldKey: _mobileField.key,
                focusNode: _mobileField.focusNode,
                autovalidateMode: _mobileField.mode,
                onChanged: (_) => _mobileField.markTyped(),
                controller: _mobile,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 16),
              _FieldLabel('Password'),
              const SizedBox(height: 8),
              TextFormField(
                key: _passwordField.key,
                focusNode: _passwordField.focusNode,
                autovalidateMode: _passwordField.mode,
                onChanged: (_) => _passwordField.markTyped(),
                controller: _password,
                obscureText: !_showPassword,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _logIn(),
                style: GeoText.input,
                decoration: InputDecoration(
                  hintText: 'Enter your password',
                  contentPadding: const EdgeInsets.fromLTRB(16, 17, 8, 17),
                  suffixIcon: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Semantics(
                      button: true,
                      label: _showPassword ? 'Hide password' : 'Show password',
                      excludeSemantics: true,
                      child: TextButton(
                        onPressed: () =>
                            setState(() => _showPassword = !_showPassword),
                        style: TextButton.styleFrom(
                          foregroundColor: GeoColors.grey,
                        ),
                        child: Text(_showPassword ? 'Hide' : 'Show'),
                      ),
                    ),
                  ),
                ),
                validator: (value) => (value == null || value.isEmpty)
                    ? 'Enter your password.'
                    : null,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () =>
                      _message('Password reset: ${DemoCopy.unavailable}'),
                  style: TextButton.styleFrom(foregroundColor: GeoColors.grey),
                  child: const Text(
                    'Forgot password?',
                    style: TextStyle(
                      decoration: TextDecoration.underline,
                      decorationColor: GeoColors.grey,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              PrimaryPillButton(
                label: 'Log in',
                loading: _busy,
                onPressed: _logIn,
              ),
              const SizedBox(height: 12),
              OutlinePillButton(
                label: 'Log in with a one-time code',
                icon: Icons.smartphone_outlined,
                onPressed: _busy ? null : _logInWithCode,
              ),
              const Spacer(),
              const SizedBox(height: 24),
              // Residents only: partners do not register a house.
              if (!widget.partner)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'New to GEOPOST?',
                      style: GeoText.body.copyWith(
                        fontSize: 14,
                        color: GeoColors.grey,
                      ),
                    ),
                    TextButton(
                      // New residents verify their mobile first (FLOW.md:
                      // Login -> Otp -> Consent -> HomeNew -> registration).
                      onPressed: _busy ? null : _logInWithCode,
                      child: Text(
                        'Register your home',
                        style: GeoText.label
                            .withWeight(FontWeight.w600)
                            .copyWith(
                              fontSize: 14,
                              decoration: TextDecoration.underline,
                            ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 4),
              const Center(
                child: LockNote(
                  'Your house location is never shown to anyone without your '
                  'permission.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: GeoText.label);
}

/// +91 mobile number field from the Login and AddMember designs.
class MobileNumberField extends StatelessWidget {
  const MobileNumberField({
    super.key,
    required this.controller,
    this.fieldKey,
    this.textInputAction,
    this.focusNode,
    this.autovalidateMode = AutovalidateMode.disabled,
    this.onChanged,
    this.validator = validateIndianMobile,
    this.privateEntry = false,
  });

  final TextEditingController controller;
  final GlobalKey<FormFieldState<String>>? fieldKey;
  final TextInputAction? textInputAction;
  final FocusNode? focusNode;

  /// Disabled by default: errors appear only when the owner validates.
  final AutovalidateMode autovalidateMode;
  final ValueChanged<String>? onChanged;

  /// Required Indian mobile by default (Login). Add member passes an
  /// optional-number validator instead.
  final FormFieldValidator<String> validator;

  /// True for someone else's number (Add member, Edit member): no autofill
  /// hint, no suggestions, no autocorrect and no keyboard learning.
  final bool privateEntry;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      autovalidateMode: autovalidateMode,
      onChanged: onChanged,
      keyboardType: TextInputType.phone,
      textInputAction: textInputAction,
      autofillHints: privateEntry ? null : const [AutofillHints.telephoneNumberNational],
      enableSuggestions: !privateEntry,
      autocorrect: !privateEntry,
      enableIMEPersonalizedLearning: !privateEntry,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(10),
      ],
      style: GeoText.input,
      decoration: InputDecoration(
        hintText: '98765 43210',
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        prefixIcon: Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.fromLTRB(16, 0, 14, 0),
          decoration: const BoxDecoration(
            border: Border(right: BorderSide(color: GeoColors.stone)),
          ),
          child: Text('+91', style: GeoText.input.withWeight(FontWeight.w500)),
        ),
        prefixIconConstraints: const BoxConstraints(minHeight: 24),
      ),
      validator: validator,
    );
  }
}
