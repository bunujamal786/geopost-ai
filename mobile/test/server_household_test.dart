// A2 item 6: household members and the access activity on the server
// (MockClient only).

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/api/api_client.dart';
import 'package:geopost_ai/app/router.dart';
import 'package:geopost_ai/app/routes.dart';
import 'package:geopost_ai/app/server_mode.dart';
import 'package:geopost_ai/app/session.dart';
import 'package:geopost_ai/app/session_store.dart';
import 'package:geopost_ai/data/auth_repository.dart';
import 'package:geopost_ai/data/household_repository.dart';
import 'package:geopost_ai/data/server_household_repository.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'server_auth_repository_test.dart' show FakeServer;
import 'server_house_test.dart' show base, houseJson, houseUuid, listJson;

const membersPath = '/houses/$houseUuid/members';
const activityPath = '/houses/$houseUuid/activity';
const memberId = '0b7e0000-0000-4000-8000-0000000000b1';

Map<String, Object?> ownerRow() => {
  'id': '0b7e0000-0000-4000-8000-0000000000b0',
  'name': 'Fathima P',
  'relationship': 'owner',
  'access': 'full',
  'phone_last4': '3210',
  'status': 'active',
  'is_owner': true,
};

Map<String, Object?> memberRow({String? last4 = '0873', String name = 'Sameera K', String access = 'id_and_entrance'}) => {
  'id': memberId,
  'name': name,
  'relationship': 'spouse',
  'access': access,
  'phone_last4': last4,
  'status': last4 == null ? 'active' : 'invited',
  'is_owner': false,
};

