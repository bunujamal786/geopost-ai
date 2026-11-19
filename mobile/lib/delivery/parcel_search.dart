/// Search in today's assigned parcels (r5 item 2). Pure Dart, local data only:
/// nothing is sent anywhere, and only parcels assigned to this partner today
/// are searched. Phone search uses the LAST 4 DIGITS ONLY.
library;

import '../data/delivery_repository.dart';

enum SearchIn {
  all('All', 'Type a name, road, landmark, House ID or the last 4 phone digits.'),
  name('Name', 'Resident or house name, in English or Malayalam.'),
  address('Address', 'Road, area, landmark or PIN code.'),
  phone('Phone', 'Type only the last 4 digits. Full numbers are never shown.'),
  houseId('House ID', 'For example GP-7K4-92M-Q31. Spaces and dashes are ignored.');

  const SearchIn(this.label, this.hint);

  final String label;
  final String hint;
}

/// Which part of the parcel matched (shown as "Matched: …").
enum MatchedOn {
  name('Name'),
  address('Address'),
  phone('Phone'),
  houseId('ID');

  const MatchedOn(this.label);

  final String label;
}

class ParcelHit {
  const ParcelHit(this.job, this.matched);

  final DeliveryJob job;
  final Set<MatchedOn> matched;
}

class ParcelSearchResult {
  const ParcelSearchResult(this.hits, {this.message});

  static const empty = ParcelSearchResult([]);

  final List<ParcelHit> hits;

  /// Set when the query was refused (e.g. a full phone number); then no
  /// search was run and [hits] is empty.
  final String? message;
}

const phoneTooLong = 'Type only the last 4 digits. Full numbers are never searched.';
const phoneDigitsOnly = 'Type digits only (the last 4).';

/// Lower case, spaces and dashes removed.
String normalizeQuery(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s\-]+'), '');

bool _digitsOnly(String s) => RegExp(r'^\d+$').hasMatch(s);

ParcelSearchResult searchParcels(List<DeliveryJob> jobs, String query, SearchIn scope) {
  final q = normalizeQuery(query);
  if (q.isEmpty) return ParcelSearchResult.empty;
  final digits = _digitsOnly(q);

  // Phone rule: never accept more than the last 4 digits.
  if (scope == SearchIn.phone) {
    if (!digits) return const ParcelSearchResult([], message: phoneDigitsOnly);
    if (q.length > 4) return const ParcelSearchResult([], message: phoneTooLong);
  }
  // In "All", a long number looks like a phone number: refuse it too.
  // (5-6 digits are treated as a PIN code.)
  if (scope == SearchIn.all && digits && q.length > 6) {
    return const ParcelSearchResult([], message: phoneTooLong);
  }

  bool has(String field) => field.isNotEmpty && normalizeQuery(field).contains(q);
  final hits = <ParcelHit>[];
  for (final j in jobs) {
    final m = <MatchedOn>{};
    final wantName = scope == SearchIn.all || scope == SearchIn.name;
    final wantAddress = scope == SearchIn.all || scope == SearchIn.address;
    final wantPhone = scope == SearchIn.phone || (scope == SearchIn.all && digits && q.length <= 4);
    final wantId = scope == SearchIn.houseId || (scope == SearchIn.all && q.length >= 3);

    if (wantName && !(scope == SearchIn.all && digits) &&
        [j.residentName, j.residentNameMl, j.houseName, j.houseNameMl].any(has)) {
      m.add(MatchedOn.name);
    }
    if (wantAddress) {
      final pinAllowed = scope == SearchIn.address || (digits && q.length >= 5);
      final textHit = !digits && [j.road, j.area, ...j.landmarks].any(has);
      final pinHit = pinAllowed && digits && has(j.pin);
      if (textHit || pinHit) m.add(MatchedOn.address);
    }
    if (wantPhone && j.phoneLast4.isNotEmpty && j.phoneLast4.endsWith(q)) {
      m.add(MatchedOn.phone);
    }
    if (wantId && has(j.houseId)) m.add(MatchedOn.houseId);
    if (m.isNotEmpty) hits.add(ParcelHit(j, m));
  }
  return ParcelSearchResult(hits);
}
