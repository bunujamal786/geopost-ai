import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/build_info.dart';
import '../../app/routes.dart';
import '../../app/session.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';
import 'welcome_pictures.dart';

/// Welcome, "3 steps" version (docs/design/screens/Welcome.dc.html), with the
/// steps in the FLOW.md registration order (GPS -> pin -> details).
/// r8: "Create account" (sign up) and "Log in", plus the partner link.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.session});

  final AppSession session;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final t = WelcomeStrings.of(session.language);
        return ScreenScaffold(
          fillViewport: true,
          trailing: LanguageSwitch(session: session),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 4),
              Text(t.eyebrow, style: GeoText.eyebrow),
              const SizedBox(height: 10),
              Semantics(
                header: true,
                child: Text(
                  t.title,
                  style: GeoText.display.copyWith(fontSize: 40),
                ),
              ),
              const SizedBox(height: 18),
              for (var i = 0; i < t.steps.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _StepRow(
                  number: i + 1,
                  title: t.steps[i].$1,
                  sub: t.steps[i].$2,
                ),
              ],
              const SizedBox(height: 8),
              const WelcomePictures(),
              const Spacer(),
              const SizedBox(height: 12),
              // r8 (owner): standard Create account + Log in.
              PrimaryPillButton(
                label: t.createAccount,
                onPressed: () => context.push(AppRoutes.signup),
              ),
              const SizedBox(height: 12),
              OutlinePillButton(
                label: t.logIn,
                onPressed: () => context.push(AppRoutes.login),
              ),
              const SizedBox(height: 4),
              Center(
                child: TextButton(
                  onPressed: () =>
                      context.push('${AppRoutes.login}?as=partner'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: GeoColors.text,
                  ),
                  child: Text(
                    t.partnerLink,
                    style: GeoText.label.copyWith(
                      fontSize: 14,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(t.pilot, textAlign: TextAlign.center, style: GeoText.note),
              const SizedBox(height: 4),
              const BuildLabel(),
            ],
          ),
        );
      },
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.number,
    required this.title,
    required this.sub,
  });

  final int number;
  final String title;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: GeoColors.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: GeoColors.stone),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: GeoColors.ink,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$number',
                style: GeoText.label.copyWith(
                  color: GeoColors.card,
                  fontSize: 14,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GeoText.label
                        .withWeight(FontWeight.w600)
                        .copyWith(fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(sub, style: GeoText.note.copyWith(fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// EN | മലയാളം switch (Welcome and Settings > Language).
class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key, required this.session});

  final AppSession session;

  @override
  Widget build(BuildContext context) {
    Widget option(AppLanguage lang, String label) {
      final selected = session.language == lang;
      return Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        label: lang == AppLanguage.english ? 'English' : 'Malayalam',
        excludeSemantics: true,
        onTap: () => session.setLanguage(lang),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => session.setLanguage(lang),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: selected ? GeoColors.ink : Colors.transparent,
              shape: const StadiumBorder(),
            ),
            child: Text(
              label,
              style: GeoText.label.copyWith(
                fontSize: 13,
                color: selected ? GeoColors.card : GeoColors.text,
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      label: 'Language',
      container: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: GeoColors.card,
          shape: const StadiumBorder(side: BorderSide(color: GeoColors.stone)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            option(AppLanguage.english, 'EN'),
            option(AppLanguage.malayalam, 'മലയാളം'),
          ],
        ),
      ),
    );
  }
}

/// Welcome copy in English and Malayalam. The Malayalam is a DRAFT
/// translation and needs review by a native speaker before the pilot.
class WelcomeStrings {
  const WelcomeStrings._({
    required this.eyebrow,
    required this.title,
    required this.steps,
    required this.createAccount,
    required this.logIn,
    required this.partnerLink,
    required this.pilot,
  });

  final String eyebrow;
  final String title;
  final List<(String, String)> steps;
  final String createAccount;
  final String logIn;
  final String partnerLink;
  final String pilot;

  static WelcomeStrings of(AppLanguage language) =>
      language == AppLanguage.malayalam ? _ml : _en;

  static const _en = WelcomeStrings._(
    eyebrow: 'REGISTER IN 3 STEPS',
    title: 'Find your home. Show your door.',
    steps: [
      ('Mark your gate', 'Take a GPS reading outside'),
      ('Place the entrance pin', 'Move the map, pin the door'),
      ('Add house details', 'House name and landmark, get your ID'),
    ],
    createAccount: 'Create account',
    logIn: 'Log in',
    partnerLink: 'Delivery partner? Sign in here',
    pilot: 'Pilot area · Mongam, Manjeri, Malappuram',
  );

  static const _ml = WelcomeStrings._(
    eyebrow: 'മൂന്ന് ഘട്ടങ്ങളിൽ രജിസ്റ്റർ ചെയ്യൂ',
    title: 'വീട് കണ്ടെത്തൂ. വാതിൽ കാണിക്കൂ.',
    steps: [
      ('ഗേറ്റ് അടയാളപ്പെടുത്തൂ', 'പുറത്തുനിന്ന് GPS റീഡിംഗ് എടുക്കൂ'),
      ('പ്രവേശന പിൻ വെക്കൂ', 'ഭൂപടം നീക്കി വാതിലിൽ പിൻ വെക്കൂ'),
      ('വീടിന്റെ വിവരങ്ങൾ ചേർക്കൂ', 'വീട്ടുപേരും ലാൻഡ്മാർക്കും നൽകി ഐഡി നേടൂ'),
    ],
    // DRAFTS, need a native speaker's review.
    createAccount: 'അക്കൗണ്ട് ഉണ്ടാക്കൂ',
    logIn: 'ലോഗിൻ ചെയ്യൂ',
    partnerLink: 'ഡെലിവറി പാർട്ണർ? ഇവിടെ സൈൻ ഇൻ ചെയ്യൂ',
    pilot: 'പൈലറ്റ് പ്രദേശം · മോങ്ങം, മഞ്ചേരി, മലപ്പുറം',
  );
}