void main() {
  late FakeServer server;
  late ServerHouseholdRepository repo;
  final now = DateTime(2026, 11, 30, 15);

  setUp(() {
    server = FakeServer();
    repo = ServerHouseholdRepository(api: ApiClient(baseUri: base, client: server.client), clock: () => now);
  });

  group('members', () {
    setUp(() async {
      server.on(membersPath, (200, {'members': [ownerRow()]}));
      server.on(activityPath, (200, {'activity': <Object>[]}));
      await repo.load(houseUuid, owner: true);
    });

    test('load: owner row, last 4 only', () {
      expect(repo.members.single.isOwner, isTrue);
      expect(repo.members.single.name, 'Fathima P (You)');
      expect(repo.members.single.maskedPhone, '+91 •••••• 3210');
      expect(repo.isDemo, isFalse);
    });

    test('add with a mobile: +91 in the body only; only the last 4 come back', () async {
      server.on(membersPath, (201, memberRow()));
      final m = await repo.invite(name: ' Sameera K ', mobile: '94470 10873', relation: 'Spouse', access: MemberAccess.idAndEntrance);
      final sent = server.sent.lastWhere((s) => s.path == membersPath && s.method == 'POST');
      expect(sent.body, {'name': 'Sameera K', 'relationship': 'spouse', 'access': 'id_and_entrance', 'mobile': '+919447010873'});
      expect(m.maskedPhone, '+91 •••••• 0873');
      expect(m.status, MemberStatus.invited);
      expect(repo.members.map((m) => m.maskedPhone).join(' '), isNot(contains('94470')));
    });

    test('add without a mobile: no mobile key; never "full"', () async {
      server.on(membersPath, (201, memberRow(last4: null, access: 'id_only')));
      final m = await repo.invite(name: 'Ayisha', mobile: '', relation: 'Child', access: MemberAccess.idOnly);
      final sent = server.sent.lastWhere((s) => s.path == membersPath && s.method == 'POST');
      expect(sent.body!.containsKey('mobile'), isFalse);
      expect(sent.body!['access'], 'id_only');
      expect(m.maskedPhone, isEmpty);
      expect(m.status, MemberStatus.active);
    });

    test('edit a member; the owner row sends the name only', () async {
      server.on(membersPath, (201, memberRow()));
      await repo.invite(name: 'Sameera K', mobile: '', relation: 'Spouse', access: MemberAccess.idAndEntrance);
      server.on('$membersPath/$memberId', (200, memberRow(name: 'Sameera Rashid', access: 'id_only')));
      final m = await repo.updateMember(memberId, name: 'Sameera Rashid', mobile: '', relation: 'Spouse', access: MemberAccess.idOnly);
      expect(server.last('$membersPath/$memberId').method, 'PATCH');
      expect(server.last('$membersPath/$memberId').body, {'name': 'Sameera Rashid', 'relationship': 'spouse', 'access': 'id_only'});
      expect(m.access, MemberAccess.idOnly);

      final ownerPath = '$membersPath/${ownerRow()['id']}';
      server.on(ownerPath, (200, {...ownerRow(), 'name': 'Fathima Rahman'}));
      await repo.updateMember(ownerRow()['id']! as String, name: 'Fathima Rahman (You)', mobile: '', relation: 'Owner', access: MemberAccess.idAndEntrance);
      expect(server.last(ownerPath).body, {'name': 'Fathima Rahman'});
      expect(repo.members.first.name, 'Fathima Rahman (You)');
    });

    test('remove; the owner row cannot be removed', () async {
      server.on(membersPath, (201, memberRow()));
      await repo.invite(name: 'Sameera K', mobile: '', relation: 'Spouse', access: MemberAccess.idAndEntrance);
      server.on('$membersPath/$memberId', (204, null));
      await repo.remove(memberId);
      expect(server.last('$membersPath/$memberId').method, 'DELETE');
      expect(repo.members, hasLength(1));

      final ownerPath = '$membersPath/${ownerRow()['id']}';
      server.on(ownerPath, (409, {'error': 'owner_row'}));
      await expectLater(repo.remove(ownerRow()['id']! as String),
          throwsA(isA<HouseholdException>().having((e) => e.message, 'm', HouseholdException.ownerRow)));
      expect(repo.members, hasLength(1));
    });

    test('errors: too_many_members, invalid_access, network', () async {
      server.on(membersPath, (409, {'error': 'too_many_members'}));
      server.on(membersPath, (422, {'error': 'invalid_access'}));
      server.on(membersPath, http.ClientException('x'));
      for (final text in [HouseholdException.tooManyMembers, AuthCopy.somethingWrong, AuthCopy.network]) {
        await expectLater(
          repo.invite(name: 'X', mobile: '', relation: 'Other', access: MemberAccess.idOnly),
          throwsA(isA<HouseholdException>().having((e) => e.message, 'm', text)),
        );
      }
      expect(repo.members, hasLength(1));
    });

    test('not on the server yet: no links, report fails, partner-side logs do nothing', () async {
      expect(repo.activeLinks, isEmpty);
      await expectLater(repo.reportWrongLocation(reason: 'x'),
          throwsA(isA<HouseholdException>().having((e) => e.message, 'm', HouseholdException.reportNotOnServer)));
      final before = server.sent.length;
      repo.logNavigationStarted(partner: 'Anil', time: '10:00');
      repo.logCallRequested(partner: 'Anil', time: '10:00');
      expect(repo.events, isEmpty);
      expect(server.sent.length, before);
    });

    test('clear drops members and events', () {
      repo.clear();
      expect(repo.members, isEmpty);
      expect(repo.events, isEmpty);
    });
  });

  group('activity', () {
    test('GET ?days=30, newest first, mapped to the app texts', () async {
      final seen = <Uri>[];
      final api = ApiClient(
        baseUri: base,
        client: jsonClient((r) {
          seen.add(r.url);
          return r.url.path.endsWith('/members') ? {'members': [ownerRow()]} : {
            'activity': [
              {'kind': 'call_requested', 'at': '2026-11-30T09:40:00+00:00', 'who': 'Anil · Mongam Demo Hub', 'details': {}},
              {'kind': 'entrance_viewed', 'at': '2026-11-30T09:30:00+00:00', 'who': 'Anil · Mongam Demo Hub', 'details': {}},
              {'kind': 'calls_allowed_changed', 'at': '2026-11-29T12:00:00+00:00', 'who': 'You', 'details': {'value': true}},
              {'kind': 'member_added', 'at': '2026-11-20T12:00:00+00:00', 'who': 'You', 'details': {}},
              {'kind': 'house_verification_changed', 'at': '2026-11-20T11:00:00+00:00', 'who': 'Pilot team', 'details': {'status': 'verified'}},
              {'kind': 'something_new', 'at': '2026-11-20T10:00:00+00:00', 'who': 'You', 'details': {}},
            ],
          };
        }),
      );
      final r = ServerHouseholdRepository(api: api, clock: () => now);
      await r.load(houseUuid, owner: true);
      expect(seen.last.path, '/api/v1$activityPath');
      expect(seen.last.queryParameters, {'days': '30'});
      expect(r.events.map((e) => e.title), [
        'Call requested',
        'Delivery partner opened the entrance',
        'Calls turned on',
        'Member added',
        'House ID verified',
      ]);
      expect(r.events.first.kind, AccessEventKind.callRequested);
      expect(r.events.first.detail, 'Anil · Mongam Demo Hub asked to call you about a parcel. Both numbers stay hidden.');
      expect(r.events.first.day, 'TODAY');
      expect(r.events[2].day, 'YESTERDAY');
      expect(r.events[3].day, '20 NOV');
    });

    test('a member loads no activity', () async {
      server.on(membersPath, (200, {'members': [{'name': 'Fathima P', 'relationship': 'owner'}]}));
      await repo.load(houseUuid, owner: false);
      expect(server.paths, [membersPath]);
      expect(repo.members.single.maskedPhone, isEmpty);
    });
  });

  group('wired in (ServerRepositories)', () {
    late AppSession session;
    late ServerRepositories srv;

    setUp(() {
      session = AppSession(consentGiven: true, store: MemorySessionStore());
      srv = ServerRepositories(session, baseUri: base, client: server.client);
      server.on('/houses', (200, listJson([houseJson()])));
      server.on('/houses/$houseUuid', (200, houseJson()));
      server.on(membersPath, (200, {'members': [ownerRow(), memberRow()]}));
      server.on(activityPath, (200, {'activity': <Object>[]}));
    });

    test('the house loads -> members and activity load; Log out clears them', () async {
      await srv.houses.load();
      await pumpEventQueue();
      expect(srv.household.members, hasLength(2));
      expect(server.paths, containsAll([membersPath, activityPath]));
      session.signOut();
      expect(srv.household.members, isEmpty);
    });

    testWidgets('Household screen lists the server members, last 4 only', (tester) async {
      await srv.houses.load();
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final router = createRouter(initialLocation: AppRoutes.household, session: session, server: srv, openUrl: (_) async => false);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(theme: GeoTheme.light(), routerConfig: router));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sameera K'), findsWidgets);
      expect(find.textContaining('9447'), findsNothing);
    });
  });
}

/// A MockClient that answers every request with 200 and [answer]'s JSON.
http.Client jsonClient(Map<String, Object?> Function(http.Request r) answer) =>
    MockClient((r) async => http.Response.bytes(utf8.encode(jsonEncode(answer(r))), 200,
        headers: {'content-type': 'application/json; charset=utf-8'}));
