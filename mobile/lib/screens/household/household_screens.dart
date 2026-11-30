import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/auth_repository.dart';
import '../../data/house_repository.dart';
import '../../data/household_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';
import '../start/consent_screen.dart';
import '../start/login_screen.dart' show MobileNumberField;

/// Household (docs/design/screens/Household.dc.html) and, when only the
/// owner is linked, its empty state (HouseholdEmpty.dc.html, "Only you so far").
class HouseholdScreen extends StatelessWidget {
  const HouseholdScreen({super.key, required this.household, required this.houses});

  final HouseholdRepository household;
  final HouseRepository houses;

  static const emptyLine = 'Only you so far.';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: household,
      builder: (context, _) {
        final members = household.members;
        final onlyOwner = members.length <= 1;
        final house = houses.house;
        return ScreenScaffold(
          onBack: () => context.go(AppRoutes.houseId),
          backLabel: 'Back to House ID',
          trailing: RoundIconButton(
            icon: Icons.schedule,
            label: 'Access activity',
            onPressed: () => context.go(AppRoutes.activity),
          ),
          fillViewport: true,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${house.name.toUpperCase()} · ${house.houseId}', style: GeoText.eyebrow),
              const SizedBox(height: 8),
              Semantics(header: true, child: Text('Household', style: GeoText.headline)),
              const SizedBox(height: 6),
              Text(
                onlyOwner ? emptyLine : '${members.length} people are linked to this address.',
                style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
              ),
              const SizedBox(height: 16),
              GeoCard(
                radius: GeoRadii.tile,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                child: Column(
                  children: [
                    for (var i = 0; i < members.length; i++) ...[
                      if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                      _MemberRow(
                        member: members[i],
                        onTap: () => context.go(AppRoutes.member(members[i].id)),
                      ),
                    ],
                  ],
                ),
              ),
              if (onlyOwner) ...[
                const SizedBox(height: 12),
                DashedBorder(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.group_add_outlined, size: 20, color: GeoColors.text),
                            const SizedBox(width: 8),
                            Text('Add your family', style: GeoText.label.copyWith(fontSize: 15)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Add spouse, children or parents so they can show the House '
                          'ID too. You choose what each person can see.',
                          style: GeoText.note.copyWith(fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              const LockNote(
                'Phone numbers are masked. Only the owner can share the house ID '
                'or change the entrance.',
              ),
              const Spacer(),
              const SizedBox(height: 16),
              PrimaryPillButton(
                label: 'Add a member',
                icon: Icons.person_add_alt,
                onPressed: () => context.go(AppRoutes.addMember),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.initials, {this.size = 44});

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: GeoColors.sand,
      shape: BoxShape.circle,
      border: Border.all(color: GeoColors.stone),
    ),
    child: Text(initials, style: GeoText.serifSmall.copyWith(fontSize: size * 0.38)),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.status);

  final MemberStatus status;

  @override
  Widget build(BuildContext context) {
    final active = status == MemberStatus.active;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: active ? GeoColors.verifiedBg : GeoColors.sand,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        active ? 'Active' : 'Invited',
        style: GeoText.chip.copyWith(color: active ? GeoColors.verifiedFg : GeoColors.text),
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member, required this.onTap});

  final HouseholdMember member;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${member.name}, ${member.relation}, ${member.status == MemberStatus.active ? 'active' : 'invited'}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Row(
            children: [
              _Avatar(member.initials),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(member.name, style: GeoText.label.copyWith(fontSize: 15)),
                    Row(
                      children: [
                        Text(relationEmoji(member.relation), style: const TextStyle(fontSize: 13)),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            member.maskedPhone.isEmpty ? member.relation : '${member.relation} · ${member.maskedPhone}',
                            style: GeoText.note,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              _StatusChip(member.status),
              const Icon(Icons.chevron_right, color: GeoColors.grey),
            ],
          ),
        ),
      ),
    );
  }
}

/// Member detail (docs/design/screens/Member.dc.html).
class MemberScreen extends StatelessWidget {
  const MemberScreen({super.key, required this.household, required this.memberId});

  final HouseholdRepository household;
  final String memberId;

