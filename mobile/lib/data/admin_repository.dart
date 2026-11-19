import 'package:flutter/foundation.dart';

enum ReviewState { pending, approved, retakeRequested }

/// A registration waiting for the pilot team. Distances are rounded metres;
/// coordinates are never shown or logged.
@immutable
class PendingRegistration {
  const PendingRegistration({
    required this.houseId,
    required this.name,
    required this.area,
    required this.entranceAccuracyMeters,
    required this.pinToGpsMeters,
    required this.submitted,
    this.state = ReviewState.pending,
  });

  final String houseId;
  final String name;
  final String area;
  final double entranceAccuracyMeters;
  final double pinToGpsMeters;
  final String submitted;
  final ReviewState state;

  PendingRegistration withState(ReviewState s) => PendingRegistration(
    houseId: houseId,
    name: name,
    area: area,
    entranceAccuracyMeters: entranceAccuracyMeters,
    pinToGpsMeters: pinToGpsMeters,
    submitted: submitted,
    state: s,
  );
}

enum AuditType { views, admin, changes }

@immutable
class AuditEntry {
  const AuditEntry({
    required this.time,
    required this.who,
    required this.action,
    required this.houseId,
    required this.role,
    required this.type,
  });

  final String time;
  final String who;
  final String action;
  final String houseId;
  final String role;
  final AuditType type;
}

/// Pilot-team admin data. Demo implementation in demo_data.dart; the web
/// admin build and API come later.
abstract class AdminRepository extends ChangeNotifier {
  bool get isDemo;
  String get reviewerName;
  List<PendingRegistration> get queue;
  int get approvedThisWeek;
  Future<void> approve(String houseId);
  Future<void> askToRetake(String houseId);
  List<AuditEntry> get audit;
}
