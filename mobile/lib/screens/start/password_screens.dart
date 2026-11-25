import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/auth_repository.dart';
import '../../data/household_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'login_screen.dart' show PasswordField, goAfterSignIn;

/// Live checklist under a new password (r8): each rule with an icon and a
/// word, never colour alone.
class PasswordChecklist extends StatelessWidget {
  const PasswordChecklist({super.key, required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('password-checklist'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (label, ok) in PasswordRules.check(password))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: MergeSemantics(
              child: Row(
                children: [
                  Icon(
                    ok ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 18,
                    color: ok ? GeoColors.verifiedFg : GeoColors.grey,
                    semanticLabel: ok ? 'Done' : 'Not yet',
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(label, style: GeoText.note.copyWith(color: GeoColors.text))),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// New password + Confirm, with the checklist and "Passwords don't match".
/// [onChanged] reports whether both are valid. Used by Create your account,
/// Set a new password, Set your password and Change password.
class NewPasswordFields extends StatefulWidget {
  const NewPasswordFields({
    super.key,
    required this.password,
    required this.confirm,
    required this.onChanged,
    this.newLabel = 'Create password',
  });

  final TextEditingController password;
  final TextEditingController confirm;
  final VoidCallback onChanged;
  final String newLabel;

  static bool valid(String password, String confirm) => PasswordRules.ok(password) && password == confirm;

  @override
  State<NewPasswordFields> createState() => _NewPasswordFieldsState();
}

class _NewPasswordFieldsState extends State<NewPasswordFields> {
  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.password.text;
    final c = widget.confirm.text;
    final mismatch = c.isNotEmpty && p != c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.newLabel, style: GeoText.label),
        const SizedBox(height: 8),
        PasswordField(
          key: const ValueKey('new-password'),
          controller: widget.password,
          hint: 'Choose a password',
          autofillHint: AutofillHints.newPassword,
          textInputAction: TextInputAction.next,
          onChanged: (_) => _changed(),
        ),
        PasswordChecklist(password: p),
        const SizedBox(height: 16),
        Text('Confirm password', style: GeoText.label),
        const SizedBox(height: 8),
        PasswordField(
          key: const ValueKey('confirm-password'),
          controller: widget.confirm,
          hint: 'Type it again',
          autofillHint: AutofillHints.newPassword,
          textInputAction: TextInputAction.done,
          onChanged: (_) => _changed(),
        ),
        if (mismatch) ...[
          const SizedBox(height: 6),
          Text(
            AuthCopy.mismatch,
            key: const ValueKey('password-mismatch'),
            style: GeoText.note.copyWith(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    );
  }
}

/// "Create your account" (r8 sign-up, after the code): Your name, Create
/// password, Confirm password. "Create account" is disabled until the name
/// is filled, the rules pass and both passwords match. The name becomes the
/// Profile name. Then Consent -> HomeNew.
class CreateAccountDetailsScreen extends StatefulWidget {
  const CreateAccountDetailsScreen({
    super.key,
    required this.auth,
    required this.session,
    this.household,
  });

  final AuthRepository auth;
  final AppSession session;

  /// The owner's row in Household follows the name (as since r5).
  final HouseholdRepository? household;

  static const title = 'Create your account';

  @override
  State<CreateAccountDetailsScreen> createState() => _CreateAccountDetailsScreenState();
}

class _CreateAccountDetailsScreenState extends State<CreateAccountDetailsScreen> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _ready => _name.text.trim().isNotEmpty && NewPasswordFields.valid(_password.text, _confirm.text);

  Future<void> _create() async {
    if (!_ready || _busy) return;
    setState(() => _busy = true);
    try {
      final name = _name.text.trim();
      await widget.auth.createAccount(name: name, password: _password.text);
      _password.clear();
      _confirm.clear();
      widget.session.setUserName(name);
      final household = widget.household;
      if (household != null) {
        for (final owner in household.members.where((m) => m.isOwner)) {
          await household.updateMember(owner.id, name: name, mobile: '', relation: owner.relation, access: owner.access);
        }
      }
      if (mounted) context.go(AppRoutes.consent);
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
      fillViewport: true,
      // The resident's own new account: the phone may suggest a strong
      // password; the app never asks Android to save.
      body: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Text('NEW ACCOUNT', style: GeoText.eyebrow),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text(CreateAccountDetailsScreen.title, style: GeoText.display.copyWith(fontSize: 36, height: 1.05)),
            ),
            const SizedBox(height: 10),
            Text('Your number is checked. Add your name and choose a password.', style: GeoText.bodyGrey),
            const SizedBox(height: 22),
            Text('Your name', style: GeoText.label),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('signup-name'),
              controller: _name,
              autofillHints: const [AutofillHints.name],
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              style: GeoText.input,
              decoration: const InputDecoration(hintText: 'As you want it shown'),
            ),
            const SizedBox(height: 16),
            NewPasswordFields(password: _password, confirm: _confirm, onChanged: () => setState(() {})),
            const Spacer(),
            const SizedBox(height: 20),
            PrimaryPillButton(label: 'Create account', loading: _busy, onPressed: _ready ? _create : null),
            const SizedBox(height: 12),
            const Center(child: LockNote('Your password is never shown to anyone, including GEOPOST.')),
          ],
        ),
      ),
    );
  }
}

