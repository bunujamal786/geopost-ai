import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/build_info.dart';
import '../../app/routes.dart';
import '../../app/session.dart';
import '../../data/demo_data.dart';
import '../../data/house_repository.dart';
import '../../data/household_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';

void _demo(BuildContext context, String what) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text('$what: ${DemoCopy.unavailable}')));

/// Settings (docs/design/screens/Settings.dc.html): account, Language,
/// privacy (entrance alerts, Access activity, Delivery partner access),
/// download/delete (demo), log out. Used with tabs (registered) and from the
/// HomeNew avatar (`/account`, no tabs).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.session,
    required this.languagePath,
    required this.profilePath,
    required this.passwordPath,
    this.choiceError,
  });

  final AppSession session;

  /// Server mode (A2): a failed save of a choice (the switch already shows
  /// the old value again); shown once as a short message.
  final ValueNotifier<String?>? choiceError;

  /// Language route for this context (`/settings/language` or `/account/language`).
  final String languagePath;

  /// Profile details route (`/settings/profile` or `/account/profile`).
  final String profilePath;

  /// Change password route (`/settings/password` or `/account/password`, r8).
  final String passwordPath;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _alerts = true;

  AppSession get _s => widget.session;

  @override
  void initState() {
    super.initState();
    widget.choiceError?.addListener(_showChoiceError);
  }

  @override
  void dispose() {
    widget.choiceError?.removeListener(_showChoiceError);
    super.dispose();
  }

  void _showChoiceError() {
    final text = widget.choiceError?.value;
    if (text == null || !mounted) return;
    widget.choiceError!.value = null;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _toggleDeliveryAccess(bool on) async {
    if (on) {
      _s.giveConsent();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Turn off delivery partner access?'),
        content: const Text(
          'Delivery partners will see your entrance on a map only ("Show on '
          'map"). They cannot open directions in their maps app until you turn '
          'this back on.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep on')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Turn off')),
        ],
      ),
    );
    if (ok == true) _s.withdrawConsent();
  }

  Future<void> _deleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete my account?'),
        content: const Text('Demo: nothing is deleted. In the pilot this removes your account and house record.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true && mounted) _demo(context, 'Delete account');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _s,
      builder: (context, _) {
        final lang = _s.language == AppLanguage.malayalam ? 'മലയാളം' : 'English';
        return ScreenScaffold(
          onBack: context.canPop() ? () => context.pop() : null,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GeoCard(
                radius: GeoRadii.tile,
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: GeoColors.sand, shape: BoxShape.circle, border: Border.all(color: GeoColors.stone)),
                      child: Text(_s.userInitials, style: GeoText.serifSmall.copyWith(fontSize: 20)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_s.userName, style: GeoText.title.copyWith(fontSize: 24)),
                          Text('${_s.maskedMobile} · Owner', style: GeoText.note),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text('ACCOUNT', style: GeoText.eyebrow),
              const SizedBox(height: 8),
              _Group(children: [
                _NavRow(label: 'Profile details', onTap: () => context.push(widget.profilePath)),
                _NavRow(label: 'Change password', onTap: () => context.push(widget.passwordPath)),
                _NavRow(label: 'Language', value: lang, onTap: () => context.push(widget.languagePath)),
              ]),
              const SizedBox(height: 20),
              Text('PRIVACY', style: GeoText.eyebrow),
              const SizedBox(height: 8),
              _Group(children: [
                _SwitchRow(
                  label: 'Entrance opened alerts',
                  hint: 'Tell me when someone opens my entrance',
                  value: _alerts,
                  onChanged: (v) => setState(() => _alerts = v),
                ),
                _SwitchRow(
                  label: 'Delivery partner access',
                  hint: _s.consentGiven
                      ? 'An assigned delivery partner can see your entrance and open directions.'
                      : 'Off: delivery partners see "Show on map" only.',
                  value: _s.consentGiven,
                  onChanged: _toggleDeliveryAccess,
                ),
                _SwitchRow(
                  label: 'Allow calls',
                  hint: _s.callsAllowed
                      ? 'Delivery partners may call you about a parcel. Your number stays hidden.'
                      : 'Off: delivery partners cannot call you.',
                  value: _s.callsAllowed,
                  onChanged: _s.setCallsAllowed,
                ),
                if (_s.registered)
                  _NavRow(label: 'Access activity', onTap: () => context.go(AppRoutes.activity)),
                _NavRow(label: 'Download my data', onTap: () => _demo(context, 'Download my data')),
                _NavRow(label: 'Delete my account', onTap: _deleteAccount, destructive: true),
              ]),
              const SizedBox(height: 20),
              OutlinePillButton(
                label: 'Log out',
                icon: Icons.logout,
                onPressed: () {
                  _s.signOut();
                  context.go(AppRoutes.welcome);
                },
              ),
              const SizedBox(height: 16),
              const BuildLabel(),
              const ServerModeNote(),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => GeoCard(
    radius: GeoRadii.tile,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
          children[i],
        ],
      ],
    ),
  );
}

