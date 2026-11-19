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
    required this.landmark,
    required this.entrance,
    required this.reviewedByPilotTeam,
    required this.residentConsented,
    this.linkEnds = '',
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
  final String landmark;

  /// Entrance (resident-confirmed). Used only for the in-app map and the
  /// maps-app hand-off; never shown as text or logged.
  final LatLng entrance;
  final bool reviewedByPilotTeam;

  /// The resident's single consent (Consent screen / Settings > Delivery
  /// partner access). Without it the partner gets "Show on map" only.
  final bool residentConsented;
  final String linkEnds;

  DeliveryJob withStatus(JobStatus s) => DeliveryJob(
    id: id,
    houseKey: houseKey,
    houseName: houseName,
    houseId: houseId,
    area: area,
    kind: kind,
    status: s,
    landmark: landmark,
    entrance: entrance,
    reviewedByPilotTeam: reviewedByPilotTeam,
    residentConsented: residentConsented,
    linkEnds: linkEnds,
  );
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

enum HandoverMethod { code, photo, neighbour }

const deliveryProblems = [
  ('Pin was in the wrong place', 'The entrance was not where the map showed'),
  ('Nobody answered', 'I reached the entrance and waited'),
  ('Gate was locked', 'I could not reach the door'),
  ('Address did not match', 'The house name or number was different'),
  ('Other', 'Something else'),
];

/// Delivery-partner data. Demo implementation in demo_data.dart.
abstract class DeliveryRepository extends ChangeNotifier {
  bool get isDemo;

  /// Demo stand-in for network state (real detection is pending).
  bool get online;
  set online(bool value);

  List<DeliveryJob> get jobs;

  DeliveryJob? job(String id) {
    for (final j in jobs) {
      if (j.id == id) return j;
    }
    return null;
  }

  /// Text read from the last label (or typed). Kept in memory only.
  LabelFields? get lastLabel;
  set lastLabel(LabelFields? value);

  /// Matches label text against registered houses (assigned first).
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
