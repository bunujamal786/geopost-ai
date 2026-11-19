// =====================================================================
// DEMO DATA — NOT REAL.
//
// Every piece of placeholder data the UI shows before the backend exists
// (Stage 5+) belongs in this file, so it is easy to find and remove.
// Nothing here is sent anywhere, stored on disk or logged.
// =====================================================================

import 'dart:math';

import 'package:latlong2/latlong.dart';

import 'auth_repository.dart';
import 'house_repository.dart';
import 'household_repository.dart';
import 'registration_repository.dart';

/// Demo sign-in. Accepts any valid-format mobile number, any non-empty
/// password and any 6-digit code. No account is checked and no SMS is sent.
/// State is in memory only and is lost when the app closes.
class DemoAuthRepository implements AuthRepository {
  String? _pendingMobile;
  bool _signedIn = false;

  bool get isSignedIn => _signedIn;

  @override
  bool get isDemo => true;

  @override
  String? get pendingMaskedMobile =>
      _pendingMobile == null ? null : maskIndianMobile(_pendingMobile!);

  @override
  Future<void> signInWithPassword({
    required String mobile,
    required String password,
  }) async {
    _checkMobile(mobile);
    if (password.isEmpty) throw const AuthException('Enter your password.');
    _signedIn = true;
  }

  @override
  Future<void> requestOtp(String mobile) async {
    _checkMobile(mobile);
    _pendingMobile = normaliseMobile(mobile);
  }

  @override
  Future<void> verifyOtp(String code) async {
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      throw const AuthException('Enter all 6 digits of the code.');
    }
    _signedIn = true;
    _pendingMobile = null;
  }

  @override
  Future<void> signOut() async {
    _signedIn = false;
    _pendingMobile = null;
  }

  void _checkMobile(String mobile) {
    final error = validateIndianMobile(mobile);
    if (error != null) throw AuthException(error);
  }
}

/// Wording for the visible demo notices.
abstract final class DemoCopy {
  static const signInNotice =
      'No account is checked and no code is sent. '
      'Any valid mobile number, any password and any 6 digits will work.';
  static const unavailable = 'Not available in the demo.';
  static const shareNotCreated =
      'Demo: no link was created. Secure sharing needs the backend.';
  static const navigationUnavailable =
      'Demo: turn-by-turn directions are not connected yet.';
  static const cameraUnavailable = 'Demo: the camera is not connected yet.';
}

/// Fictional resident shown on Home ("Good morning, Rashid").
abstract final class DemoResident {
  static const firstName = 'Rashid';
  static const initials = 'RA';
}

/// Fictional house from the approved design.
///
/// The QR token is random characters with no meaning (generated once with a
/// cryptographic random source). It holds no coordinates, address, name or
/// House ID.
///
/// The entrance point is the vertex-average centre of the Manjeri–Mongam
/// pilot polygon, rounded. It is not a real house or a KML point record; it
/// only places the demo pin on the Navigate map and is never shown as text.
const demoHouse = HouseSummary(
  name: 'Rose Cottage',
  shortAddress: 'Kozhithai Road, Mongam, Manjeri',
  fullAddress: 'Kozhithai Road, Mongam, Manjeri, Malappuram, Kerala 676121',
  houseId: 'GP-7K4-92M-Q31',
  qrToken: 'gpt1_demo_dg6BPpp1RMPJVnfuqm8gvUcE',
  reviewedByPilotTeam: true,
  entranceSource: EntranceSource.residentConfirmed,
  entrance: LatLng(11.1477, 76.0447),
  householdCount: 4,
  activeLinks: 1,
);

const demoLandmarks = ['India Post, Olamathil', 'Blue gate', 'Opposite the mosque'];

const demoNotifications = [
  HouseNotification(
    id: 'n1',
    title: 'Delivery partner opened your entrance',
    body: 'Link for Rose Cottage, valid until tomorrow 10:42.',
    when: '10:42',
    unread: true,
  ),
  HouseNotification(
    id: 'n2',
    title: 'Moideen Haji has not accepted yet',
    body: 'Invite sent yesterday. Resend it if needed.',
    when: 'Mon',
    unread: true,
  ),
  HouseNotification(
    id: 'n3',
    title: 'Your House ID was verified',
    body: 'The pilot team reviewed Rose Cottage.',
    when: 'Sun',
    unread: false,
  ),
  HouseNotification(
    id: 'n4',
    title: 'Delivery link expired',
    body: 'The 24 hour link ended on its own.',
    when: 'Sat',
    unread: false,
  ),
];

