import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/data/registration_repository.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/screens/register/reg_address_screen.dart';
import 'package:geopost_ai/screens/start/consent_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// Part B: FLOW.md resident flow — Consent -> HomeNew -> GPS -> entrance pin
/// -> house details -> review -> House ID -> tabs.

class _QueuePlatform implements LocationPlatform {
  _QueuePlatform(this.readings, {this.permission = LocationPermissionState.granted});

  final List<LocationReading> readings;
  final LocationPermissionState permission;

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermissionState> checkPermission() async => permission;
  @override
  Future<LocationPermissionState> requestPermission() async => permission;
  @override
  Future<LocationReading> getCurrentLocation() async => readings.removeAt(0);
}

LocationReading _r(double accuracy, {int minute = 52}) => LocationReading(
  latitude: 11.1477,
  longitude: 76.0447,
  accuracyMeters: accuracy,
  capturedAt: DateTime(2026, 11, 19, 10, minute),
);

class _Harness {
  _Harness({
    List<LocationReading>? readings,
    PlaceAddress address = const PlaceAddress(
      road: 'Kozhithai Road',
      area: 'Mongam',
      postcode: '676121',
    ),
    LocationPermissionState permission = LocationPermissionState.granted,
    bool registered = false,
  }) : session = AppSession(consentGiven: registered, registered: registered),
       houses = DemoHouseRepository() {
    registration = DemoRegistrationRepository(houses: houses);
    location = LocationCaptureService(
      platform: _QueuePlatform(readings ?? [_r(6), _r(4, minute: 58)], permission: permission),
    );
    reverse = DemoReverseGeocoder(address);
  }

  final AppSession session;
  final DemoHouseRepository houses;
  late final DemoRegistrationRepository registration;
  late final LocationCaptureService location;
  late final ReverseGeocoder reverse;
  bool settingsOpened = false;

