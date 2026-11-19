import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../app/session.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import '../home/home_widgets.dart';

/// Consent (docs/design/screens/Consent.dc.html): after OTP, before the first
/// Home. One checkbox covers storing the house location and letting an
/// assigned delivery partner see the entrance and open directions
/// (FLOW.md "Map and navigation standard"). Withdrawable in Settings.
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key, required this.session});

  final AppSession session;

  static const consentText =
      'I allow GEOPOST to store my house location and address, and to let a '
      'delivery partner with a parcel for me see my entrance and open '
      'directions.';

  static const facts = [
    ('What we keep',
        'Your name, a masked mobile number, your house name and address, and '
        'the entrance you place on the map.'),
    ('Who can see it',
        'Only people you share with, for the time you choose. A delivery '
        'partner sees the entrance and can open directions only for a parcel '
        'assigned to them, and you can see when they did.'),
    ('What is never shared',
        'Exact coordinates are never sent as text, never put in the QR code '
        'and never shown in a list.'),
    ('Your control',
        'Revoke access, download your data or delete your account at any time '
        'from Settings.'),
  ];

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool _agreed = false;

  void _continue() {
    widget.session.giveConsent();
    context.go(
      widget.session.registered ? AppRoutes.home : AppRoutes.homeNew,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      onBack: () =>
          context.canPop() ? context.pop() : context.go(AppRoutes.login),
      fillViewport: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Text('BEFORE YOU REGISTER', style: GeoText.eyebrow),
          const SizedBox(height: 8),
          Semantics(
            header: true,
            child: Text(
              'Your data, in plain words',
              style: GeoText.headline.copyWith(fontSize: 36),
            ),
          ),
          const SizedBox(height: 18),
          GeoCard(
            radius: GeoRadii.tile,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < ConsentScreen.facts.length; i++) ...[
                  if (i > 0) const Divider(color: Color(0xFFEEE9DF)),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: MergeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ConsentScreen.facts[i].$1,
                            style: GeoText.label.copyWith(fontSize: 15),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            ConsentScreen.facts[i].$2,
                            style: GeoText.note.copyWith(fontSize: 13.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          ConsentCheckbox(
            value: _agreed,
            label: ConsentScreen.consentText,
            onChanged: (v) => setState(() => _agreed = v),
          ),
          const Spacer(),
          const SizedBox(height: 16),
          PrimaryPillButton(
            label: 'I agree and continue',
            onPressed: _agreed ? _continue : null,
          ),
        ],
      ),
    );
  }
}

/// Large (48 px) checkbox row whose whole area toggles; used for consent and
/// "I placed it myself" confirmations.
class ConsentCheckbox extends StatelessWidget {
  const ConsentCheckbox({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final bool value;
  final String label;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: value,
      label: label,
      excludeSemantics: true,
      onTap: () => onChanged(!value),
      child: InkWell(
        borderRadius: BorderRadius.circular(GeoRadii.field),
        onTap: () => onChanged(!value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: 48,
                child: Checkbox(
                  value: value,
                  onChanged: (v) => onChanged(v ?? false),
                  activeColor: GeoColors.ink,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 13),
                  child: Text(label, style: GeoText.body.copyWith(fontSize: 14, height: 1.45)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
