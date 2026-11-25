import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/screens/home/house_id_screen.dart';
import 'package:geopost_ai/screens/settings/settings_screens.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

/// r4 item 4: owner-only "Edit house details" / "Move entrance pin" on
/// House ID (status back to pending after saving), Settings > Profile
/// details (name editable, mobile masked and read-only). Change password
/// came back in r8 (tests in auth_flows_test.dart).

class _NoGps implements LocationPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => false;
  @override
  Future<LocationPermissionState> checkPermission() async => LocationPermissionState.denied;
  @override
  Future<LocationPermissionState> requestPermission() async => LocationPermissionState.denied;
  @override
  Future<LocationReading> getCurrentLocation() => throw UnimplementedError();
}

Future<DemoHouseRepository> _open(
  WidgetTester tester,
  String location, {
  bool owner = true,
  AppSession? session,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final house = DemoHouseRepository(viewerIsOwner: owner);
  final router = createRouter(
    initialLocation: location,
    house: house,
    session: session ?? AppSession.registeredDemo(),
    locationService: LocationCaptureService(platform: _NoGps()),
    search: const DemoAddressSearch(),
    reverse: const DemoReverseGeocoder(),
    openUrl: (_) async => false,
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
  await tester.pumpAndSettle();
  return house;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _moreOptions(WidgetTester tester) =>
    _tap(tester, find.bySemanticsLabel('More options'));

Finder get _pending => find.bySemanticsLabel(RegExp('Pending verification'));

void main() {
  group('House ID owner edits', () {
    testWidgets('owner sees Edit house details and Move entrance pin', (tester) async {
      await _open(tester, AppRoutes.houseId);
      await _moreOptions(tester);
      expect(find.text('Edit house details'), findsOneWidget);
      expect(find.text('Move entrance pin'), findsOneWidget);
    });

    testWidgets('members do not see the edit buttons', (tester) async {
      await _open(tester, AppRoutes.houseId, owner: false);
      await _moreOptions(tester);
      expect(find.text('Edit house details'), findsNothing);
      expect(find.text('Move entrance pin'), findsNothing);
      expect(find.text('Copy House ID'), findsOneWidget, reason: 'other options stay');
    });

    testWidgets('Edit house details: form pre-filled, save -> pending, same House ID', (tester) async {
      final house = await _open(tester, AppRoutes.houseId);
      final before = house.house;
      expect(before.reviewedByPilotTeam, isTrue);
      await _moreOptions(tester);
      await _tap(tester, find.text('Edit house details'));

      expect(find.text('About your house'), findsOneWidget);
      final values = [
        for (final e in tester.widgetList<EditableText>(find.byType(EditableText))) e.controller.text,
      ];
      expect(values, containsAll(['Rose Cottage', 'Kozhithai Road', 'Mongam, Manjeri', '676121']));
      expect(find.text('Nearby landmark'), findsNothing, reason: 'landmarks are edited under Photo');

      await tester.enterText(find.byType(EditableText).first, 'Rose Villa');
      await _tap(tester, find.text('Save changes'));

      expect(find.text('DIGITAL HOUSE ID'), findsOneWidget, reason: 'back on House ID');
      expect(find.text('Rose Villa'), findsOneWidget);
      expect(find.text(HouseIdScreen.editSaved), findsOneWidget);
      expect(_pending, findsOneWidget);
      final after = house.house;
      expect(after.reviewedByPilotTeam, isFalse);
      expect(after.houseId, before.houseId);
      expect(after.qrToken, before.qrToken);
      expect(after.entrance, before.entrance, reason: 'pin unchanged');
      expect(after.fullAddress, before.fullAddress, reason: 'address unchanged');
      expect(house.landmarks, demoLandmarks, reason: 'landmarks untouched');
    });

    testWidgets('Move entrance pin: drag + confirm -> new point, pending', (tester) async {
      final house = await _open(tester, AppRoutes.houseId);
      final before = house.house;
      await _moreOptions(tester);
      await _tap(tester, find.text('Move entrance pin'));

      final marker = tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers.single;
      expect(marker.point, before.entrance, reason: 'starts at the current pin');
      final pin = find.byKey(const ValueKey('entrance-pin'));
      final g = await tester.startGesture(tester.getCenter(pin));
      await tester.pump(const Duration(milliseconds: 700));
      await g.moveBy(const Offset(40, -30));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();

      await _tap(tester, find.bySemanticsLabel('This pin marks my entrance. I placed it myself.'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Confirm entrance'));

      expect(find.text('DIGITAL HOUSE ID'), findsOneWidget);
      expect(_pending, findsOneWidget);
      final after = house.house;
      expect(after.entrance, isNot(before.entrance));
      expect(after.reviewedByPilotTeam, isFalse);
      expect(after.houseId, before.houseId);
      expect(after.name, before.name);
      expect(after.fullAddress, before.fullAddress);
    });

    testWidgets('going back without saving changes nothing', (tester) async {
      final house = await _open(tester, AppRoutes.houseId);
      final before = house.house;
      await _moreOptions(tester);
      await _tap(tester, find.text('Edit house details'));
      await tester.enterText(find.byType(EditableText).first, 'Changed');
      await _tap(tester, find.bySemanticsLabel('Back to entrance pin'));
      expect(find.text('DIGITAL HOUSE ID'), findsOneWidget);
      expect(house.house, same(before));
      expect(find.text(HouseIdScreen.editSaved), findsNothing);
    });
  });

  group('Settings > Profile details', () {
    testWidgets('Change password is back (r8); Profile details opens a real screen', (tester) async {
      await _open(tester, AppRoutes.settings);
      expect(find.text('Change password'), findsOneWidget);
      await _tap(tester, find.text('Profile details'));
      expect(find.text('Profile details'), findsOneWidget);
      expect(find.text('Your name'), findsOneWidget);
      expect(find.text('+91 98•••• 4521'), findsOneWidget, reason: 'masked mobile');
      expect(find.textContaining(ProfileScreen.mobileNote), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget, reason: 'only the name is editable');
    });

    testWidgets('editing the name updates Settings and Home', (tester) async {
      final session = AppSession.registeredDemo();
      await _open(tester, AppRoutes.settingsProfile, session: session);
      await tester.enterText(find.byKey(const ValueKey('profile-name')), '  Rashid Kunnath ');
      await _tap(tester, find.text('Save'));
      expect(session.userName, 'Rashid Kunnath');
      expect(find.text('Rashid Kunnath'), findsOneWidget, reason: 'Settings header');
      expect(find.text('RK'), findsOneWidget);
      expect(find.text('Name saved.'), findsOneWidget);
    });

    testWidgets('Household and Member detail show the edited name (You)', (tester) async {
      final session = AppSession.registeredDemo();
      await _open(tester, AppRoutes.settingsProfile, session: session);
      await tester.enterText(find.byKey(const ValueKey('profile-name')), 'Rashid Kunnath');
      await _tap(tester, find.text('Save'));
      await _tap(tester, find.text('Household'));
      expect(find.text('Rashid Kunnath (You)'), findsOneWidget);
      expect(find.text('Rashid Ali (You)'), findsNothing);
      await _tap(tester, find.text('Rashid Kunnath (You)'));
      expect(find.text('Rashid Kunnath (You)'), findsWidgets, reason: 'Member detail');
      expect(find.textContaining('Rashid Ali'), findsNothing);
    });

    testWidgets('an empty name is not saved', (tester) async {
      final session = AppSession.registeredDemo();
      await _open(tester, AppRoutes.settingsProfile, session: session);
      await tester.enterText(find.byKey(const ValueKey('profile-name')), '   ');
      await _tap(tester, find.text('Save'));
      expect(find.text('Enter your name.'), findsOneWidget);
      expect(session.userName, 'Rashid Ali');
    });

    testWidgets('Home greets with the edited first name', (tester) async {
      final session = AppSession.registeredDemo()..setUserName('Sameer Ali');
      await _open(tester, AppRoutes.home, session: session);
      expect(find.textContaining(', Sameer'), findsOneWidget);
      expect(find.text('SA'), findsOneWidget);
    });
  });
}