/// In-memory demo house. Changes (landmarks, read state) last until the app
/// closes. Sharing always fails with a clear demo message.
class DemoHouseRepository extends HouseRepository {
  DemoHouseRepository({this._house = demoHouse});

  HouseSummary _house;

  @override
  HouseSummary get house => _house;

  @override
  void registerHouse(HouseSummary house) {
    _house = house;
    notifyListeners();
  }
  List<String> _landmarks = List.of(demoLandmarks);
  List<HouseNotification> _notifications = List.of(demoNotifications);

  @override
  bool get isDemo => true;

  @override
  bool get hasEntrancePhoto => false;

  @override
  List<String> get landmarks => List.unmodifiable(_landmarks);

  @override
  Future<void> saveLandmarks(List<String> landmarks) async {
    _landmarks = List.of(landmarks);
    notifyListeners();
  }

  @override
  List<HouseNotification> get notifications =>
      List.unmodifiable(_notifications);

  @override
  Future<void> markAllNotificationsRead() async {
    _notifications = [for (final n in _notifications) n.markRead()];
    notifyListeners();
  }

  @override
  Future<void> createShareLink(ShareRequest request) async {
    throw const HouseUnavailableException(DemoCopy.shareNotCreated);
  }
}

/// Demo registration: keeps the draft in memory and issues a demo House ID
/// (pending verification) with a fresh opaque QR token. Nothing is sent.
class DemoRegistrationRepository extends RegistrationRepository {
  DemoRegistrationRepository({required this.houses, Random? random})
    : _random = random ?? Random.secure();

  final HouseRepository houses;
  final Random _random;
  RegistrationDraft _draft = RegistrationDraft();

  @override
  bool get isDemo => true;

  @override
  RegistrationDraft get draft => _draft;

  @override
  void update(void Function(RegistrationDraft draft) change) {
    change(_draft);
    notifyListeners();
  }

  @override
  void reset() {
    _draft = RegistrationDraft();
    notifyListeners();
  }

  static const _idAlphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
  static const _tokenAlphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

  String _pick(String alphabet, int n) => List.generate(
    n,
    (_) => alphabet[_random.nextInt(alphabet.length)],
  ).join();

  @override
  Future<HouseSummary> submit() async {
    final d = _draft;
    if (!d.hasEntrance || !d.hasDetails) {
      throw StateError('Entrance pin and house name are required.');
    }
    final shortAddress = d.addressLine.isEmpty ? 'Address not added' : d.addressLine;
    final house = HouseSummary(
      name: d.houseName.trim(),
      shortAddress: shortAddress,
      fullAddress: shortAddress,
      houseId: 'GP-${_pick(_idAlphabet, 3)}-${_pick(_idAlphabet, 3)}-${_pick(_idAlphabet, 3)}',
      qrToken: 'gpt1_demo_${_pick(_tokenAlphabet, 24)}',
      reviewedByPilotTeam: false, // pending verification by the pilot team
      entranceSource: EntranceSource.residentConfirmed,
      entrance: d.confirmedEntrance!,
      householdCount: 1,
      activeLinks: 0,
    );
    houses.registerHouse(house);
    if (d.landmark.trim().isNotEmpty) {
      await houses.saveLandmarks([d.landmark.trim()]);
    } else {
      await houses.saveLandmarks(const []);
    }
    return house;
  }
}

/// Fake address lookup for tests and offline demos: returns [address] for
/// every point (use [PlaceAddress.empty] to simulate "no name on the map").
class DemoReverseGeocoder implements ReverseGeocoder {
  const DemoReverseGeocoder([this.address = PlaceAddress.empty]);

  final PlaceAddress address;

  @override
  Future<PlaceAddress> lookup(LatLng point) async => address;
}

/// Fake search for tests and offline demos.
class DemoAddressSearch implements AddressSearch {
  const DemoAddressSearch([this.results = const []]);

  final List<PlaceResult> results;

  @override
  Future<List<PlaceResult>> search(String query) async => results;
}

