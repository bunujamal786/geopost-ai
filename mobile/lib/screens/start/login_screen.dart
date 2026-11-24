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

/// Log in (docs/design/screens/Login.dc.html). r7: mobile number + "Send
/// code" only (no password). Sign-in goes through [AuthRepository], which is
/// the in-memory demo until Stage 6.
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

  static const residentTitle = 'Enter your mobile number';
  static const residentLine =
      "We'll send a 6-digit code. New here? The same code creates your account.";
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
  late final _mobileField = _FieldValidation(_refresh);
  bool _busy = false;

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _mobile.dispose();
    _mobileField.dispose();
    super.dispose();
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// r7 (owner): one-time code only. The same code signs in an existing
  /// account and creates a new one; there is no password.
  Future<void> _sendCode() async {
    if (_busy || !_mobileField.validate()) return;
    setState(() => _busy = true);
    try {
      await widget.auth.requestOtp(_mobile.text);
      if (mounted) {
        context.push(
          widget.partner ? '${AppRoutes.otp}?as=partner' : AppRoutes.otp,
        );
      }
    } on AuthException catch (error) {
      if (mounted) _message(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
                widget.partner ? 'DELIVERY PARTNER' : 'LOG IN OR SIGN UP',
                style: GeoText.eyebrow,
              ),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(
                  widget.partner
                      ? LoginScreen.partnerTitle
                      : LoginScreen.residentTitle,
                  style: GeoText.display.copyWith(fontSize: 40, height: 1.05),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                widget.partner
                    ? LoginScreen.partnerLine
                    : LoginScreen.residentLine,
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
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _sendCode(),
              ),
              const SizedBox(height: 20),
              PrimaryPillButton(
                label: 'Send code',
                loading: _busy,
                onPressed: _sendCode,
              ),
              const Spacer(),
              const SizedBox(height: 24),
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
