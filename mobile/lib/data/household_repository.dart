import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import 'auth_repository.dart';
import 'registration_repository.dart';

enum MemberStatus { active, invited }

/// What a household member can see. Nobody but the owner can share the ID
/// or change the entrance.
enum MemberAccess {
  idOnly('ID only', 'They can see the House ID and address, but not the entrance pin.'),
  idAndEntrance('ID and entrance',
      'They can also see the entrance pin and landmarks. They cannot share them.');

  const MemberAccess(this.label, this.hint);

  final String label;
  final String hint;
}

const memberRelations = ['Spouse', 'Parent', 'Child', 'Tenant', 'Other'];

/// Decoration only (never part of screen-reader labels).
const _relationEmoji = {
  'Owner': '🏠',
  'Spouse': '💑',
  'Parent': '🧓',
  'Child': '🧒',
  'Tenant': '🔑',
  'Other': '👤',
};

String relationEmoji(String relation) => _relationEmoji[relation] ?? '👤';

@immutable
class HouseholdMember {
  const HouseholdMember({
    required this.id,
    required this.name,
    required this.relation,
    required this.maskedPhone,
    required this.status,
    required this.access,
    required this.addedOn,
    this.isOwner = false,
  });

  /// Opaque id used in routes; never a name or phone number.
  final String id;
  final String name;
  final String relation;

  /// Only the masked form is ever stored ("+91 94•••• 0873").
  final String maskedPhone;
  final MemberStatus status;
  final MemberAccess access;
  final String addedOn;
  final bool isOwner;

  HouseholdMember copyWith({
    String? name,
    String? relation,
    String? maskedPhone,
    MemberAccess? access,
  }) => HouseholdMember(
    id: id,
    name: name ?? this.name,
    relation: relation ?? this.relation,
    maskedPhone: maskedPhone ?? this.maskedPhone,
    status: status,
    access: access ?? this.access,
    addedOn: addedOn,
    isOwner: isOwner,
  );

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  String get firstName => name.split(' ').first;
}

enum AccessEventKind { entranceOpened, navigationStarted, callRequested, memberViewed, invite, linkExpired, linkRevoked, report }

/// One access-log entry shown in Access activity. Never contains coordinates.
@immutable
class AccessEvent {
  const AccessEvent({
    required this.day,
    required this.time,
    required this.title,
    required this.detail,
    required this.kind,
  });

  /// "TODAY", "YESTERDAY" or a date label.
  final String day;
  final String time;
  final String title;
  final String detail;
  final AccessEventKind kind;
}

const wrongLocationReasons = [
  'The entrance pin is in the wrong place',
  'A delivery partner could not find us',
  'The house name or address is wrong',
  'Something else',
];

/// Household members, the access log and wrong-location reports. The demo
/// implementation is in demo_data.dart; the API replaces it from Stage 5.
abstract class HouseholdRepository extends ChangeNotifier {
  bool get isDemo;

  List<HouseholdMember> get members;

  HouseholdMember? member(String id) {
    for (final m in members) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Adds a member. With a 10-digit [mobile] the member is invited (only the
  /// masked number is kept; access log "Invite sent"). With an empty
  /// [mobile] (children, elders without a phone) the member is added straight
  /// away as active, with no invite and `maskedPhone == ''` ("Member added").
  Future<HouseholdMember> invite({
    required String name,
    required String mobile,
    required String relation,
    required MemberAccess access,
  });

  Future<void> remove(String id);

  /// Edits a member (demo: in memory). Empty [mobile] keeps the current
  /// number (or none); a 10-digit [mobile] replaces it (stored masked only).
  /// For the owner, [relation] and [access] are ignored.
  Future<HouseholdMember> updateMember(
    String id, {
    required String name,
    required String mobile,
    required String relation,
    required MemberAccess access,
  });

  /// Newest first.
  List<AccessEvent> get events;

  /// Active delivery links (e.g. "Delivery partner, expires in 23 hours").
  List<String> get activeLinks;

  Future<void> revokeAllLinks();

  /// Called when a delivery partner hands off to the phone's maps app.
  void logNavigationStarted({required String partner, required String time});

  /// Called when a delivery partner asks for a (masked) call. No numbers.
  void logCallRequested({required String partner, required String time});

  Future<void> reportWrongLocation({required String reason, String note = ''});
}

/// A household change the server refused (A2). [message] is the app's text.
class HouseholdException implements Exception {
  const HouseholdException(this.message);

  final String message;

  static const tooManyMembers = 'A household can have up to 10 people, you included.';
  static const ownerRow = "The owner's row can't be removed or given another role.";

  /// Wrong-location reports are not on the server yet (A2 owner decision).
  static const reportNotOnServer = 'Not sent. Reports to the pilot team are not on the server yet.';

  factory HouseholdException.from(ApiException e) => HouseholdException(switch (e.code) {
    'too_many_members' => tooManyMembers,
    'owner_row' => ownerRow,
    'owner_only' => RegistrationException.ownerOnly,
    'invalid_request' => 'Please check the name and mobile number.',
    'network' => AuthCopy.network,
    'not_signed_in' => AuthCopy.signInAgain,
    _ => AuthCopy.somethingWrong,
  });

  @override
  String toString() => message;
}