/// Demo household. [fullDemo] gives the design's four members and access log
/// (Rose Cottage); otherwise only the owner ("Only you so far") for a house
/// registered in this session.
class DemoHouseholdRepository extends HouseholdRepository {
  DemoHouseholdRepository({bool fullDemo = true})
    : _members = [
        const HouseholdMember(
          id: 'm-owner',
          name: 'Rashid Ali (You)',
          relation: 'Owner',
          maskedPhone: '+91 98•••• 4521',
          status: MemberStatus.active,
          access: MemberAccess.idAndEntrance,
          addedOn: '10 Nov 2026',
          isOwner: true,
        ),
        if (fullDemo) ...const [
          HouseholdMember(
            id: AppDemoIds.member,
            name: 'Sameera Rashid',
            relation: 'Spouse',
            maskedPhone: '+91 94•••• 0873',
            status: MemberStatus.active,
            access: MemberAccess.idAndEntrance,
            addedOn: '12 Nov 2026',
          ),
          HouseholdMember(
            id: 'm-demo-02',
            name: 'Ayisha Rashid',
            relation: 'Child',
            maskedPhone: '+91 81•••• 3340',
            status: MemberStatus.active,
            access: MemberAccess.idOnly,
            addedOn: '12 Nov 2026',
          ),
          HouseholdMember(
            id: 'm-demo-03',
            name: 'Moideen Haji',
            relation: 'Parent',
            maskedPhone: '+91 99•••• 7712',
            status: MemberStatus.invited,
            access: MemberAccess.idOnly,
            addedOn: '17 Nov 2026',
          ),
        ],
      ],
      _events = fullDemo ? List.of(_demoEvents) : [],
      _links = fullDemo ? ['Delivery partner, expires in 23 hours'] : [];

  final List<HouseholdMember> _members;
  final List<AccessEvent> _events;
  final List<String> _links;
  int _next = 10;
  final List<String> reports = [];

  static const _demoEvents = [
    AccessEvent(day: 'TODAY', time: '10:42', title: 'Delivery partner opened the entrance', detail: 'Link still active', kind: AccessEventKind.entranceOpened),
    AccessEvent(day: 'TODAY', time: '09:15', title: 'Sameera Rashid viewed the House ID', detail: 'Household member', kind: AccessEventKind.memberViewed),
    AccessEvent(day: 'YESTERDAY', time: '20:05', title: 'Invite sent to Moideen Haji', detail: 'Waiting for him to accept', kind: AccessEventKind.invite),
    AccessEvent(day: 'YESTERDAY', time: '18:30', title: 'Delivery link expired', detail: '24 hour link ended on its own', kind: AccessEventKind.linkExpired),
  ];

  @override
  bool get isDemo => true;

  @override
  List<HouseholdMember> get members => List.unmodifiable(_members);

  @override
  Future<HouseholdMember> invite({
    required String name,
    required String mobile,
    required String relation,
    required MemberAccess access,
  }) async {
    final member = HouseholdMember(
      id: 'm-new-${_next++}',
      name: name.trim(),
      relation: relation,
      maskedPhone: maskIndianMobile(mobile),
      status: MemberStatus.invited,
      access: access,
      addedOn: 'Today',
    );
    _members.add(member);
    _events.insert(
      0,
      AccessEvent(day: 'TODAY', time: 'Now', title: 'Invite sent to ${member.name}', detail: 'Waiting to accept (demo: no SMS sent)', kind: AccessEventKind.invite),
    );
    notifyListeners();
    return member;
  }

  @override
  Future<void> remove(String id) async {
    _members.removeWhere((m) => m.id == id && !m.isOwner);
    notifyListeners();
  }

  @override
  List<AccessEvent> get events => List.unmodifiable(_events);

  @override
  List<String> get activeLinks => List.unmodifiable(_links);

  @override
  Future<void> revokeAllLinks() async {
    if (_links.isEmpty) return;
    _links.clear();
    _events.insert(
      0,
      const AccessEvent(day: 'TODAY', time: 'Now', title: 'Delivery link revoked by you', detail: 'Access ended', kind: AccessEventKind.linkRevoked),
    );
    notifyListeners();
  }

  @override
  void logNavigationStarted({required String partner, required String time}) {
    _events.insert(
      0,
      AccessEvent(day: 'TODAY', time: time, title: 'Navigation started', detail: '$partner opened directions in their maps app', kind: AccessEventKind.navigationStarted),
    );
    notifyListeners();
  }

  @override
  Future<void> reportWrongLocation({required String reason, String note = ''}) async {
    reports.add(note.trim().isEmpty ? reason : '$reason: ${note.trim()}');
    _events.insert(
      0,
      AccessEvent(day: 'TODAY', time: 'Now', title: 'Wrong location reported', detail: 'Sent to the pilot team', kind: AccessEventKind.report),
    );
    notifyListeners();
  }
}

/// Opaque demo ids shared by routes and demo data.
abstract final class AppDemoIds {
  static const member = 'm-demo-01';
}
