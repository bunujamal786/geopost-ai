import '../api/api_client.dart';
import 'auth_repository.dart';
import 'household_repository.dart';

/// Household members and the access activity on the real server (A2,
/// backend B3 + B4 item 9).
///
/// - Memory only; [clear] on Log out. Member mobiles go to the server as
///   `+91…` in the JSON body only; the server keeps and returns only the
///   last 4 digits, so the app never holds a full member number.
/// - `full` access is never sent (only `id_only` / `id_and_entrance`).
/// - Activity: `GET /houses/{id}/activity?days=30`, newest first (owner
///   only; a member sees none).
/// - The partner side writes navigation and call events on the server
///   (B4), so [logNavigationStarted] / [logCallRequested] do nothing here.
/// - Not on the server yet (no fake success): delivery links (none, so
///   Revoke all stays off) and wrong-location reports.
class ServerHouseholdRepository extends HouseholdRepository {
  ServerHouseholdRepository({required this.api, DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final ApiClient api;
  final DateTime Function() _clock;

  String? _houseId;
  List<HouseholdMember> _members = const [];
  List<AccessEvent> _events = const [];
  int _generation = 0;

  @override
  bool get isDemo => false;

  @override
  List<HouseholdMember> get members => List.unmodifiable(_members);

  @override
  List<AccessEvent> get events => List.unmodifiable(_events);

  @override
  List<String> get activeLinks => const [];

  String _path(String rest) => '/houses/${Uri.encodeComponent(_houseId!)}$rest';

  /// Loads members (and, for the owner, the activity) of [houseId]. Never
  /// throws: on failure the lists stay empty.
  Future<void> load(String houseId, {required bool owner}) async {
    final generation = ++_generation;
    _houseId = houseId;
    _members = const [];
    _events = const [];
    notifyListeners();
    await _loadMembers(generation);
    if (owner) await _loadActivity(generation);
  }

  /// Reads the activity again (Access activity opened, a change made).
  Future<void> refreshActivity() => _loadActivity(_generation);

  Future<void> _loadMembers(int generation) async {
    try {
      final body = await api.get(_path('/members'));
      if (generation != _generation) return;
      final raw = body['members'];
      _members = [
        if (raw is List)
          for (final m in raw)
            if (m is Map<String, dynamic>) ?memberFromJson(m),
      ];
      notifyListeners();
    } on ApiException {
      // Shown as "Only you so far"; Home's Try again reloads everything.
    }
  }

  Future<void> _loadActivity(int generation) async {
    if (_houseId == null) return;
    try {
      final body = await api.get(_path('/activity'), query: const {'days': '30'});
      if (generation != _generation) return;
      final raw = body['activity'];
      final now = _clock();
      _events = [
        if (raw is List)
          for (final item in raw)
            if (item is Map<String, dynamic>) ?eventFromJson(item, now),
      ];
      notifyListeners();
    } on ApiException {
      // Nothing old is shown.
    }
  }

  /// Log out: forget the household.
  void clear() {
    _generation++;
    _houseId = null;
    _members = const [];
    _events = const [];
    notifyListeners();
  }

  @override
  Future<HouseholdMember> invite({
    required String name,
    required String mobile,
    required String relation,
    required MemberAccess access,
  }) async {
    final digits = normaliseMobile(mobile);
    final body = await _call('POST', '/members', {
      'name': name.trim(),
      'relationship': relation.toLowerCase(),
      'access': accessCode(access),
      if (digits.isNotEmpty) 'mobile': '+91$digits',
    });
    final member = memberFromJson(body) ?? (throw const HouseholdException(AuthCopy.somethingWrong));
    _members = [..._members, member];
    notifyListeners();
    await refreshActivity();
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
    final old = member(id);
    if (old == null) throw const HouseholdException(AuthCopy.somethingWrong);
    final digits = normaliseMobile(mobile);
    var clean = name.trim();
    if (clean.endsWith('(You)')) clean = clean.substring(0, clean.length - 5).trim();
    final body = await _call('PATCH', '/members/${Uri.encodeComponent(id)}', {
      'name': clean,
      // The owner's relationship, access and number stay (server: owner_row).
      if (!old.isOwner) ...{
        'relationship': relation.toLowerCase(),
        'access': accessCode(access),
        if (digits.isNotEmpty) 'mobile': '+91$digits',
      },
    });
    final updated = memberFromJson(body) ?? (throw const HouseholdException(AuthCopy.somethingWrong));
    _members = [for (final m in _members) m.id == id ? updated : m];
    notifyListeners();
    await refreshActivity();
    return updated;
  }

  @override
  Future<void> remove(String id) async {
    await _call('DELETE', '/members/${Uri.encodeComponent(id)}', null);
    _members = [for (final m in _members) if (m.id != id) m];
    notifyListeners();
    await refreshActivity();
  }

  Future<Map<String, dynamic>> _call(String method, String rest, Map<String, Object?>? body) async {
    if (_houseId == null) throw const HouseholdException(AuthCopy.somethingWrong);
    try {
      return await api.send(method, _path(rest), body: body);
    } on ApiException catch (e) {
      throw HouseholdException.from(e);
    }
  }

  @override
  Future<void> revokeAllLinks() async {} // no links on the server yet

  @override
  void logNavigationStarted({required String partner, required String time}) {}

  @override
  void logCallRequested({required String partner, required String time}) {}

  @override
  Future<void> reportWrongLocation({required String reason, String note = ''}) async {
    throw const HouseholdException(HouseholdException.reportNotOnServer);
  }

  // --- JSON -------------------------------------------------------------------

  static String accessCode(MemberAccess access) =>
      access == MemberAccess.idOnly ? 'id_only' : 'id_and_entrance';

  static String relationLabel(Object? code) {
    final c = code is String ? code : '';
    if (c.isEmpty) return 'Other';
    return '${c[0].toUpperCase()}${c.substring(1)}';
  }

  /// One member row. Only the last 4 digits ever arrive; they are shown as
  /// "+91 •••••• 1234". An id_only reader gets names and relationships only.
  static HouseholdMember? memberFromJson(Map<String, dynamic> json) {
    final name = json['name'];
    if (name is! String) return null;
    final isOwner = json['is_owner'] == true || json['relationship'] == 'owner';
    final last4 = json['phone_last4'];
    return HouseholdMember(
      id: json['id'] is String ? json['id'] as String : 'member-${name.hashCode}',
      name: isOwner ? '$name (You)' : name,
      relation: relationLabel(json['relationship']),
      maskedPhone: last4 is String && RegExp(r'^\d{4}$').hasMatch(last4) ? '+91 •••••• $last4' : '',
      status: json['status'] == 'invited' ? MemberStatus.invited : MemberStatus.active,
      access: json['access'] == 'id_only' ? MemberAccess.idOnly : MemberAccess.idAndEntrance,
      addedOn: '', // the server does not send it
      isOwner: isOwner,
    );
  }

  static const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

  /// One activity item -> the Access activity texts. Unknown kinds are
  /// skipped. Never coordinates or numbers (the server sends none).
  static AccessEvent? eventFromJson(Map<String, dynamic> json, DateTime now) {
    final at = DateTime.tryParse(json['at'] is String ? json['at'] as String : '')?.toLocal();
    final kind = json['kind'];
    if (at == null || kind is! String) return null;
    final who = json['who'] is String && (json['who'] as String).isNotEmpty ? json['who'] as String : 'Someone';
    final details = json['details'] is Map ? json['details'] as Map : const {};
    final on = details['value'] == true;
    final photo = details['kind'] == 'house' ? 'House photo' : 'Gate photo';
    final (String title, String detail, AccessEventKind k)? mapped = switch (kind) {
      'entrance_viewed' => ('Delivery partner opened the entrance', who, AccessEventKind.entranceOpened),
      'photo_viewed' => ('Delivery partner viewed a photo', who, AccessEventKind.entranceOpened),
      'navigation_started' => ('Navigation started', '$who opened directions in their maps app', AccessEventKind.navigationStarted),
      'call_requested' => ('Call requested', '$who asked to call you about a parcel. Both numbers stay hidden.', AccessEventKind.callRequested),
      'parcel_delivered' => ('Parcel delivered', who, AccessEventKind.linkExpired),
      'parcel_problem' => ('Delivery problem reported', who, AccessEventKind.report),
      'house_registered' => ('House registered', who, AccessEventKind.invite),
      'house_details_changed' => ('House details changed', who, AccessEventKind.invite),
      'entrance_moved' => ('Entrance pin moved', who, AccessEventKind.invite),
      'landmarks_changed' => ('Landmarks changed', who, AccessEventKind.invite),
      'delivery_consent_changed' => (on ? 'Delivery partner access turned on' : 'Delivery partner access turned off', who, AccessEventKind.invite),
      'calls_allowed_changed' => (on ? 'Calls turned on' : 'Calls turned off', who, AccessEventKind.invite),
      'member_added' => ('Member added', who, AccessEventKind.invite),
      'member_changed' => ('Member details changed', who, AccessEventKind.invite),
      'member_removed' => ('Member removed', who, AccessEventKind.invite),
      'photo_added' => ('$photo added', who, AccessEventKind.invite),
      'photo_removed' => ('$photo removed', who, AccessEventKind.invite),
      'house_verification_changed' => (switch (details['status']) {
        'verified' => 'House ID verified',
        'needs_retake' => 'Pilot team asked to check the entrance pin',
        _ => 'Back to pending verification',
      }, who, AccessEventKind.invite),
      _ => null,
    };
    if (mapped == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final diff = today.difference(day).inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    return AccessEvent(
      day: diff == 0 ? 'TODAY' : diff == 1 ? 'YESTERDAY' : '${at.day} ${_months[at.month - 1]}',
      time: '${two(at.hour)}:${two(at.minute)}',
      title: mapped.$1,
      detail: mapped.$2,
      kind: mapped.$3,
    );
  }
}
