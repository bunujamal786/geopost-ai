import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../delivery/matcher.dart';

enum JobStatus { next, queued, done, problem, unmatched }

/// One delivery assigned to the current partner.
@immutable
class DeliveryJob {
  const DeliveryJob({
    required this.id,
    required this.houseKey,
    required this.houseName,
    required this.houseId,
    required this.area,
    required this.kind,
    required this.status,
    required this.entrance,
    required this.reviewedByPilotTeam,
    required this.residentConsented,
    this.landmarks = const [],
    this.linkEnds = '',
    this.residentName = '',
    this.residentNameMl = '',
    this.residentAllowsCalls = false,
    this.houseNameMl = '',
    this.road = '',
    this.pin = '',
    this.phoneLast4 = '',
    this.entranceNotes = const [],
    this.gateSide = '',
  });

  /// Opaque job id used in routes.
  final String id;
  final String houseKey;
  final String houseName;
  final String houseId;
  final String area;

  /// "Parcel", "Food order", "Medicine".
  final String kind;
  final JobStatus status;

  /// Landmarks the resident added (house names and places only).
  final List<String> landmarks;

  /// Entrance (resident-confirmed). Used only for the in-app map and the
  /// maps-app hand-off; never shown as text or logged.
  final LatLng entrance;
  final bool reviewedByPilotTeam;

  /// The resident's single consent (Consent screen / Settings > Delivery
  /// partner access). Without it the partner gets "Show on map" only.
  final bool residentConsented;
  final String linkEnds;

  /// Recipient on the parcel, in English and (if known) Malayalam.
  final String residentName;
  final String residentNameMl;

  /// The resident ticked "Delivery partners may call me about a parcel"
  /// (r7). Calls are masked: no number is ever shown or dialled here.
  final bool residentAllowsCalls;
  final String houseNameMl;
  final String road;

  /// 6-digit India Post PIN code.
  final String pin;

  /// Only the LAST 4 digits of the recipient's phone are ever held.
  final String phoneLast4;

  /// The resident's entrance notes, e.g. "Blue gate, left of the mosque".
  final List<String> entranceNotes;

  /// Demo hint for the last 50 metres: "left" or "right" ('' = unknown).
  final String gateSide;

  String get landmark => landmarks.isEmpty ? '' : landmarks.first;

  /// "Kozhithai Road, Mongam 676121" (no coordinates).
  String get addressLine {
    final parts = [road, area].where((p) => p.isNotEmpty).join(', ');
    return pin.isEmpty ? parts : '$parts $pin';
  }

  bool get isOpen => status == JobStatus.next || status == JobStatus.queued;

  DeliveryJob withStatus(JobStatus s) => DeliveryJob(
    id: id,
    houseKey: houseKey,
    houseName: houseName,
    houseId: houseId,
    area: area,
    kind: kind,
    status: s,
    landmarks: landmarks,
    entrance: entrance,
    reviewedByPilotTeam: reviewedByPilotTeam,
    residentConsented: residentConsented,
    linkEnds: linkEnds,
    residentName: residentName,
    residentNameMl: residentNameMl,
    residentAllowsCalls: residentAllowsCalls,
    houseNameMl: houseNameMl,
    road: road,
    pin: pin,
    phoneLast4: phoneLast4,
    entranceNotes: entranceNotes,
    gateSide: gateSide,
  );
}

/// A label match the partner chose to save (Best match > "Save match").
/// Only WHICH parcel, WHICH house and WHEN: never the label photo or the
/// label text (owner decision 2026-11-23).
@immutable
class SavedMatch {
  const SavedMatch({required this.jobId, required this.houseKey, required this.savedAt});

  final String jobId;
  final String houseKey;
  final DateTime savedAt;
}

@immutable
class HistoryEntry {
  const HistoryEntry({required this.houseName, required this.when, required this.outcome, required this.ok});

  /// House names and times only; entrance locations are never stored here.
  final String houseName;
  final String when;
  final String outcome;
  final bool ok;
}

/// Who took the parcel (Proof, "2. Handed to"). A photo is always required.
enum HandoverMethod {
  resident('Resident', 'Handed to the resident'),
  family('Family member', 'Handed to a family member'),
  neighbour('Neighbour', 'Left with a neighbour'),
  leftAtGate('Left at gate', 'Left at the gate');

  const HandoverMethod(this.label, this.outcome);

  final String label;

  /// History line (house names and times only, never locations).
  final String outcome;
}

const deliveryProblems = [
  ('Pin was in the wrong place', 'The entrance was not where the map showed'),
  ('Nobody answered', 'I reached the entrance and waited'),
  ('Gate was locked', 'I could not reach the door'),
  ('Address did not match', 'The house name or number was different'),
  ('Other', 'Something else'),
];

/// Asks the server to connect a masked call between the delivery partner and
/// the resident (r7). Both numbers stay hidden: the app never shows the
/// resident's number and never opens the phone dialer. Demo implementation
/// in demo_data.dart; the backend round swaps in a real masked-calling
/// service (provider and cost decided by the owner then).
abstract interface class CallService {
  bool get isDemo;

  /// Requests a call for an assigned, open parcel. Writes "Call requested"
  /// to the resident's access log.
  Future<void> requestCall(DeliveryJob job);
}

/// Delivery-partner data. Demo implementation in demo_data.dart.
abstract class DeliveryRepository extends ChangeNotifier {
  bool get isDemo;

  /// Demo stand-in for network state (real detection is pending).
  bool get online;
  set online(bool value);

  /// Today's parcels assigned to this partner, nearest first.
  List<DeliveryJob> get jobs;

  /// Straight-line metres from the partner to the entrance (rounded for
  /// display with roundedDistance; never shown as coordinates).
  double metersTo(DeliveryJob job);

  DeliveryJob? job(String id) {
    for (final j in jobs) {
      if (j.id == id) return j;
    }
    return null;
  }

  /// Text read from the last label (or typed). Kept in memory only, never
  /// written to storage, files or logs, and cleared when the partner leaves
  /// the scan flow (see [clearLabel]).
  LabelFields? get lastLabel;
  set lastLabel(LabelFields? value);

  /// Forgets the read label text. Does not notify listeners, so it is safe
  /// to call while a screen is being disposed.
  void clearLabel();

  /// "Save match": marks the parcel "Label checked" and keeps only the
  /// match (parcel, house, time). Demo: in memory.
  Future<void> saveMatch(String jobId);

  /// True after "Save match" for this parcel.
  bool isLabelChecked(String jobId);

  List<SavedMatch> get savedMatches;

  /// Scores today's open, assigned parcels against the label (5 checks).
  /// Houses not assigned to this partner are never scored or named.
  MatchResult match(LabelFields label);

  /// Opens an assigned job by House ID; null for anything not assigned
  /// (does not reveal whether the ID exists).
  DeliveryJob? lookupAssigned(String houseId);

  /// Demo position of the partner, for distance/ETA on the in-app map.
  LatLng get partnerPosition;

  Future<void> complete(String jobId, HandoverMethod method);
  Future<void> reportProblem(String jobId, String reason);
  Future<void> markUnmatched();

  List<HistoryEntry> get history;
}