/// "Set a new password" (r8 Forgot password, after the code) or, for a
/// first-time delivery partner, "Set your password". New + Confirm with the
/// same rules and checklist (autofill newPassword). Then "Password changed"
/// and the person is signed in: Home (resident) or Today (partner).
class NewPasswordScreen extends StatefulWidget {
  const NewPasswordScreen({
    super.key,
    required this.auth,
    required this.session,
    this.purpose = AuthPurpose.reset,
    this.partner = false,
  });

  final AuthRepository auth;
  final AppSession session;

  /// reset or setup (first-time partner).
  final AuthPurpose purpose;
  final bool partner;

  static const changed = 'Password changed';
  static const resetTitle = 'Set a new password';
  static const setupTitle = 'Set your password';

  @override
  State<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends State<NewPasswordScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  bool get _setup => widget.purpose == AuthPurpose.setup;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _ready => NewPasswordFields.valid(_password.text, _confirm.text);

  Future<void> _save() async {
    if (!_ready || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.auth.setNewPassword(_password.text);
      _password.clear();
      _confirm.clear();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      goAfterSignIn(context, widget.session, partner: widget.partner);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(_setup ? 'Password set' : NewPasswordScreen.changed)));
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
      fillViewport: true,
      body: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Text(widget.partner ? 'DELIVERY PARTNER' : 'PASSWORD', style: GeoText.eyebrow),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text(
                _setup ? NewPasswordScreen.setupTitle : NewPasswordScreen.resetTitle,
                style: GeoText.display.copyWith(fontSize: 36, height: 1.05),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _setup
                  ? 'Your number is checked. Choose the password you will use to sign in.'
                  : 'Your number is checked. Choose a password you have not used here before.',
              style: GeoText.bodyGrey,
            ),
            const SizedBox(height: 22),
            NewPasswordFields(
              password: _password,
              confirm: _confirm,
              newLabel: _setup ? 'Create password' : 'New password',
              onChanged: () => setState(() {}),
            ),
            const Spacer(),
            const SizedBox(height: 20),
            PrimaryPillButton(
              label: _setup ? 'Set password' : 'Save new password',
              loading: _busy,
              onPressed: _ready ? _save : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings > "Change password" (r8; r4 had removed it): Current password,
/// New and Confirm with the same rules and checklist. "Change password"
/// stays disabled until the current one is filled, the rules pass and both
/// new passwords match. Success: "Password changed" and back to Settings.
/// Demo: any current password of 8+ characters is accepted.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key, required this.auth});

  final AuthRepository auth;

  static const title = 'Change password';
  static const changed = NewPasswordScreen.changed;

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  /// "Your current password is not right." under the current field.
  String? _currentError;

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool get _ready => _current.text.isNotEmpty && NewPasswordFields.valid(_password.text, _confirm.text);

  Future<void> _change() async {
    if (!_ready || _busy) return;
    setState(() {
      _busy = true;
      _currentError = null;
    });
    try {
      await widget.auth.changePassword(current: _current.text, newPassword: _password.text);
      _current.clear();
      _password.clear();
      _confirm.clear();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppRoutes.settings);
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text(ChangePasswordScreen.changed)));
    } on AuthException catch (e) {
      if (mounted) setState(() => _currentError = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      onBack: () => context.canPop() ? context.pop() : context.go(AppRoutes.settings),
      backLabel: 'Back to Settings',
      fillViewport: true,
      // The resident's own password: the phone may fill the current one and
      // suggest a new one. The app never asks Android to save.
      body: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('ACCOUNT', style: GeoText.eyebrow),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text(ChangePasswordScreen.title, style: GeoText.headline.copyWith(fontSize: 34)),
            ),
            const SizedBox(height: 18),
            Text('Current password', style: GeoText.label),
            const SizedBox(height: 8),
            PasswordField(
              key: const ValueKey('current-password'),
              controller: _current,
              hint: 'Your password now',
              autofillHint: AutofillHints.password,
              textInputAction: TextInputAction.next,
              onChanged: (_) => setState(() => _currentError = null),
            ),
            if (_currentError != null) ...[
              const SizedBox(height: 6),
              Semantics(
                liveRegion: true,
                child: Text(
                  _currentError!,
                  key: const ValueKey('current-password-error'),
                  style: GeoText.note.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
            const SizedBox(height: 16),
            NewPasswordFields(
              password: _password,
              confirm: _confirm,
              newLabel: 'New password',
              onChanged: () => setState(() {}),
            ),
            const Spacer(),
            const SizedBox(height: 20),
            PrimaryPillButton(
              label: ChangePasswordScreen.title,
              loading: _busy,
              onPressed: _ready ? _change : null,
            ),
            const SizedBox(height: 12),
            const Center(child: LockNote('Your password is never shown to anyone, including GEOPOST.')),
          ],
        ),
      ),
    );
  }
}