  Future<void> _remove(BuildContext context, HouseholdMember m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remove ${m.firstName}?'),
        content: Text('${m.firstName} will no longer be able to show this House ID.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await household.remove(m.id);
    } on HouseholdException catch (e) {
      // Server mode (A2): not removed; the member stays on the list.
      if (context.mounted) _snack(context, e.message);
      return;
    }
    if (context.mounted) context.go(AppRoutes.household);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: household,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final m = household.member(memberId);
    void back() => context.canPop() ? context.pop() : context.go(AppRoutes.household);
    if (m == null) {
      return ScreenScaffold(
        onBack: back,
        backLabel: 'Back to household',
        body: Text('This person is no longer in the household.', style: GeoText.bodyGrey),
      );
    }
    final rows = [
      ('Full name', m.name),
      ('Mobile', m.maskedPhone.isEmpty ? 'Not added' : m.maskedPhone),
      ('Relationship', m.relation),
      ('Access', m.access == MemberAccess.idAndEntrance ? 'View ID and entrance' : 'View ID only'),
      ('Added', m.addedOn),
    ];
    final note = m.isOwner
        ? 'You are the owner. Only you can share the house ID or change the entrance.'
        : m.access == MemberAccess.idAndEntrance
        ? '${m.firstName} agreed to be listed at this address. They can view the entrance but cannot share it.'
        : '${m.firstName} agreed to be listed at this address. They can see the House ID, not the entrance.';
    return ScreenScaffold(
      onBack: back,
      backLabel: 'Back to household',
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: _Avatar(m.initials, size: 72)),
          const SizedBox(height: 12),
          Center(child: Semantics(header: true, child: Text(m.name, style: GeoText.title, textAlign: TextAlign.center))),
          const SizedBox(height: 6),
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(child: Text(relationEmoji(m.relation), style: const TextStyle(fontSize: 16))),
                const SizedBox(width: 6),
                Text(m.relation, style: GeoText.bodyGrey),
                const SizedBox(width: 10),
                _StatusChip(m.status),
              ],
            ),
          ),
          const SizedBox(height: 18),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: MergeSemantics(
                      child: Row(
                        children: [
                          Expanded(child: Text(rows[i].$1, style: GeoText.note.copyWith(fontSize: 13.5))),
                          Flexible(child: Text(rows[i].$2, textAlign: TextAlign.end, style: GeoText.label.copyWith(fontSize: 14))),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          LockNote(note),
          const Spacer(),
          const SizedBox(height: 16),
          OutlinePillButton(
            label: 'Edit details',
            onPressed: () => context.push(AppRoutes.editMember(m.id)),
          ),
          if (!m.isOwner) ...[
            const SizedBox(height: 4),
            Center(
              child: TextButton(
                onPressed: () => _remove(context, m),
                style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                child: const Text('Remove from household'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Add a member (docs/design/screens/AddMember.dc.html): name, relation,
/// mobile (stored masked only) and access level. Demo: no SMS is sent.
class AddMemberScreen extends StatefulWidget {
  const AddMemberScreen({super.key, required this.household, required this.houses});

  final HouseholdRepository household;
  final HouseRepository houses;

  @override
  State<AddMemberScreen> createState() => _AddMemberScreenState();
}

class _AddMemberScreenState extends State<AddMemberScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  String _relation = memberRelations.first;
  MemberAccess _access = MemberAccess.idOnly;
  bool _agreed = false;
  bool _submitted = false;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _mobile.dispose();
    super.dispose();
  }

  /// Invite wording only when a number is typed (FLOW.md Add-member rule).
  bool get _hasMobile => normaliseMobile(_mobile.text).isNotEmpty;

  Future<void> _send() async {
    setState(() => _submitted = true);
    if (!_form.currentState!.validate() || _busy) return;
    setState(() => _busy = true);
    final HouseholdMember member;
    try {
      member = await widget.household.invite(
        name: _name.text,
        mobile: _mobile.text,
        relation: _relation,
        access: _access,
      );
    } on HouseholdException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(context, e.message);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          // Server mode: no invite SMS exists yet either, so no "invite sent".
          member.maskedPhone.isEmpty || !widget.household.isDemo
              ? 'Member added: ${member.firstName}.'
              : 'Invite sent to ${member.firstName} (demo: no SMS was sent).',
        ),
      ),
    );
    context.go(AppRoutes.household);
  }

  @override
  Widget build(BuildContext context) {
    final mode = _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled;
    return ScreenScaffold(
      onBack: () => context.canPop() ? context.pop() : context.go(AppRoutes.household),
      backLabel: 'Back to household',
      fillViewport: true,
      body: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text('Add a member', style: GeoText.headline.copyWith(fontSize: 36))),
            const SizedBox(height: 6),
            Text(
              _hasMobile
                  ? 'They get an invite link and confirm they live at ${widget.houses.house.name}.'
                  : 'Add someone who lives at ${widget.houses.house.name}. Add a mobile number if you also want to send them an invite link.',
              style: GeoText.bodyGrey.copyWith(fontSize: 14.5),
            ),
            const SizedBox(height: 18),
            Text('Full name', style: GeoText.label),
            const SizedBox(height: 8),
            TextFormField(
              controller: _name,
              autovalidateMode: mode,
              // Someone else's name: no autofill, keyboard does not learn it.
              enableSuggestions: false,
              autocorrect: false,
              enableIMEPersonalizedLearning: false,
              style: GeoText.input,
              decoration: const InputDecoration(hintText: 'As on their ID'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter their name.' : null,
            ),
            const SizedBox(height: 14),
            Text('Mobile number (optional)', style: GeoText.label),
            const SizedBox(height: 4),
            Text(
              'Add it to send an invite link. Leave empty for children or elders without a phone.',
              style: GeoText.note,
            ),
            const SizedBox(height: 8),
            MobileNumberField(
              controller: _mobile,
              autovalidateMode: mode,
              validator: optionalIndianMobile,
              privateEntry: true,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            Text('Relationship', style: GeoText.label),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in memberRelations)
                  ChoicePill(
                    label: r,
                    emoji: relationEmoji(r),
                    selected: r == _relation,
                    onSelected: () => setState(() => _relation = r),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('What they can see', style: GeoText.label),
            const SizedBox(height: 8),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final a in MemberAccess.values) ...[
                    if (a != MemberAccess.values.first) const SizedBox(width: 8),
                    Expanded(
                      child: ChoicePill(label: a.label, selected: a == _access, onSelected: () => setState(() => _access = a)),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(_access.hint, style: GeoText.note),
            const SizedBox(height: 10),
            ConsentCheckbox(
              value: _agreed,
              label: 'This person has agreed to be listed at this address.',
              onChanged: (v) => setState(() => _agreed = v),
            ),
            const Spacer(),
            const SizedBox(height: 14),
            PrimaryPillButton(
              label: _hasMobile ? 'Send invite' : 'Add member',
              loading: _busy,
              onPressed: _agreed ? _send : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Add member only: empty is fine (no invite); anything typed must be a
/// valid Indian mobile. Login keeps the required validator.
String? optionalIndianMobile(String? value) =>
    normaliseMobile(value ?? '').isEmpty ? null : validateIndianMobile(value);

/// Edit a member (demo data, in memory): name, mobile (optional, same rule
/// as Add member), relationship and access. The owner cannot change their
/// own relationship or access.
class EditMemberScreen extends StatefulWidget {
  const EditMemberScreen({super.key, required this.household, required this.memberId});

  final HouseholdRepository household;
  final String memberId;

  @override
  State<EditMemberScreen> createState() => _EditMemberScreenState();
}

class _EditMemberScreenState extends State<EditMemberScreen> {
  final _form = GlobalKey<FormState>();
  late final HouseholdMember? _m = widget.household.member(widget.memberId);
  late final _name = TextEditingController(text: _m?.name.replaceAll(' (You)', '') ?? '');
  final _mobile = TextEditingController();
  late String _relation = memberRelations.contains(_m?.relation) ? _m!.relation : memberRelations.last;
  late MemberAccess _access = _m?.access ?? MemberAccess.idOnly;
  bool _submitted = false;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _mobile.dispose();
    super.dispose();
  }

  void _back() => context.canPop() ? context.pop() : context.go(AppRoutes.member(widget.memberId));

  Future<void> _save() async {
    setState(() => _submitted = true);
    if (!_form.currentState!.validate() || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.household.updateMember(
        widget.memberId,
        name: _name.text,
        mobile: _mobile.text,
        relation: _relation,
        access: _access,
      );
    } on HouseholdException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(context, e.message);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Details saved.')));
    _back();
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    if (m == null) {
      return ScreenScaffold(
        onBack: _back,
        backLabel: 'Back to member',
        body: Text('This person is no longer in the household.', style: GeoText.bodyGrey),
      );
    }
    final mode = _submitted ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled;
    final current = m.maskedPhone.isEmpty ? 'No number added.' : 'Current number: ${m.maskedPhone}.';
    return ScreenScaffold(
      onBack: _back,
      backLabel: 'Back to member',
      fillViewport: true,
      body: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text('Edit details', style: GeoText.headline.copyWith(fontSize: 36))),
            const SizedBox(height: 18),
            Text('Full name', style: GeoText.label),
            const SizedBox(height: 8),
            TextFormField(
              controller: _name,
              autovalidateMode: mode,
              // Someone else's name: no autofill, keyboard does not learn it.
              enableSuggestions: false,
              autocorrect: false,
              enableIMEPersonalizedLearning: false,
              style: GeoText.input,
              decoration: const InputDecoration(hintText: 'As on their ID'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter their name.' : null,
            ),
            const SizedBox(height: 14),
            Text('Mobile number (optional)', style: GeoText.label),
            const SizedBox(height: 4),
            Text('$current Type a new number to change it, or leave empty to keep it.', style: GeoText.note),
            const SizedBox(height: 8),
            MobileNumberField(
              controller: _mobile,
              autovalidateMode: mode,
              validator: optionalIndianMobile,
              privateEntry: true,
            ),
            if (!m.isOwner) ...[
              const SizedBox(height: 16),
              Text('Relationship', style: GeoText.label),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in memberRelations)
                    ChoicePill(
                      label: r,
                      emoji: relationEmoji(r),
                      selected: r == _relation,
                      onSelected: () => setState(() => _relation = r),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('What they can see', style: GeoText.label),
              const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final a in MemberAccess.values) ...[
                      if (a != MemberAccess.values.first) const SizedBox(width: 8),
                      Expanded(
                        child: ChoicePill(label: a.label, selected: a == _access, onSelected: () => setState(() => _access = a)),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(_access.hint, style: GeoText.note),
            ] else ...[
              const SizedBox(height: 14),
              Text('You are the owner. Your relationship and access do not change.', style: GeoText.note),
            ],
            const Spacer(),
            const SizedBox(height: 16),
            PrimaryPillButton(label: 'Save', loading: _busy, onPressed: _save),
          ],
        ),
      ),
    );
  }
}

/// Server mode (A2): a refused household change.
void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
