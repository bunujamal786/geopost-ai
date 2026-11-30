// A2 item 3: the resident's house read from the server (MockClient only).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/api/api_client.dart';
import 'package:geopost_ai/api/house_api.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/server_mode.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/app/session_store.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/data/house_repository.dart';
import 'package:geopost_ai/data/server_house_repository.dart';
import 'package:geopost_ai/screens/home/house_load_view.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:http/http.dart' as http;

import 'server_auth_repository_test.dart' show FakeServer;

final base = Uri.parse('http://192.168.1.12:8000');
const houseUuid = '6f1c2a9e-0000-4000-8000-00000000a001';

/// A house as B3 returns it. [access] picks the view, like the server does.
Map<String, Object?> houseJson({
  String id = houseUuid,
  String access = 'owner',
  String status = 'pending',
  String name = 'Kadavu House',
  String source = 'resident_confirmed',
}) => {
  'id': id,
  'house_code': 'GP-4QX-7MN-2KD',
  'house_name': name,
  'address': {'road': 'Ponnad Road', 'area': 'Mongam', 'pin': '676123'},
  'my_access': access,
  'verification_status': status,
  if (access != 'id_only') ...{
    'entrance': {'lat': -0.00321, 'lon': 0.00654},
    'entrance_note': 'Green gate.',
    'landmarks': ['Tea shop', 'Blue gate'],
    'photos': {'gate': true, 'house': false},
  },
  if (access == 'owner') ...{
    'delivery_consent': true,
    'calls_allowed': false,
    'entrance_source': source,
    'has_inside_reading': true,
    'has_entrance_reading': false,
    'qr_token': 'gpt1_srv_Q8x2mZ0pLkW4vB7nR1tY',
  },
};

Map<String, Object?> listJson(List<Map<String, Object?>> houses) => {
  'houses': [
    for (final h in houses)
      {
        for (final k in ['id', 'house_code', 'house_name', 'address', 'my_access', 'verification_status']) k: h[k],
      },
  ],
};

