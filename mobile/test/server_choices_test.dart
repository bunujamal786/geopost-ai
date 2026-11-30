// A2 item 5: landmarks and the two choices on the server (MockClient only).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/server_mode.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/app/session_store.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/data/house_repository.dart';
import 'package:geopost_ai/data/registration_repository.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:http/http.dart' as http;

import 'server_auth_repository_test.dart' show FakeServer;
import 'server_house_test.dart' show base, houseJson, houseUuid, listJson;

const choicesPath = '/houses/$houseUuid/choices';
const landmarksPath = '/houses/$houseUuid/landmarks';

Map<String, Object?> withChoices({bool consent = true, bool calls = false, String access = 'owner'}) =>
    {...houseJson(access: access), if (access == 'owner') ...{'delivery_consent': consent, 'calls_allowed': calls}};

void main() {
  late FakeServer server;
  late AppSession session;
  late ServerRepositories srv;

  Future<void> loadHouse({bool consent = true, bool calls = false, String access = 'owner'}) async {
    server.on('/houses', (200, listJson([houseJson(access: access)])));
    server.on('/houses/$houseUuid', (200, withChoices(consent: consent, calls: calls, access: access)));
    await srv.houses.load();
  }

  setUp(() {
    server = FakeServer();
    session = AppSession(store: MemorySessionStore());
    srv = ServerRepositories(session, baseUri: base, client: server.client);
  });

  group('landmarks', () {
    setUp(() => loadHouse());

    test('saved with PUT, the server list is kept', () async {
      server.on(landmarksPath, (200, {...houseJson(), 'landmarks': ['Tea shop']}));
      await srv.houses.saveLandmarks(['Tea shop']);
      expect(server.last(landmarksPath).method, 'PUT');
      expect(server.last(landmarksPath).body, {'landmarks': ['Tea shop']});
      expect(srv.houses.landmarks, ['Tea shop']);
    });

    test('422 -> the same text LandmarkRules shows; the old list stays', () async {
      server.on(landmarksPath, (422, {'error': 'invalid_request', 'fields': ['landmarks']}));
      await expectLater(
        srv.houses.saveLandmarks(['Tea shop', 'tea shop']),
        throwsA(isA<HouseUnavailableException>().having((e) => e.message, 'message', 'That landmark is already added.')),
      );
      expect(srv.houses.landmarks, ['Tea shop', 'Blue gate']);
    });

    test('a 422 the app cannot explain -> "Please check: landmark."', () async {
      server.on(landmarksPath, (422, {'error': 'invalid_request', 'fields': ['landmarks']}));
      await expectLater(
        srv.houses.saveLandmarks(['Tea shop']),
        throwsA(isA<HouseUnavailableException>().having((e) => e.message, 'message', 'Please check: landmark.')),
      );
    });

    test('owner_only for a member, network -> texts; old list stays', () async {
      server.on(landmarksPath, (403, {'error': 'owner_only'}));
      server.on(landmarksPath, http.ClientException('x'));
      for (final text in [RegistrationException.ownerOnly, AuthCopy.network]) {
        await expectLater(
          srv.houses.saveLandmarks(['New one']),
          throwsA(isA<HouseUnavailableException>().having((e) => e.message, 'message', text)),
        );
        expect(srv.houses.landmarks, ['Tea shop', 'Blue gate']);
      }
    });
  });

  group('choices', () {
    test('the server values become the phone values on load (no PUT)', () async {
      await loadHouse(consent: true, calls: true);
      expect(session.consentGiven, isTrue);
      expect(session.callsAllowed, isTrue);
      expect(server.paths, isNot(contains(choicesPath)));
    });

    test('Allow calls on -> PUT only calls_allowed', () async {
      await loadHouse();
      server.on(choicesPath, (200, withChoices(calls: true)));
      session.setCallsAllowed(true);
      await pumpEventQueue();
      expect(server.last(choicesPath).method, 'PUT');
      expect(server.last(choicesPath).body, {'calls_allowed': true});
      expect(session.callsAllowed, isTrue);
    });

    test('delivery access off -> PUT delivery_consent false', () async {
      await loadHouse();
      server.on(choicesPath, (200, withChoices(consent: false)));
      session.withdrawConsent();
      await pumpEventQueue();
      expect(server.last(choicesPath).body, {'delivery_consent': false});
    });

    test('agreeing on Consent after a withdrawal sends true', () async {
      await loadHouse(consent: false);
      expect(session.consentGiven, isFalse);
      server.on(choicesPath, (200, withChoices(consent: true)));
      session.giveConsent();
      await pumpEventQueue();
      expect(server.last(choicesPath).body, {'delivery_consent': true});
    });

    test('network or 422: the old value comes back and the text is given', () async {
      await loadHouse();
      server.on(choicesPath, http.ClientException('x'));
      session.setCallsAllowed(true);
      await pumpEventQueue();
      expect(session.callsAllowed, isFalse);
      expect(srv.choiceError.value, AuthCopy.network);

      server.on(choicesPath, (422, {'error': 'invalid_request', 'fields': ['choices']}));
      session.setCallsAllowed(true);
      await pumpEventQueue();
      expect(session.callsAllowed, isFalse);
      expect(srv.choiceError.value, AuthCopy.somethingWrong);
    });

    test('a member: owner_only, the old value comes back', () async {
      await loadHouse(access: 'id_and_entrance');
      server.on(choicesPath, (403, {'error': 'owner_only'}));
      session.setCallsAllowed(true);
      await pumpEventQueue();
      expect(session.callsAllowed, isFalse);
      expect(srv.choiceError.value, RegistrationException.ownerOnly);
    });

    test('no house (register flow): nothing is sent', () async {
      session.setCallsAllowed(true);
      await pumpEventQueue();
      expect(server.paths, isEmpty);
    });

    test('Log out sends no choice change', () async {
      await loadHouse(calls: true);
      session.signOut();
      await pumpEventQueue();
      expect(server.paths, isNot(contains(choicesPath)));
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

    testWidgets('Settings: a failed Allow calls save flips back and says why', (tester) async {
      await loadHouse();
      server.on(choicesPath, http.ClientException('x'));
      await open(tester, AppRoutes.settings);
      final row = find.ancestor(of: find.text('Allow calls'), matching: find.byType(MergeSemantics)).first;
      final toggle = find.descendant(of: row, matching: find.byType(Switch));
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(session.callsAllowed, isFalse);
      expect(tester.widget<Switch>(toggle).value, isFalse, reason: 'the old value shows again');
      expect(find.text(AuthCopy.network), findsOneWidget);
    });

    testWidgets('Photo and landmarks: a failed save keeps the old list and says why', (tester) async {
      await loadHouse();
      session.markRegistered();
      server.on(landmarksPath, http.ClientException('x'));
      await open(tester, AppRoutes.photo);
      final remove = find.bySemanticsLabel(RegExp('Remove Tea shop'));
      if (remove.evaluate().isNotEmpty) {
        await tester.tap(remove.first);
        await tester.pumpAndSettle();
      }
      final save = find.textContaining('Save');
      await tester.ensureVisible(save.last);
      await tester.pumpAndSettle();
      await tester.tap(save.last);
      await tester.pumpAndSettle();
      expect(find.text(AuthCopy.network), findsOneWidget);
      expect(find.text('Tea shop'), findsWidgets);
      expect(srv.houses.landmarks, ['Tea shop', 'Blue gate']);
    });
  });
}
