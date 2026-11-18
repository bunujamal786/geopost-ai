import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/theme/geopost_text.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:geopost_ai/theme/geopost_tokens.dart';
import 'package:geopost_ai/widgets/geopost_widgets.dart';

Widget _app(Widget child, {double textScale = 1.0}) {
  return MaterialApp(
    theme: GeoTheme.light(),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child,
      ),
    ),
  );
}

/// A screen that uses every shared widget, roughly like the Welcome/Share
/// designs, for layout, overflow and accessibility checks.
class _Sample extends StatelessWidget {
  const _Sample({this.onPrimary, this.onOutline, this.onBack});

  final VoidCallback? onPrimary;
  final VoidCallback? onOutline;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return ScreenScaffold(
      onBack: onBack,
      backLabel: 'Back to House ID',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('POSTAL ADDRESS INTELLIGENCE', style: GeoText.eyebrow),
          const SizedBox(height: 10),
          Text('Every home, found at the right door.', style: GeoText.display),
          const SizedBox(height: 12),
          Text(
            'Register your house once. Delivery partners reach your entrance, '
            'and your location stays private.',
            style: GeoText.bodyGrey,
          ),
          const SizedBox(height: 16),
          const VerifiedChip(),
          const SizedBox(height: 16),
          Text('GP-7K4-92M-Q31', style: GeoText.houseId),
          const SizedBox(height: 16),
          const TextField(decoration: InputDecoration(hintText: 'As on their ID')),
          const SizedBox(height: 16),
          const LockNote(
            'Your house location is never shown to anyone without your permission.',
          ),
        ],
      ),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PrimaryPillButton(label: 'Register your home', onPressed: onPrimary),
          const SizedBox(height: 12),
          OutlinePillButton(label: 'Log in', onPressed: onOutline),
        ],
      ),
    );
  }
}

void main() {
  group('tokens', () {
    test('match the approved design spec', () {
      expect(GeoColors.paper, const Color(0xFFFAF8F4));
      expect(GeoColors.card, const Color(0xFFFFFFFF));
      expect(GeoColors.stone, const Color(0xFFDDD8CE));
      expect(GeoColors.ink, const Color(0xFF141413));
      expect(GeoColors.text, const Color(0xFF1A1A18));
      expect(GeoColors.grey, const Color(0xFF6B675F));
      expect(GeoColors.verifiedBg, const Color(0xFFE6F0E8));
      expect(GeoColors.verifiedFg, const Color(0xFF1D5F34));
      expect(GeoColors.coral, const Color(0xFFC93D1B));
      expect(GeoRadii.card, 28);
      expect(GeoRadii.tile, 20);
      expect(GeoSizes.buttonHeight, 56);
      expect(GeoSizes.minTouchTarget, 48);
    });

    test('placeholder uses #6B675F, not #8A857B (design fix 2)', () {
      expect(GeoColors.placeholder, const Color(0xFF6B675F));
      expect(
        GeoTheme.light().inputDecorationTheme.hintStyle?.color,
        const Color(0xFF6B675F),
      );
    });

    test('text styles use the bundled families with weight variations', () {
      expect(GeoText.display.fontFamily, GeoFonts.serif);
      expect(GeoText.button.fontFamily, GeoFonts.sans);
      expect(
        GeoText.wordmark.fontVariations,
        contains(const FontVariation('wght', 600)),
      );
      expect(GeoText.houseId.fontFeatures, isNotEmpty);
    });
  });

  test('font files are bundled as assets (no network fetch)', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final path in [
      'assets/fonts/inter/Inter-Variable.ttf',
      'assets/fonts/newsreader/Newsreader-Variable.ttf',
    ]) {
      final data = await rootBundle.load(path);
      expect(data.lengthInBytes, greaterThan(100000), reason: path);
    }
  });

  testWidgets('theme applies paper ground and pill button shapes', (tester) async {
    await tester.pumpWidget(_app(const _Sample()));
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, GeoColors.paper);

    final primarySize = tester.getSize(find.byType(FilledButton));
    final outlineSize = tester.getSize(find.byType(OutlinedButton));
    expect(primarySize.height, greaterThanOrEqualTo(56));
    expect(outlineSize.height, greaterThanOrEqualTo(56));
  });

  testWidgets('primary, outline and back buttons call their handlers', (
    tester,
  ) async {
    var primary = 0, outline = 0, back = 0;
    await tester.pumpWidget(
      _app(
        _Sample(
          onPrimary: () => primary++,
          onOutline: () => outline++,
          onBack: () => back++,
        ),
      ),
    );

    await tester.tap(find.text('Register your home'));
    await tester.tap(find.text('Log in'));
    await tester.tap(find.bySemanticsLabel('Back to House ID'));
    expect((primary, outline, back), (1, 1, 1));

    final backSize = tester.getSize(find.byType(GeoBackButton));
    expect(backSize.width, greaterThanOrEqualTo(48));
    expect(backSize.height, greaterThanOrEqualTo(48));
  });

  testWidgets('disabled and loading pill buttons do not fire', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Column(
            children: [
              const PrimaryPillButton(label: 'Disabled', onPressed: null),
              PrimaryPillButton(
                label: 'Saving',
                loading: true,
                onPressed: () => taps++,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(FilledButton).first, warnIfMissed: false);
    await tester.tap(find.byType(FilledButton).last, warnIfMissed: false);
    expect(taps, 0);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('VerifiedChip states reviewed, not ownership (design fix 3)', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const Scaffold(body: VerifiedChip())));
    expect(find.text('Verified'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('reviewed by the GEOPOST pilot team.*does not prove ownership')),
      findsOneWidget,
    );
  });

  testWidgets('LockNote and WordmarkDot use coral only for icon and dot', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const _Sample()));

    final lock = tester.widget<Icon>(find.byIcon(Icons.lock_outline));
    expect(lock.color, GeoColors.coral);
    expect(find.bySemanticsLabel(RegExp('^Privacy note:')), findsOneWidget);
    expect(find.bySemanticsLabel('GEOPOST'), findsOneWidget);

    // Coral must not be used for any text.
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      expect(text.style?.color, isNot(GeoColors.coral), reason: text.data);
    }
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('no overflow at 360x640, text scale $scale', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _app(_Sample(onBack: () {}, onPrimary: () {}), textScale: scale),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Scroll to the end of the body; still no overflow.
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -800));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('meets tap-target and label accessibility guidelines', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(_Sample(onBack: () {}, onPrimary: () {}, onOutline: () {})),
    );
    // 48 px minimum tap targets everywhere (owner decision, 2026-11-18).
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
