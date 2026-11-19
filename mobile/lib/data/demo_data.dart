// =====================================================================
// DEMO DATA — NOT REAL.
//
// Every piece of placeholder data the UI shows before the backend exists
// (Stage 5+) belongs in this file, so it is easy to find and remove.
// Nothing here is sent anywhere, stored on disk or logged.
// =====================================================================

import 'dart:math';

import 'package:latlong2/latlong.dart';

import '../delivery/matcher.dart';
import 'admin_repository.dart';
import 'auth_repository.dart';
import 'delivery_repository.dart';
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
}

/// Fictional resident shown on Home ("Good morning, Rashid").
abstract final class DemoResident {
  static const firstName = 'Rashid';
  static const initials = 'RA';
  static const fullName = 'Rashid Ali';

  /// Masked only; the full number is never in code.
  static const maskedMobile = '+91 98•••• 4521';
}

/// Fictional house from the approved design.
///
/// The QR token is random characters with no meaning (generated once with a
/// cryptographic random source). It holds no coordinates, address, name or
/// House ID.
///
/// The entrance point is a fictional demo point near (but deliberately NOT
/// at) the pilot-area centre, so the session map-key check, which uses the
/// centre, never sends a house location. Not a real house or KML point; it
/// only places the demo pin on maps and is never shown as text.
const demoHouse = HouseSummary(
  name: 'Rose Cottage',
  shortAddress: 'Kozhithai Road, Mongam, Manjeri',
  fullAddress: 'Kozhithai Road, Mongam, Manjeri, Malappuram, Kerala 676121',
  houseId: 'GP-7K4-92M-Q31',
  qrToken: 'gpt1_demo_dg6BPpp1RMPJVnfuqm8gvUcE',
  reviewedByPilotTeam: true,
  entranceSource: EntranceSource.residentConfirmed,
  entrance: LatLng(11.1474, 76.0450),
  householdCount: 4,
  activeLinks: 1,
  road: 'Kozhithai Road',
  area: 'Mongam, Manjeri',
  pinCode: '676121',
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
  DemoHouseRepository({this._house = demoHouse, this.viewerIsOwner = true});

  HouseSummary _house;

  @override
  final bool viewerIsOwner;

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

  @override
  void startHouseEdit(HouseSummary house) {
    _draft = RegistrationDraft()
      ..confirmedEntrance = house.entrance
      ..houseName = house.name
      ..road = house.road
      ..area = house.area
      ..pinCode = house.pinCode;
    notifyListeners();
  }

  @override
  Future<HouseSummary> saveHouseEdit() async {
    final d = _draft;
    final old = houses.house;
    if (!d.hasEntrance || !d.hasDetails) {
      throw StateError('Entrance pin and house name are required.');
    }
    final sameAddress = d.road.trim() == old.road &&
        d.area.trim() == old.area &&
        d.pinCode.trim() == old.pinCode;
    final line = d.addressLine.isEmpty ? 'Address not added' : d.addressLine;
    final moved = d.confirmedEntrance != old.entrance;
    final house = HouseSummary(
      name: d.houseName.trim(),
      shortAddress: sameAddress ? old.shortAddress : line,
      fullAddress: sameAddress ? old.fullAddress : line,
      houseId: old.houseId,
      qrToken: old.qrToken,
      reviewedByPilotTeam: false, // pending verification again
      entranceSource: moved ? EntranceSource.residentConfirmed : old.entranceSource,
      entrance: d.confirmedEntrance!,
      householdCount: old.householdCount,
      activeLinks: old.activeLinks,
      road: d.road.trim(),
      area: d.area.trim(),
      pinCode: d.pinCode.trim(),
    );
    houses.registerHouse(house);
    _draft = RegistrationDraft();
    notifyListeners();
    return house;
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
      road: d.road.trim(),
      area: d.area.trim(),
      pinCode: d.pinCode.trim(),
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
    final hasPhone = normaliseMobile(mobile).isNotEmpty;
    final member = HouseholdMember(
      id: 'm-new-${_next++}',
      name: name.trim(),
      relation: relation,
      maskedPhone: hasPhone ? maskIndianMobile(mobile) : '',
      status: hasPhone ? MemberStatus.invited : MemberStatus.active,
      access: access,
      addedOn: 'Today',
    );
    _members.add(member);
    _events.insert(
      0,
      hasPhone
          ? AccessEvent(day: 'TODAY', time: 'Now', title: 'Invite sent to ${member.name}', detail: 'Waiting to accept (demo: no SMS sent)', kind: AccessEventKind.invite)
          : AccessEvent(day: 'TODAY', time: 'Now', title: 'Member added', detail: '${member.name}, no invite (no mobile number)', kind: AccessEventKind.invite),
    );
    notifyListeners();
    return member;
  }

  @override
  Future<HouseholdMember> updateMember(
    String id, {
    required String name,
    required String mobile,
    required String relation,
    required MemberAccess access,
  }) async {
    final i = _members.indexWhere((m) => m.id == id);
    if (i < 0) throw StateError('No such member');
    final old = _members[i];
    final cleanName = name.trim();
    final updated = old.copyWith(
      // The owner's row keeps its "(You)" marker.
      name: old.isOwner && !cleanName.endsWith('(You)') ? '$cleanName (You)' : cleanName,
      maskedPhone: normaliseMobile(mobile).isEmpty ? null : maskIndianMobile(mobile),
      relation: old.isOwner ? null : relation,
      access: old.isOwner ? null : access,
    );
    _members[i] = updated;
    _events.insert(
      0,
      AccessEvent(day: 'TODAY', time: 'Now', title: 'Member details changed', detail: updated.name, kind: AccessEventKind.invite),
    );
    notifyListeners();
    return updated;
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

/// Demo delivery partner data: four jobs assigned to this partner and two
/// unassigned look-alike houses that the matcher must keep locked. Entrance
/// points are demo offsets around the pilot centre (not real houses) and are
/// never shown as text.
class DemoDeliveryRepository extends DeliveryRepository {
  DemoDeliveryRepository({this._online = true});

  bool _online;
  LabelFields? _lastLabel;
  final List<HistoryEntry> _history = [
    const HistoryEntry(houseName: 'Thekkan Home', when: 'Today 09:20', outcome: 'Code confirmed', ok: true),
    const HistoryEntry(houseName: 'Palliyal House', when: 'Yesterday 18:05', outcome: 'Left with a neighbour', ok: true),
    const HistoryEntry(houseName: 'Kunnath Villa', when: 'Yesterday 15:40', outcome: 'Gate was locked', ok: false),
  ];

  late final List<DeliveryJob> _jobs = [
    DeliveryJob(id: 'j-demo-01', houseKey: 'h-rose', houseName: 'Rose Cottage', houseId: 'GP-7K4-92M-Q31', area: 'Mongam', kind: 'Parcel', status: JobStatus.next, landmark: 'India Post, Olamathil', entrance: demoHouse.entrance, reviewedByPilotTeam: true, residentConsented: true, linkEnds: 'Link ends 10:42 tomorrow'),
    const DeliveryJob(id: 'j-demo-02', houseKey: 'h-palliyal', houseName: 'Palliyal House', houseId: 'GP-3QD-71N-K28', area: 'Olamathil', kind: 'Food order', status: JobStatus.queued, landmark: 'Opposite the mosque', entrance: LatLng(11.1489, 76.0431), reviewedByPilotTeam: true, residentConsented: true),
    const DeliveryJob(id: 'j-demo-03', houseKey: 'h-kunnath', houseName: 'Kunnath Villa', houseId: 'GP-8MR-24T-W53', area: 'Kozhithai Road', kind: 'Parcel', status: JobStatus.queued, landmark: 'Second lane after the school', entrance: LatLng(11.1462, 76.0459), reviewedByPilotTeam: false, residentConsented: false),
    const DeliveryJob(id: 'j-demo-04', houseKey: 'h-thekkan', houseName: 'Thekkan Home', houseId: 'GP-5HX-62C-P17', area: 'Mongam', kind: 'Medicine', status: JobStatus.done, landmark: 'Blue gate, Mongam', entrance: LatLng(11.1471, 76.0412), reviewedByPilotTeam: true, residentConsented: true),
  ];

  static const _candidates = [
    MatchCandidate(houseKey: 'h-rose', name: 'Rose Cottage', road: 'Kozhithai Road', area: 'Mongam, Manjeri', pin: '676121', householdNames: ['Rashid Ali', 'Sameera Rashid', 'Ayisha Rashid', 'Moideen Haji'], insidePilot: true, assignedJobId: 'j-demo-01'),
    MatchCandidate(houseKey: 'h-palliyal', name: 'Palliyal House', road: 'Olamathil Road', area: 'Olamathil, Mongam', pin: '676121', householdNames: ['Fathima Palliyal'], insidePilot: true, assignedJobId: 'j-demo-02'),
    MatchCandidate(houseKey: 'h-kunnath', name: 'Kunnath Villa', road: 'Kozhithai Road', area: 'Mongam', pin: '676121', householdNames: ['Suresh Kunnath'], insidePilot: true, assignedJobId: 'j-demo-03'),
    MatchCandidate(houseKey: 'h-thekkan', name: 'Thekkan Home', road: 'School Road', area: 'Mongam', pin: '676121', householdNames: ['Mary Thekkan'], insidePilot: true, assignedJobId: 'j-demo-04'),
    // Not assigned to this partner: never opened, never named.
    MatchCandidate(houseKey: 'h-rose-villa', name: 'Rose Villa', road: 'Kozhithai Road', area: 'Mongam', pin: '676121', householdNames: ['Abdul Kareem'], insidePilot: true),
    MatchCandidate(houseKey: 'h-rosemount', name: 'Rosemount', road: 'Olamathil Road', area: 'Olamathil', pin: '676121', householdNames: ['Sameera K'], insidePilot: true),
  ];

  /// What the demo "camera" reads (no camera or OCR yet).
  static const demoLabel = LabelFields(
    recipient: 'Sameera Rashid',
    houseName: 'Rose Cottage',
    road: 'Kozhithai Rd',
    areaAndPin: 'Mongam, Manjeri 676121',
    maskedPhone: '+91 94•••• 0873',
  );

  @override
  bool get isDemo => true;

  @override
  bool get online => _online;

  @override
  set online(bool value) {
    _online = value;
    notifyListeners();
  }

  @override
  List<DeliveryJob> get jobs => List.unmodifiable(_jobs);

  @override
  LabelFields? get lastLabel => _lastLabel;

  @override
  set lastLabel(LabelFields? value) {
    _lastLabel = value;
    notifyListeners();
  }

  @override
  MatchResult match(LabelFields label) => matchLabel(label, _candidates);

  @override
  DeliveryJob? lookupAssigned(String houseId) {
    final id = houseId.trim().toUpperCase();
    for (final j in _jobs) {
      if (j.houseId == id && j.status != JobStatus.done) return j;
    }
    return null;
  }

  @override
  LatLng get partnerPosition => const LatLng(11.1542, 76.0487); // demo, ~850 m

  void _setStatus(String jobId, JobStatus status) {
    final i = _jobs.indexWhere((j) => j.id == jobId);
    if (i >= 0) _jobs[i] = _jobs[i].withStatus(status);
    // The next queued job becomes "next".
    if (!_jobs.any((j) => j.status == JobStatus.next)) {
      final q = _jobs.indexWhere((j) => j.status == JobStatus.queued);
      if (q >= 0) _jobs[q] = _jobs[q].withStatus(JobStatus.next);
    }
  }

  @override
  Future<void> complete(String jobId, HandoverMethod method) async {
    final j = job(jobId);
    if (j == null) return;
    _setStatus(jobId, JobStatus.done);
    _history.insert(0, HistoryEntry(
      houseName: j.houseName,
      when: 'Today, just now',
      outcome: switch (method) {
        HandoverMethod.code => 'Code confirmed',
        HandoverMethod.photo => 'Photo at the door',
        HandoverMethod.neighbour => 'Left with a neighbour',
      },
      ok: true,
    ));
    notifyListeners();
  }

  @override
  Future<void> reportProblem(String jobId, String reason) async {
    final j = job(jobId);
    if (j == null) return;
    _setStatus(jobId, JobStatus.problem);
    _history.insert(0, HistoryEntry(houseName: j.houseName, when: 'Today, just now', outcome: reason, ok: false));
    notifyListeners();
  }

  @override
  Future<void> markUnmatched() async {
    _history.insert(0, const HistoryEntry(houseName: 'Unmatched parcel', when: 'Today, just now', outcome: 'Delivered the usual way', ok: true));
    _lastLabel = null;
    notifyListeners();
  }

  @override
  List<HistoryEntry> get history => List.unmodifiable(_history);
}

/// Demo pilot-team admin data (design copy). Approvals stay in memory.
class DemoAdminRepository extends AdminRepository {
  final List<PendingRegistration> _queue = [
    const PendingRegistration(houseId: 'GP-7K4-92M-Q31', name: 'Rose Cottage', area: 'Mongam', entranceAccuracyMeters: 4, pinToGpsMeters: 9, submitted: '10:58 today'),
    const PendingRegistration(houseId: 'GP-3H8-61T-K47', name: 'Palliyal House', area: 'Olamathil', entranceAccuracyMeters: 12, pinToGpsMeters: 31, submitted: '09:20 today'),
    const PendingRegistration(houseId: 'GP-9D2-44W-P18', name: 'Kunnath Villa', area: 'Kozhithai Rd', entranceAccuracyMeters: 3, pinToGpsMeters: 5, submitted: 'Yesterday'),
    const PendingRegistration(houseId: 'GP-5M7-08B-R92', name: 'Thekkan Home', area: 'Mongam', entranceAccuracyMeters: 26, pinToGpsMeters: 74, submitted: 'Yesterday'),
  ];
  final List<AuditEntry> _audit = [
    const AuditEntry(time: '10:42', who: 'Delivery partner D-014', action: 'Opened entrance', houseId: 'GP-7K4-92M-Q31', role: 'Delivery', type: AuditType.views),
    const AuditEntry(time: '10:20', who: 'Anita Menon', action: 'Approved registration', houseId: 'GP-9D2-44W-P18', role: 'Reviewer', type: AuditType.admin),
    const AuditEntry(time: '09:15', who: 'Sameera Rashid', action: 'Viewed House ID', houseId: 'GP-7K4-92M-Q31', role: 'Household', type: AuditType.views),
    const AuditEntry(time: '09:02', who: 'Rashid Ali', action: 'Created 24 hour delivery link', houseId: 'GP-7K4-92M-Q31', role: 'Owner', type: AuditType.changes),
    const AuditEntry(time: 'Yesterday', who: 'Rashid Ali', action: 'Invited Moideen Haji', houseId: 'GP-7K4-92M-Q31', role: 'Owner', type: AuditType.changes),
    const AuditEntry(time: 'Yesterday', who: 'Anita Menon', action: 'Asked to retake GPS', houseId: 'GP-5M7-08B-R92', role: 'Reviewer', type: AuditType.admin),
  ];
  int _approved = 18;

  @override
  bool get isDemo => true;

  @override
  String get reviewerName => 'Anita Menon';

  @override
  List<PendingRegistration> get queue => List.unmodifiable(_queue);

  @override
  int get approvedThisWeek => _approved;

  void _set(String houseId, ReviewState state, String action) {
    final i = _queue.indexWhere((r) => r.houseId == houseId);
    if (i < 0) return;
    _queue[i] = _queue[i].withState(state);
    if (state == ReviewState.approved) _approved++;
    _audit.insert(0, AuditEntry(time: 'Now', who: reviewerName, action: action, houseId: houseId, role: 'Reviewer', type: AuditType.admin));
    notifyListeners();
  }

  @override
  Future<void> approve(String houseId) async => _set(houseId, ReviewState.approved, 'Approved registration');

  @override
  Future<void> askToRetake(String houseId) async => _set(houseId, ReviewState.retakeRequested, 'Asked to retake GPS');

  @override
  List<AuditEntry> get audit => List.unmodifiable(_audit);
}