class _NavRow extends StatelessWidget {
  const _NavRow({required this.label, required this.onTap, this.value, this.destructive = false});

  final String label;
  final String? value;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: value == null ? label : '$label, $value',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: GeoText.label.copyWith(
                    fontSize: 15,
                    color: destructive ? Theme.of(context).colorScheme.error : GeoColors.text,
                  ),
                ),
              ),
              if (value != null) Text(value!, style: GeoText.note.copyWith(fontSize: 13.5)),
              const Icon(Icons.chevron_right, color: GeoColors.grey),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.label, required this.hint, required this.value, required this.onChanged});

  final String label;
  final String hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: GeoText.label.copyWith(fontSize: 15)),
                  Text(hint, style: GeoText.note),
                ],
              ),
            ),
            GeoSwitch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// Profile details, opened from Settings. The name can be edited (demo: kept
/// in memory for this session); the mobile number is shown masked and cannot
/// be changed here.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.session, this.household});

  final AppSession session;

  /// When given, the owner's row in Household (and Member detail) follows
  /// the new name, shown as "Name (You)" (r5 item 9).
  final HouseholdRepository? household;

  static const mobileNote =
      'Your mobile number is how you sign in. It cannot be changed here.';

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.session.userName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  static String? _validateName(String? v) {
    final n = (v ?? '').trim();
    if (n.isEmpty) return 'Enter your name.';
    if (n.length > 60) return 'Use 60 letters or fewer.';
    return null;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final name = _name.text.trim();
    widget.session.setUserName(name);
    final household = widget.household;
    if (household != null) {
      for (final owner in household.members.where((m) => m.isOwner)) {
        // Empty mobile keeps the number; owner relation/access are ignored.
        try {
          await household.updateMember(owner.id, name: name, mobile: '', relation: owner.relation, access: owner.access);
        } on HouseholdException catch (e) {
          // Server mode (A2): the household row keeps the old name.
          if (!mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(e.message)));
          return;
        }
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Name saved.')));
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      onBack: () => context.pop(),
      backLabel: 'Back to Settings',
      fillViewport: true,
      // The resident's own name: the phone may offer it. Nothing is saved
      // to the phone's autofill.
      body: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('ACCOUNT', style: GeoText.eyebrow),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text('Profile details', style: GeoText.headline.copyWith(fontSize: 34)),
            ),
            const SizedBox(height: 18),
            Text('Your name', style: GeoText.label),
            const SizedBox(height: 8),
            TextFormField(
              key: const ValueKey('profile-name'),
              controller: _name,
              autofillHints: const [AutofillHints.name],
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _save(),
              validator: _validateName,
              style: GeoText.input,
            ),
            const SizedBox(height: 18),
            Text('Mobile number', style: GeoText.label),
            const SizedBox(height: 8),
            Semantics(
              label: 'Mobile number, hidden for privacy. Cannot be changed here.',
              excludeSemantics: true,
              child: GeoCard(
                radius: GeoRadii.tile,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.session.maskedMobile,
                        key: const ValueKey('profile-mobile'),
                        style: GeoText.input,
                      ),
                    ),
                    const Icon(Icons.lock_outline, size: 20, color: GeoColors.grey),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            const LockNote(ProfileScreen.mobileNote),
            const Spacer(),
            const SizedBox(height: 16),
            PrimaryPillButton(label: 'Save', onPressed: _save),
          ],
        ),
      ),
      ),
    );
  }
}