void main() {
  late FakeServer server;
  late ServerHouseRepository repo;

  setUp(() {
    server = FakeServer();
    repo = ServerHouseRepository(api: HouseApi(ApiClient(baseUri: base, client: server.client)));
  });

  group('JSON -> app house', () {
    test('owner view', () {
      final h = ServerHouse.fromJson(houseJson(status: 'verified', source: 'gps_reading'));
      expect(h.isOwner, isTrue);
      expect(h.summary.name, 'Kadavu House');
      expect(h.summary.houseId, 'GP-4QX-7MN-2KD');
      expect(h.summary.shortAddress, 'Ponnad Road, Mongam 676123');
      expect(h.summary.fullAddress, 'Ponnad Road, Mongam 676123');
      expect((h.summary.road, h.summary.area, h.summary.pinCode), ('Ponnad Road', 'Mongam', '676123'));
      expect(h.summary.reviewedByPilotTeam, isTrue);
      expect(h.summary.entranceSource, EntranceSource.gpsReading);
      expect(h.summary.showsEntrance, isTrue);
      expect(h.summary.entrance.latitude, closeTo(-0.00321, 1e-9));
      expect(h.summary.qrToken, 'gpt1_srv_Q8x2mZ0pLkW4vB7nR1tY');
      expect(h.landmarks, ['Tea shop', 'Blue gate']);
      expect((h.gatePhoto, h.housePhoto), (true, false));
      expect((h.deliveryConsent, h.callsAllowed), (true, false));
    });

    test('pending and needs_retake are not verified; a hand-placed pin stays resident-confirmed', () {
      for (final status in ['pending', 'needs_retake']) {
        final h = ServerHouse.fromJson(houseJson(status: status));
        expect(h.summary.reviewedByPilotTeam, isFalse, reason: status);
        expect(h.summary.entranceSource, EntranceSource.residentConfirmed);
      }
    });

    test('id_and_entrance member: entrance and landmarks, no QR, no choices', () {
      final h = ServerHouse.fromJson(houseJson(access: 'id_and_entrance'));
      expect(h.access, HouseAccess.idAndEntrance);
      expect(h.summary.showsEntrance, isTrue);
      expect(h.landmarks, hasLength(2));
      expect(h.summary.qrToken, isEmpty);
      expect(h.callsAllowed, isNull);
    });

    test('id_only member: no entrance, landmarks or photos', () {
      final h = ServerHouse.fromJson(houseJson(access: 'id_only'));
      expect(h.access, HouseAccess.idOnly);
      expect(h.summary.showsEntrance, isFalse);
      expect(h.landmarks, isEmpty);
      expect((h.gatePhoto, h.housePhoto), (false, false));
      expect(h.summary.qrToken, isEmpty);
    });

    test('a broken answer is bad_response (nothing of it kept)', () {
      expect(
        () => ServerHouse.fromJson({'house_name': 'Kadavu House'}),
        throwsA(isA<ApiException>().having((e) => e.toString(), 'text', 'ApiException(bad_response)')),
      );
    });
  });

  group('load', () {
    test('no house -> none (register flow)', () async {
      server.on('/houses', (200, {'houses': <Object>[]}));
      await repo.load();
      expect(repo.loadState, HouseLoad.none);
      expect(repo.current, isNull);
      expect(server.paths, ['/houses']);
    });

    test('two houses -> the most recently created (last in the list)', () async {
      const older = '6f1c2a9e-0000-4000-8000-00000000a000';
      server.on('/houses', (200, listJson([houseJson(id: older, name: 'Old'), houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      await repo.load();
      expect(repo.loadState, HouseLoad.ready);
      expect(server.paths, ['/houses', '/houses/$houseUuid']);
      expect(repo.house.name, 'Kadavu House');
      expect(repo.viewerIsOwner, isTrue);
      expect(repo.landmarks, ['Tea shop', 'Blue gate']);
      expect(repo.hasEntrancePhoto, isTrue);
      expect(repo.isDemo, isFalse);
    });

    test('a member view -> not the owner', () async {
      server.on('/houses', (200, listJson([houseJson(access: 'id_only')])));
      server.on('/houses/$houseUuid', (200, houseJson(access: 'id_only')));
      await repo.load();
      expect(repo.viewerIsOwner, isFalse);
      expect(repo.house.showsEntrance, isFalse);
    });

    test('404 not_found on the house -> none', () async {
      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (404, {'error': 'not_found'}));
      await repo.load();
      expect(repo.loadState, HouseLoad.none);
    });

    test('no network -> failed with the A1 text; Try again loads it', () async {
      server.on('/houses', http.ClientException('Failed host lookup'));
      await repo.load();
      expect(repo.loadState, HouseLoad.failed);
      expect(repo.loadError, AuthCopy.network);
      expect(repo.current, isNull, reason: 'no old copy');

      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      await repo.reload();
      expect(repo.loadState, HouseLoad.ready);
      expect(repo.loadError, isNull);
    });

    test('a server error -> failed with the general text', () async {
      server.on('/houses', (500, null));
      await repo.load();
      expect(repo.loadError, AuthCopy.somethingWrong);
    });

    test('clear drops everything; a late answer is ignored', () async {
      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      final loading = repo.load();
      repo.clear();
      await loading;
      expect(repo.loadState, HouseLoad.none);
      expect(repo.current, isNull);
      expect(repo.house.name, isEmpty);
      expect(repo.landmarks, isEmpty);
    });

    test('not on the server yet: no notifications, share link fails', () async {
      expect(repo.notifications, isEmpty);
      await expectLater(
        repo.createShareLink(const ShareRequest(
          recipient: ShareRecipient.familyOrFriend,
          duration: ShareDuration.oneHour,
          includeLandmarks: true,
          includePhoto: false,
        )),
        throwsA(isA<HouseUnavailableException>()
            .having((e) => e.message, 'message', ServerHouseRepository.shareNotOnServer)),
      );
    });

    test('nothing of the house reaches debugPrint', () async {
      final logs = <String>[];
      final old = debugPrint;
      debugPrint = (m, {wrapWidth}) => logs.add(m ?? '');
      addTearDown(() => debugPrint = old);
      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      await repo.load();
      server.on('/houses', (503, {'error': 'Kadavu House Ponnad Road'}));
      await repo.load();
      final all = logs.join('\n');
      for (final secret in ['Kadavu', 'Ponnad', '676123', 'GP-4QX', houseUuid, '0.00321', 'gpt1_', 'Tea shop']) {
        expect(all, isNot(contains(secret)), reason: secret);
      }
    });
  });

  group('after sign-in (ServerRepositories)', () {
    late AppSession session;
    late ServerRepositories srv;

    setUp(() {
      session = AppSession(store: MemorySessionStore());
      srv = ServerRepositories(session, baseUri: base, client: server.client);
    });

    test('no house -> not registered (Consent -> register flow)', () async {
      server.on('/houses', (200, {'houses': <Object>[]}));
      await srv.auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1');
      expect(session.registered, isFalse);
      expect(server.paths, ['/auth/login', '/me', '/houses']);
    });

    test('a house -> registered (Home), loaded before sign-in returns', () async {
      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      await srv.auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1');
      expect(session.registered, isTrue);
      expect(srv.houses.house.houseId, 'GP-4QX-7MN-2KD');
    });

    test('server not reachable for the house -> Home (Try again), never the register flow', () async {
      server.on('/houses', http.ClientException('Failed host lookup'));
      await srv.auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1');
      expect(session.registered, isTrue);
      expect(srv.houses.loadState, HouseLoad.failed);
    });

    test('a partner sign-in loads no house', () async {
      server.role = 'delivery_partner';
      await srv.auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1', partner: true);
      expect(server.paths, isNot(contains('/houses')));
    });

    test('Log out clears the house and ends the server session', () async {
      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      await srv.auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1');
      session.signOut();
      expect(srv.houses.current, isNull);
      expect(srv.houses.loadState, HouseLoad.none);
      expect(session.registered, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(server.paths.last, '/auth/logout');
      expect(srv.auth.isSignedIn, isFalse);
    });
  });

  group('screens', () {
    late AppSession session;
    late ServerRepositories srv;

    Future<void> open(WidgetTester tester, String location) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final router = createRouter(
        initialLocation: location,
        session: session,
        server: srv,
        openUrl: (_) async => false,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
      await tester.pumpAndSettle();
    }

    setUp(() {
      session = AppSession(consentGiven: true, store: MemorySessionStore());
      srv = ServerRepositories(session, baseUri: base, client: server.client);
    });

    testWidgets('Home and House ID show the server house', (tester) async {
      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      await srv.houses.load();
      await open(tester, AppRoutes.home);
      expect(find.text('Kadavu House'), findsWidgets);
      expect(find.text('Navigate'), findsOneWidget);

      await open(tester, AppRoutes.houseId);
      expect(find.text('GP-4QX-7MN-2KD'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('QR code for this house')), findsOneWidget);
      expect(find.text('Navigate'), findsOneWidget);
    });

    testWidgets('server down: the A1 text + Try again; Try again shows the house', (tester) async {
      server.on('/houses', http.ClientException('Failed host lookup'));
      await srv.auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1');
      await open(tester, AppRoutes.home);
      expect(find.text(AuthCopy.network), findsOneWidget);
      expect(find.text('Kadavu House'), findsNothing);

      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      await tester.tap(find.text(HouseLoadGate.tryAgain));
      await tester.pumpAndSettle();
      expect(find.text(AuthCopy.network), findsNothing);
      expect(find.text('Kadavu House'), findsWidgets);
    });

    testWidgets('Try again that finds no house opens the register flow', (tester) async {
      server.on('/houses', http.ClientException('Failed host lookup'));
      await srv.auth.signInWithPassword(mobile: '9876543210', password: 'Secret-pass1');
      await open(tester, AppRoutes.houseId);
      expect(find.text(AuthCopy.network), findsOneWidget);
      server.on('/houses', (200, {'houses': <Object>[]}));
      await tester.tap(find.text(HouseLoadGate.tryAgain));
      await tester.pumpAndSettle();
      expect(session.registered, isFalse);
      expect(find.text(AuthCopy.network), findsNothing);
      expect(find.text('GP-4QX-7MN-2KD'), findsNothing);
    });

    testWidgets('id_only member: no Navigate, no photo row, no QR', (tester) async {
      server.on('/houses', (200, listJson([houseJson(access: 'id_only')])));
      server.on('/houses/$houseUuid', (200, houseJson(access: 'id_only')));
      await srv.houses.load();
      await open(tester, AppRoutes.home);
      expect(find.text('Kadavu House'), findsWidgets);
      expect(find.text('Navigate'), findsNothing);
      expect(find.text('Gate photo & landmarks'), findsNothing);
      expect(find.text('Add gate photo'), findsNothing);

      await open(tester, AppRoutes.houseId);
      expect(find.text('GP-4QX-7MN-2KD'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('QR code for this house')), findsNothing);
      expect(find.text('Navigate'), findsNothing);
    });
  });
}
