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

/// Where a signed-in resident goes (FLOW.md): Consent first if this phone
/// has no consent yet, then Home (registered) or HomeNew. A partner goes to
/// Today (DeliveryList) and the mode is remembered.
void goAfterSignIn(BuildContext context, AppSession session, {bool partner = false}) {
  if (partner) {
    session.startDeliveryPartner();
    context.go(AppRoutes.deliveryList);
    return;
  }
  context.go(
    !session.consentGiven
        ? AppRoutes.consent
        : session.registered
        ? AppRoutes.home
        : AppRoutes.homeNew,
  );
}

/// Log in (r8, owner-approved standard design): mobile + password with
/// Show/Hide, "Log in", "Forgot password?", "Log in with OTP instead" and
/// (residents only) "New here? Create account". Partner mode: title
/// "Delivery partner sign in", no Create account; "First time? Set your
/// password" instead. Sign-in goes through
/// [AuthRepository] (in-memory demo until the backend).
///
/// The password is never logged, never put in a route and never stored.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.auth,
    required this.session,
    this.partner = false,
  });

  final AuthRepository auth;
  final AppSession session;

  /// Delivery-partner sign-in: goes to Today (no Consent, no HomeNew).
  final bool partner;

  static const residentTitle = 'Log in';
  static const residentEyebrow = 'WELCOME BACK';
  static const partnerTitle = 'Delivery partner sign in';
  static const partnerLine = 'Only partners added by your hub can sign in.';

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
  bool _busy = false;

  /// "Wrong mobile number or password." (never says which).
  String? _loginError;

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
    setState(() {
      _busy = true;
      _loginError = null;
    });
    try {
      await action();
    } on AuthException catch (error) {
      if (mounted) setState(() => _loginError = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
        partner: widget.partner,
      );
      _password.clear(); // nothing kept on screen either
      if (mounted) goAfterSignIn(context, widget.session, partner: widget.partner);
    });
  }

  void _logInWithOtp() {
    // Only the mobile number is needed to send a code.
    if (!_mobileField.validate()) return;
    _run(() async {
      await widget.auth.requestOtp(_mobile.text, partner: widget.partner);
      if (mounted) context.push(AppRoutes.otpFor(AuthPurpose.login, partner: widget.partner));
    });
  }

  Widget _link(String text, VoidCallback onPressed, {Key? key}) => TextButton(
    key: key,
    onPressed: _busy ? null : onPressed,
    style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: GeoColors.text),
    child: Text(
      text,
      style: GeoText.label.copyWith(fontSize: 14, decoration: TextDecoration.underline),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final partner = widget.partner;
    return ScreenScaffold(
      fillViewport: true,
      // The resident's or partner's own sign-in: the phone may offer its
      // saved number and password. The app never asks Android to save.
      body: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Form(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 28),
              Text(partner ? 'DELIVERY PARTNER' : LoginScreen.residentEyebrow, style: GeoText.eyebrow),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(
                  partner ? LoginScreen.partnerTitle : LoginScreen.residentTitle,
                  style: GeoText.display.copyWith(fontSize: 40, height: 1.05),
                ),
              ),
              if (partner) ...[
                const SizedBox(height: 10),
                Text(LoginScreen.partnerLine, style: GeoText.bodyGrey.copyWith(height: 1.45)),
              ],
              if (widget.auth.isDemo) ...[
                const SizedBox(height: 20),
                const DemoNotice(title: 'Demo sign-in', text: DemoCopy.signInNotice),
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
              PasswordField(
                fieldKey: _passwordField.key,
                focusNode: _passwordField.focusNode,
                autovalidateMode: _passwordField.mode,
                onChanged: (_) => _passwordField.markTyped(),
                controller: _password,
                hint: 'Enter your password',
                autofillHint: AutofillHints.password,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _logIn(),
                validator: (v) => (v ?? '').isEmpty ? AuthCopy.enterPassword : null,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: _link(
                  'Forgot password?',
                  () => context.push(partner ? '${AppRoutes.resetPassword}?as=partner' : AppRoutes.resetPassword),
                ),
              ),
              if (_loginError != null) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _loginError!,
                    key: const ValueKey('login-error'),
                    style: GeoText.note.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              PrimaryPillButton(label: 'Log in', loading: _busy, onPressed: _logIn),
              const SizedBox(height: 12),
              OutlinePillButton(
                label: 'Log in with OTP instead',
                icon: Icons.smartphone_outlined,
                onPressed: _busy ? null : _logInWithOtp,
              ),
              const Spacer(),
              const SizedBox(height: 16),
              // Partners never sign up themselves: a first-time partner
              // (added by the hub) only sets a password after a code.
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: partner
                    ? [
                        Text('First time?', style: GeoText.body.copyWith(fontSize: 14, color: GeoColors.grey)),
                        _link(
                          'Set your password',
                          () => context.push(AppRoutes.partnerSetup),
                          key: const ValueKey('login-partner-setup'),
                        ),
                      ]
                    : [
                        Text('New here?', style: GeoText.body.copyWith(fontSize: 14, color: GeoColors.grey)),
                        _link('Create account', () => context.push(AppRoutes.signup), key: const ValueKey('login-create-account')),
                      ],
              ),
              const SizedBox(height: 4),
              const Center(
                child: LockNote('Your house location is never shown to anyone without your permission.'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Password field with a 48 px Show/Hide button. Never logged; no
/// suggestions, autocorrect or keyboard learning.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.hint,
    required this.autofillHint,
    this.fieldKey,
    this.focusNode,
    this.autovalidateMode = AutovalidateMode.disabled,
    this.onChanged,
    this.validator,
    this.textInputAction,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;

  /// AutofillHints.password (log in) or AutofillHints.newPassword (create).
  final String autofillHint;
  final GlobalKey<FormFieldState<String>>? fieldKey;
  final FocusNode? focusNode;
  final AutovalidateMode autovalidateMode;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: widget.fieldKey,
      focusNode: widget.focusNode,
      autovalidateMode: widget.autovalidateMode,
      onChanged: widget.onChanged,
      controller: widget.controller,
      obscureText: !_show,
      enableSuggestions: false,
      autocorrect: false,
      enableIMEPersonalizedLearning: false,
      keyboardType: TextInputType.visiblePassword,
      autofillHints: [widget.autofillHint],
      textInputAction: widget.textInputAction,
      onFieldSubmitted: widget.onSubmitted,
      style: GeoText.input,
      decoration: InputDecoration(
        hintText: widget.hint,
        contentPadding: const EdgeInsets.fromLTRB(16, 17, 8, 17),
        suffixIcon: Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Semantics(
            button: true,
            label: _show ? 'Hide password' : 'Show password',
            excludeSemantics: true,
            child: TextButton(
              onPressed: () => setState(() => _show = !_show),
              style: TextButton.styleFrom(
                foregroundColor: GeoColors.grey,
                minimumSize: const Size(48, 48),
              ),
              child: Text(_show ? 'Hide' : 'Show'),
            ),
          ),
        ),
      ),
      validator: widget.validator,
    );
  }
}