/// Language (docs/design/screens/Language.dc.html), opened from Settings.
class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key, required this.session});

  final AppSession session;

  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  late AppLanguage _choice = widget.session.language;

  @override
  Widget build(BuildContext context) {
    Widget option(AppLanguage lang, String name, String sub) {
      final on = _choice == lang;
      return Semantics(
        button: true,
        selected: on,
        inMutuallyExclusiveGroup: true,
        label: '$name. $sub',
        excludeSemantics: true,
        onTap: () => setState(() => _choice = lang),
        child: GeoCard(
          radius: GeoRadii.tile,
          padding: const EdgeInsets.all(16),
          onTap: () => setState(() => _choice = lang),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: GeoText.title.copyWith(fontSize: 24)),
                    Text(sub, style: GeoText.note),
                  ],
                ),
              ),
              Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, color: on ? GeoColors.ink : GeoColors.grey),
            ],
          ),
        ),
      );
    }

    return ScreenScaffold(
      onBack: () => context.pop(),
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('LANGUAGE', style: GeoText.eyebrow),
          const SizedBox(height: 8),
          Semantics(header: true, child: Text('Choose your language', style: GeoText.headline.copyWith(fontSize: 34))),
          Text('നിങ്ങളുടെ ഭാഷ തിരഞ്ഞെടുക്കുക', style: GeoText.bodyGrey),
          const SizedBox(height: 18),
          option(AppLanguage.english, 'English', 'Use the app in English'),
          const SizedBox(height: 12),
          option(AppLanguage.malayalam, 'മലയാളം', 'Malayalam · ആപ്പ് മലയാളത്തിൽ ഉപയോഗിക്കുക'),
          const SizedBox(height: 14),
          const LockNote(
            'You can change the language later in Settings. Names and addresses '
            'stay in the language you type them in.',
          ),
          const Spacer(),
          const SizedBox(height: 16),
          PrimaryPillButton(
            label: 'Save',
            onPressed: () {
              widget.session.setLanguage(_choice);
              context.pop();
            },
          ),
        ],
      ),
    );
  }
}

/// Report a wrong location (docs/design/screens/ReportWrong.dc.html), from
/// the House ID card. Goes to the pilot team only (demo: stored in memory).
class ReportWrongScreen extends StatefulWidget {
  const ReportWrongScreen({super.key, required this.household, required this.houses});

  final HouseholdRepository household;
  final HouseRepository houses;

  @override
  State<ReportWrongScreen> createState() => _ReportWrongScreenState();
}

class _ReportWrongScreenState extends State<ReportWrongScreen> {
  String? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    try {
      await widget.household.reportWrongLocation(reason: _reason!, note: _note.text);
    } on HouseholdException catch (e) {
      // Server mode (A2): reports are not on the server yet; nothing sent.
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Report sent to the pilot team (demo: kept on this device).')),
    );
    context.canPop() ? context.pop() : context.go(AppRoutes.houseId);
  }

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      onBack: () => context.canPop() ? context.pop() : context.go(AppRoutes.houseId),
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.houses.house.name.toUpperCase(), style: GeoText.eyebrow),
          const SizedBox(height: 8),
          Semantics(header: true, child: Text('Report a wrong location', style: GeoText.headline.copyWith(fontSize: 34))),
          const SizedBox(height: 6),
          Text(
            'Tell us what went wrong. A pilot team member will check your entrance.',
            style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
          ),
          const SizedBox(height: 16),
          Semantics(
            label: 'What went wrong',
            container: true,
            child: Column(
              children: [
                for (final r in wrongLocationReasons) ...[
                  GeoCard(
                    radius: GeoRadii.field,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    onTap: () => setState(() => _reason = r),
                    semanticLabel: r,
                    child: Row(
                      children: [
                        Icon(_reason == r ? Icons.radio_button_checked : Icons.radio_button_off,
                            color: _reason == r ? GeoColors.ink : GeoColors.grey),
                        const SizedBox(width: 12),
                        Expanded(child: Text(r, style: GeoText.body.copyWith(fontSize: 14.5))),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text('Anything we should know? (optional)', style: GeoText.label),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            maxLines: 3,
            maxLength: 300,
            style: GeoText.input,
            decoration: const InputDecoration(hintText: 'For example, the gate is on the other lane'),
          ),
          const SizedBox(height: 6),
          const LockNote(
            'Your report goes to the pilot team only. Your entrance stays hidden '
            'from everyone else while it is checked.',
          ),
          const Spacer(),
          const SizedBox(height: 16),
          PrimaryPillButton(label: 'Send report', onPressed: _reason == null ? null : _send),
        ],
      ),
    );
  }
}
