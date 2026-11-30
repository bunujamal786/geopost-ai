import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// How the stored entrance was set. A hand-placed pin is never presented as
/// a GPS fix.
enum EntranceSource {
  residentConfirmed('Entrance confirmed by the resident'),
  gpsReading('Entrance from a GPS reading');

  const EntranceSource(this.label);

  final String label;
}

/// The signed-in resident's house, as the citizen app shows it.
@immutable
class HouseSummary {
  const HouseSummary({
    required this.name,
    required this.shortAddress,
    required this.fullAddress,
    required this.houseId,
    required this.qrToken,
    required this.reviewedByPilotTeam,
    required this.entranceSource,
    required this.entrance,
    required this.householdCount,
    required this.activeLinks,
    this.showsEntrance = true,
    this.road = '',
    this.area = '',
    this.pinCode = '',
  });

  final String name;
  final String shortAddress;
  final String fullAddress;

  /// Human-readable Digital House ID, e.g. GP-7K4-92M-Q31.
  final String houseId;

  /// Opaque token encoded in the QR. Contains no coordinates, address,
  /// name or House ID; only the backend can resolve it (Stage 5+).
  final String qrToken;

  /// "Verified" = the pilot team reviewed the record. Not ownership.
  final bool reviewedByPilotTeam;
  final EntranceSource entranceSource;

  /// Used only to place the pin on the Navigate map. Never shown as text,
  /// never logged, never put in a QR or a route.
  final LatLng entrance;

  /// False for a member with "ID only" access (server, A2): the server sends
  /// no entrance, so no pin, photos or Navigate are shown.
  final bool showsEntrance;
  final int householdCount;
  final int activeLinks;

  /// The parts the resident typed, so "Edit house details" can pre-fill
  /// the form. Empty when not known.
  final String road;
  final String area;
  final String pinCode;
}

@immutable
class HouseNotification {
  const HouseNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.when,
    required this.unread,
  });

  final String id;
  final String title;
  final String body;

  /// Short display time, e.g. "10:42" or "Mon".
  final String when;
  final bool unread;

  HouseNotification markRead() => HouseNotification(
    id: id,
    title: title,
    body: body,
    when: when,
    unread: false,
  );
}

enum ShareRecipient {
  deliveryPartner('Delivery partner'),
  familyOrFriend('Family or friend');

  const ShareRecipient(this.label);

  final String label;
}

enum ShareDuration {
  oneHour('1 hour'),
  oneDay('24 hours'),
  sevenDays('7 days');

  const ShareDuration(this.label);

  final String label;
}

@immutable
class ShareRequest {
  const ShareRequest({
    required this.recipient,
    required this.duration,
    required this.includeLandmarks,
    required this.includePhoto,
  });

  final ShareRecipient recipient;
  final ShareDuration duration;

  /// The entrance pin is always included.
  final bool includeLandmarks;
  final bool includePhoto;
}

class HouseUnavailableException implements Exception {
  const HouseUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Whether the house is ready to show (server mode, A2). The demo is
/// always [ready].
enum HouseLoad {
  /// Asking the server.
  loading,

  /// [HouseRepository.house] is the signed-in resident's house.
  ready,

  /// The resident has no house yet (register flow), or is signed out.
  none,

  /// The server could not be reached: [HouseRepository.loadError] + Try again.
  failed,
}

/// Citizen-side house data. The demo implementation is in demo_data.dart;
/// the server one (A2) in server_house_repository.dart.
abstract class HouseRepository extends ChangeNotifier {
  bool get isDemo;

  HouseLoad get loadState => HouseLoad.ready;

  /// The text to show when [loadState] is [HouseLoad.failed].
  String? get loadError => null;

  /// Asks the server again ("Try again"). Nothing to do in the demo.
  Future<void> reload() async {}

  HouseSummary get house;

  /// True when the signed-in person is the house owner. Only the owner can
  /// edit the house details or move the entrance pin.
  bool get viewerIsOwner;

  /// Replaces the house after registration issues a House ID.
  void registerHouse(HouseSummary house);

  bool get hasEntrancePhoto;

  List<String> get landmarks;

  /// Replaces the landmark list.
  Future<void> saveLandmarks(List<String> landmarks);

  List<HouseNotification> get notifications;

  int get unreadCount => notifications.where((n) => n.unread).length;

  Future<void> markAllNotificationsRead();

  /// Creates a time-limited share link. Throws [HouseUnavailableException]
  /// when sharing is not available (always, in the demo).
  Future<void> createShareLink(ShareRequest request);
}

/// Landmark rules shared by the UI and repositories.
abstract final class LandmarkRules {
  static const maxLength = 40;
  static const maxCount = 6;

  /// Returns an error message, or null if [input] can be added.
  static String? validate(String input, List<String> existing) {
    final value = input.trim();
    if (value.isEmpty) return 'Type a landmark first.';
    if (value.length > maxLength) {
      return 'Keep it under $maxLength characters.';
    }
    if (existing.length >= maxCount) {
      return 'You can add up to $maxCount landmarks.';
    }
    if (existing.any((e) => e.toLowerCase() == value.toLowerCase())) {
      return 'That landmark is already added.';
    }
    return null;
  }
}