/// Mobile number + "Send code" (r8): Create account, Reset password and the
/// first-time partner set-up share this screen. Only the purpose word goes
/// in the next route, never the number.
class SendCodeScreen extends StatefulWidget {
  const SendCodeScreen({
    super.key,
    required this.auth,
    required this.purpose,
    this.partner = false,
  });

  final AuthRepository auth;
  final AuthPurpose purpose;
  final bool partner;

  static String titleFor(AuthPurpose p) => switch (p) {
    AuthPurpose.signup => 'Create account',
    AuthPurpose.reset => 'Reset password',
    AuthPurpose.setup => 'Set your password',
    AuthPurpose.login => 'Log in with OTP',
  };

  static String lineFor(AuthPurpose p) => switch (p) {
    AuthPurpose.signup => "We'll send a 6-digit code to check this number is yours.",
    AuthPurpose.reset => "We'll send a 6-digit code. Then you choose a new password.",
    AuthPurpose.setup => 'First time? Use the number your hub added. We send a code, then you choose a password.',
    AuthPurpose.login => "We'll send a 6-digit code.",
  };

  @override
  State<SendCodeScreen> createState() => _SendCodeScreenState();
}

class _SendCodeScreenState extends State<SendCodeScreen> {
  final _mobile = TextEditingController();
  late final _field = _FieldValidation(() {
    if (mounted) setState(() {});
  });
  bool _busy = false;

  @override
  void dispose() {
    _mobile.dispose();
    _field.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || !_field.validate()) return;
    setState(() => _busy = true);
    try {
      await widget.auth.requestOtp(_mobile.text, purpose: widget.purpose, partner: widget.partner);
      if (mounted) context.push(AppRoutes.otpFor(widget.purpose, partner: widget.partner));
    } on AuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      onBack: () => context.canPop() ? context.pop() : context.go(AppRoutes.welcome),
      backLabel: 'Back',
      fillViewport: true,
      body: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Form(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              Text(widget.partner ? 'DELIVERY PARTNER' : 'MOBILE NUMBER', style: GeoText.eyebrow),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(
                  SendCodeScreen.titleFor(widget.purpose),
                  style: GeoText.display.copyWith(fontSize: 40, height: 1.05),
                ),
              ),
              const SizedBox(height: 10),
              Text(SendCodeScreen.lineFor(widget.purpose), style: GeoText.bodyGrey.copyWith(height: 1.45)),
              if (widget.auth.isDemo) ...[
                const SizedBox(height: 20),
                const DemoNotice(title: 'Demo sign-in', text: DemoCopy.signInNotice),
              ],
              const SizedBox(height: 24),
              _FieldLabel('Mobile number'),
              const SizedBox(height: 8),
              MobileNumberField(
                fieldKey: _field.key,
                focusNode: _field.focusNode,
                autovalidateMode: _field.mode,
                onChanged: (_) => _field.markTyped(),
                controller: _mobile,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _send(),
              ),
              const SizedBox(height: 20),
              PrimaryPillButton(label: 'Send code', loading: _busy, onPressed: _send),
              const Spacer(),
              const SizedBox(height: 16),
              const Center(child: LockNote('GEOPOST never asks for this code by call or chat.')),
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
    this.onSubmitted,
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

  /// Keyboard "done" (Login: sends the code).
  final ValueChanged<String>? onSubmitted;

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
      onFieldSubmitted: onSubmitted,
      autofillHints: privateEntry
          ? null
          : const [AutofillHints.telephoneNumberNational],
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
