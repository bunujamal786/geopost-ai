// A2 item 4: register and edit the house on the server (MockClient only).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/server_mode.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/app/session_store.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/data/registration_repository.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/screens/home/house_id_screen.dart';
import 'package:geopost_ai/screens/start/consent_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'server_auth_repository_test.dart' show FakeServer;
import 'server_house_test.dart' show base, houseJson, houseUuid, listJson;

final pin = const LatLng(-0.00321, 0.00654);

void fillDraft(RegistrationDraft d, {bool readings = false}) {
  d
    ..houseName = ' Kadavu House '
    ..road = 'Ponnad Road'
    ..area = 'Mongam'
    ..pinCode = '676123'
    ..landmark = 'Tea shop'
    ..confirmedEntrance = pin;
  if (readings) {
    d
      ..insideReading = LocationReading(
        latitude: -0.00325,
        longitude: 0.00650,
        accuracyMeters: 9,
        capturedAt: DateTime.utc(2026, 11, 30, 8),
      )
      ..entranceReading = LocationReading(
        latitude: -0.00322,
        longitude: 0.00655,
        accuracyMeters: 14.5,
        capturedAt: DateTime.utc(2026, 11, 30, 8, 2),
      );
  }
}

void main() {
  late FakeServer server;
  late AppSession session;
  late ServerRepositories srv;

  setUp(() {
    server = FakeServer();
    session = AppSession(consentGiven: true, store: MemorySessionStore());
    srv = ServerRepositories(session, baseUri: base, client: server.client);
  });

  group('submit -> POST /houses', () {
    test('no GPS reading: the pin only, no reading keys', () async {
      server.on('/houses', (201, houseJson()));
      srv.registration.update(fillDraft);
      final house = await srv.registration.submit();
      expect(server.last('/houses').method, 'POST');
      expect(server.last('/houses').body, {
        'house_name': 'Kadavu House',
        'road': 'Ponnad Road',
        'area': 'Mongam',
        'pin_code': '676123',
        'entrance': {'lat': -0.00321, 'lon': 0.00654},
        'landmarks': ['Tea shop'],
        'delivery_consent': true,
        'calls_allowed': false,
      });
      expect(house.houseId, 'GP-4QX-7MN-2KD');
      expect(srv.houses.current!.id, houseUuid);
      expect(session.registered, isTrue);
      expect(srv.registration.draft.hasEntrance, isFalse, reason: 'draft dropped');
    });

    test('three location values stay separate; calls choice sent', () async {
      server.on('/houses', (201, houseJson()));
      session.setCallsAllowed(true);
      srv.registration.update((d) => fillDraft(d, readings: true));
      await srv.registration.submit();
      final body = server.last('/houses').body!;
      expect(body['entrance'], {'lat': -0.00321, 'lon': 0.00654});
      expect(body['inside_reading'], {
        'lat': -0.00325,
        'lon': 0.00650,
        'accuracy_m': 9.0,
        'captured_at': '2026-11-30T08:00:00.000Z',
      });
      expect(body['entrance_reading'], {
        'lat': -0.00322,
        'lon': 0.00655,
        'accuracy_m': 14.5,
        'captured_at': '2026-11-30T08:02:00.000Z',
      });
      expect(body.containsKey('entrance_source'), isFalse, reason: 'a placed pin is never a GPS fix');
      expect(body['calls_allowed'], isTrue);
    });

    test('a reading rougher than the server allows is not sent', () async {
      server.on('/houses', (201, houseJson()));
      srv.registration.update((d) {
        fillDraft(d);
        d.insideReading = LocationReading(
          latitude: 1,
          longitude: 1,
          accuracyMeters: 1500,
          capturedAt: DateTime.utc(2026, 11, 30),
        );
      });
      await srv.registration.submit();
      expect(server.last('/houses').body!.containsKey('inside_reading'), isFalse);
    });

    test('errors: the field is named, its value never repeated', () async {
      server.on('/houses', (422, {'error': 'invalid_request', 'fields': ['pin_code', 'road']}));
      server.on('/houses', (409, {'error': 'too_many_houses'}));
      server.on('/houses', http.ClientException('Failed host lookup'));
      srv.registration.update(fillDraft);

      final e1 = await _fails(srv.registration.submit());
      expect(e1.message, 'Please check: PIN code, road.');
      expect(e1.fields, {'pin_code', 'road'});
      expect(e1.message, isNot(contains('676123')));
      expect(srv.registration.draft.hasEntrance, isTrue, reason: 'kept so it can be fixed');

      expect((await _fails(srv.registration.submit())).message, RegistrationException.tooManyHouses);
      expect((await _fails(srv.registration.submit())).message, AuthCopy.network);
      expect(session.registered, isFalse);
    });
  });

  group('saveHouseEdit -> PATCH /houses/{id}', () {
    setUp(() async {
      server.on('/houses', (200, listJson([houseJson(status: 'verified')])));
      server.on('/houses/$houseUuid', (200, houseJson(status: 'verified')));
      await srv.houses.load();
    });

    test('details only: no entrance key; pending again; House ID and QR kept', () async {
      srv.registration.startHouseEdit(srv.houses.house);
      srv.registration.update((d) => d.houseName = 'Kadavu Veedu');
      server.on('/houses/$houseUuid', (200, houseJson(name: 'Kadavu Veedu')));
      final house = await srv.registration.saveHouseEdit();
      final sent = server.last('/houses/$houseUuid');
      expect(sent.method, 'PATCH');
      expect(sent.body, {'house_name': 'Kadavu Veedu', 'road': 'Ponnad Road', 'area': 'Mongam', 'pin_code': '676123'});
      expect(house.reviewedByPilotTeam, isFalse);
      expect(house.houseId, 'GP-4QX-7MN-2KD');
      expect(house.qrToken, 'gpt1_srv_Q8x2mZ0pLkW4vB7nR1tY');
      expect(srv.houses.house.name, 'Kadavu Veedu');
    });

    test('a moved pin sends the new entrance only (no readings, no source)', () async {
      srv.registration.startHouseEdit(srv.houses.house);
      srv.registration.update((d) => d.confirmedEntrance = const LatLng(-0.00400, 0.00700));
      server.on('/houses/$houseUuid', (200, houseJson()));
      await srv.registration.saveHouseEdit();
      final body = server.last('/houses/$houseUuid').body!;
      expect(body['entrance'], {'lat': -0.004, 'lon': 0.007});
      expect(body.keys, isNot(contains('inside_reading')));
      expect(body.keys, isNot(contains('entrance_source')));
    });

    test('owner_only and network keep the old house', () async {
      server.on('/houses/$houseUuid', (403, {'error': 'owner_only'}));
      server.on('/houses/$houseUuid', http.ClientException('x'));
      for (final text in [RegistrationException.ownerOnly, AuthCopy.network]) {
        srv.registration.startHouseEdit(srv.houses.house);
        srv.registration.update((d) => d.houseName = 'Changed');
        expect((await _fails(srv.registration.saveHouseEdit())).message, text);
        expect(srv.houses.house.name, 'Kadavu House');
        expect(srv.houses.house.reviewedByPilotTeam, isTrue);
      }
    });
  });

  group('screens', () {
    Future<void> open(WidgetTester tester, String location) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final router = createRouter(initialLocation: location, session: session, server: srv, openUrl: (_) async => false);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
      await tester.pumpAndSettle();
    }

    testWidgets('Review: a refused PIN shows the text and marks the House row', (tester) async {
      server.on('/houses', (422, {'error': 'invalid_request', 'fields': ['pin_code']}));
      srv.registration.update(fillDraft);
      await open(tester, AppRoutes.regReview);
      await _tap(tester, find.byType(ConsentCheckbox));
      await _tap(tester, find.text('Create my House ID'));
      expect(find.text('Please check: PIN code.'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Your House ID is ready'), findsNothing);
    });

    testWidgets('Review: success opens the done screen with the server House ID', (tester) async {
      server.on('/houses', (201, houseJson()));
      srv.registration.update(fillDraft);
      await open(tester, AppRoutes.regReview);
      await _tap(tester, find.byType(ConsentCheckbox));
      await _tap(tester, find.text('Create my House ID'));
      expect(find.textContaining('GP-4QX-7MN-2KD'), findsWidgets);
    });

    testWidgets('House ID edit: a failed save gives the app text, not "saved"', (tester) async {
      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      await srv.houses.load();
      session.markRegistered();
      server.on('/houses/$houseUuid', http.ClientException('x'));
      await open(tester, AppRoutes.houseId);
      final screen = tester.widget<HouseIdScreen>(find.byType(HouseIdScreen));
      screen.registration.startHouseEdit(srv.houses.house);
      String? shown;
      try {
        await screen.registration.saveHouseEdit();
      } on RegistrationException catch (e) {
        shown = e.message;
      }
      expect(shown, AuthCopy.network);
      expect(find.text(HouseIdScreen.editSaved), findsNothing);
    });
  });
}

Future<RegistrationException> _fails(Future<Object?> f) async {
  try {
    await f;
  } on RegistrationException catch (e) {
    return e;
  }
  fail('expected a RegistrationException');
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}