  Future<void> open(WidgetTester tester, String location) async {
    final router = createRouter(
      initialLocation: location,
      session: session,
      house: houses,
      registration: registration,
      locationService: this.location,
      search: const DemoAddressSearch(),
      reverse: reverse,
      openAppSettings: () async => settingsOpened = true,
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
    await tester.pumpAndSettle();
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _field(String hint) => find.widgetWithText(TextField, hint);
final _coordinate = RegExp(r'\d{1,3}\.\d{4,}');

void _expectNoCoordinates(WidgetTester tester) {
  for (final rt in tester.widgetList<RichText>(find.byType(RichText))) {
    final text = rt.text.toPlainText();
    expect(_coordinate.hasMatch(text), isFalse, reason: text);
  }
}

void main() {
  testWidgets('full resident flow: consent to House ID, then tabs', (tester) async {
    _phone(tester);
    final h = _Harness();
    await h.open(tester, AppRoutes.consent);

    // Consent: one checkbox, required.
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'I agree and continue')).onPressed,
      isNull,
    );
    await _tap(tester, find.bySemanticsLabel(ConsentScreen.consentText));
    await _tap(tester, find.text('I agree and continue'));
    expect(h.session.consentGiven, isTrue);

    // HomeNew: no tabs; starts at GPS.
    expect(find.text('Register your home first'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await _tap(tester, find.widgetWithText(FilledButton, 'Register your home'));

    // Step 1: GPS.
    expect(find.bySemanticsLabel('Step 1 of 4, GPS'), findsOneWidget);
    await _tap(tester, find.text('Capture inside reading'));
    expect(find.text('Captured 10:52 · ±6 m'), findsOneWidget);
    await _tap(tester, find.text('Capture entrance reading'));
    expect(find.text('Captured 10:58 · ±4 m'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Excellent. Signal quality: 4 of 4')), findsOneWidget);
    _expectNoCoordinates(tester);
    await _tap(tester, find.widgetWithText(FilledButton, 'Continue'));

    // Step 2: entrance pin — three values separate; confirm needs the tick.
    expect(find.bySemanticsLabel('Step 2 of 4, Entrance'), findsOneWidget);
    expect(find.bySemanticsLabel('Inside reading: ±6 m'), findsOneWidget);
    expect(find.bySemanticsLabel('Entrance GPS: ±4 m'), findsOneWidget);
    expect(find.bySemanticsLabel('Your pin: Not confirmed'), findsOneWidget);
    expect(find.byKey(const ValueKey('entrance-pin')), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Confirm entrance')).onPressed,
      isNull,
    );
    await tester.pump(const Duration(seconds: 2)); // address chip lookup
    expect(find.text('Kozhithai Road, Mongam'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('This pin marks my entrance. I placed it myself.'));
    expect(find.bySemanticsLabel('Your pin: Placed by you'), findsOneWidget);
    _expectNoCoordinates(tester);
    await _tap(tester, find.widgetWithText(FilledButton, 'Confirm entrance'));
    expect(h.registration.draft.confirmedEntrance, isNotNull);

    // Step 3: details pre-filled from the pin; only the name is typed.
    expect(find.text('About your house'), findsOneWidget);
    expect(find.text(RegAddressScreen.filledNote), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Kozhithai Road'), findsWidgets);
    expect(
      tester.widget<EditableText>(find.descendant(of: _field('Kozhithai Road'), matching: find.byType(EditableText))).controller.text,
      'Kozhithai Road',
    );
    await tester.enterText(_field('Rose Cottage'), 'Jasmine Villa');
    await tester.pump(); // let the form rebuild before scrolling to Continue
    await _tap(tester, find.widgetWithText(FilledButton, 'Continue'));

    // Step 4: review — three location values with correct labels.
    expect(find.bySemanticsLabel('Step 4 of 4, Review'), findsOneWidget);
    expect(find.text('Jasmine Villa'), findsOneWidget);
    expect(find.text('Kozhithai Road, Mongam 676121'), findsOneWidget);
    expect(find.text('INSIDE READING'), findsOneWidget);
    expect(find.text('ENTRANCE GPS READING'), findsOneWidget);
    expect(find.text('Placed by you'), findsOneWidget);
    expect(find.text('Resident-confirmed, not independently verified'), findsOneWidget);
    _expectNoCoordinates(tester);
    await _tap(tester, find.bySemanticsLabel(RegExp('^I agree that my entrance')));
    await _tap(tester, find.text('Create my House ID'));

    // House ID issued, pending verification (not Verified).
    expect(find.text('Your House ID is ready'), findsOneWidget);
    expect(find.text('Jasmine Villa now has a Digital House ID.'), findsOneWidget);
    expect(find.bySemanticsLabel('Pending verification by the pilot team'), findsOneWidget);
    expect(h.session.registered, isTrue);
    expect(h.houses.house.reviewedByPilotTeam, isFalse);
    expect(h.houses.house.qrToken, startsWith('gpt1_demo_'));

    await _tap(tester, find.text('View my ID card'));
    expect(find.text('DIGITAL HOUSE ID'), findsOneWidget);
    expect(find.text('Jasmine Villa'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('map has no road name: fields stay empty for typing', (tester) async {
    _phone(tester);
    final h = _Harness(address: PlaceAddress.empty);
    h.registration.update((d) => d.confirmedEntrance = demoHouse.entrance);
    await h.open(tester, AppRoutes.regAddress);
    expect(find.text(RegAddressScreen.emptyNote), findsOneWidget);
    for (final hint in ['Kozhithai Road', 'Mongam', '676121']) {
      final text = tester
          .widget<EditableText>(find.descendant(of: _field(hint), matching: find.byType(EditableText)))
          .controller
          .text;
      expect(text, isEmpty, reason: hint);
    }
    // r7: Continue is disabled until all four are valid; no hints yet.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue')).onPressed, isNull);
    expect(find.text('Enter the house name or number.'), findsNothing);

    await tester.enterText(_field('Rose Cottage'), 'Jasmine Villa');
    await tester.enterText(_field('676121'), '12345');
    await tester.pump();
    expect(find.text('Enter a 6-digit PIN code.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue')).onPressed, isNull);
    expect(find.text('About your house'), findsOneWidget);
  });

  testWidgets('no road on the map: the resident types all four to finish (r7)', (tester) async {
    _phone(tester);
    final h = _Harness(address: PlaceAddress.empty);
    h.registration.update((d) => d.confirmedEntrance = demoHouse.entrance);
    await h.open(tester, AppRoutes.regAddress);
    expect(find.text(RegAddressScreen.emptyNote), findsOneWidget);
    expect(find.textContaining('Nearby landmark', findRichText: true), findsOneWidget);
    await tester.enterText(_field('Rose Cottage'), 'Jasmine Villa');
    await tester.enterText(_field('Kozhithai Road'), 'Kozhithai Road');
    await tester.enterText(_field('Mongam'), 'Mongam');
    await tester.enterText(_field('676121'), '676121');
    await _tap(tester, find.widgetWithText(FilledButton, 'Continue'));
    expect(find.text('Check your details'), findsOneWidget);
    expect(find.text('Kozhithai Road, Mongam 676121'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel(RegExp('^I agree that my entrance')));
    await _tap(tester, find.text('Create my House ID'));
    expect(find.text('Your House ID is ready'), findsOneWidget);
  });

  testWidgets('blocked location opens GpsDenied; manual pin is offered', (tester) async {
    _phone(tester);
    final h = _Harness(permission: LocationPermissionState.deniedForever);
    await h.open(tester, AppRoutes.regGps);
    await _tap(tester, find.text('Capture entrance reading'));
    expect(find.text('Location is turned off'), findsOneWidget);
    await _tap(tester, find.text('Open phone settings'));
    expect(h.settingsOpened, isTrue);
    await _tap(tester, find.text('Place pin manually'));
    expect(find.text('Place your entrance pin'), findsOneWidget);
    expect(find.bySemanticsLabel('Entrance GPS: Not taken'), findsOneWidget);
  });

  testWidgets('Poor reading offers an explicit retry', (tester) async {
    _phone(tester);
    final h = _Harness(readings: [_r(35), _r(8)]);
    await h.open(tester, AppRoutes.regGps);
    await _tap(tester, find.text('Capture entrance reading'));
    expect(find.text('Retry for better accuracy (over 20 m)'), findsOneWidget);
    expect(find.textContaining('Poor: over 20 m'), findsOneWidget);
    await _tap(tester, find.text('Retry for better accuracy (over 20 m)'));
    expect(find.text('Retry reading'), findsOneWidget);
  });

  testWidgets('Edit from review returns to review', (tester) async {
    _phone(tester);
    final h = _Harness();
    h.registration.update((d) {
      d.confirmedEntrance = demoHouse.entrance;
      d.houseName = 'Jasmine Villa';
      d.road = 'Kozhithai Road';
      d.area = 'Mongam';
      d.pinCode = '676121';
    });
    await h.open(tester, AppRoutes.regReview);
    await _tap(tester, find.bySemanticsLabel('Edit house details'));
    expect(find.text('About your house'), findsOneWidget);
    await tester.enterText(_field('Rose Cottage'), 'Jasmine House');
    await tester.pump();
    await _tap(tester, find.widgetWithText(FilledButton, 'Continue'));
    expect(find.text('Check your details'), findsOneWidget);
    expect(find.text('Jasmine House'), findsOneWidget);
  });

  const unregisteredRoutes = [
    AppRoutes.consent,
    AppRoutes.homeNew,
    AppRoutes.regGps,
    AppRoutes.gpsDenied,
    AppRoutes.regPin,
    AppRoutes.regAddress,
    AppRoutes.regReview,
    AppRoutes.regDone,
  ];
  for (final path in unregisteredRoutes) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('$path: no overflow at 360x640, text $scale; a11y', (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final handle = tester.ensureSemantics();
        await _Harness().open(tester, path);
        expect(tester.takeException(), isNull);
        final scrollables = find.byType(SingleChildScrollView);
        if (scrollables.evaluate().isNotEmpty) {
          await tester.fling(scrollables.last, const Offset(0, -2000), 3000);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  }
}
