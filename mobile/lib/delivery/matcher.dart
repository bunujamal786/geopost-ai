/// Label-to-parcel matcher (r5 item 5, owner design). Pure Dart, text only:
/// no coordinates are read or returned.
///
/// Only parcels ASSIGNED to this partner today (and still open) are scored.
/// Houses that are not assigned are never scored, opened or named.
///
/// Five checks per parcel, each Match / Close / No:
///   Resident name, House name, PIN code, Phone last 4, Area or landmark.
/// Score = number of checks that Match. Strong >= 4, Maybe 2-3, else no
/// match. The partner always confirms ("Open this house") before any
/// entrance is shown.
library;

import '../data/delivery_repository.dart';

/// The five fields read from a parcel label (or typed by the partner).
enum LabelField {
  name('Name'),
  house('House'),
  area('Area or landmark'),
  pin('PIN code'),
  phone('Phone (last 4)');

  const LabelField(this.label);

  final String label;
}

class LabelFields {
  const LabelFields({
    this.name = '',
    this.house = '',
    this.area = '',
    this.pin = '',
    this.phoneLast4 = '',
    this.check = const {},
    this.original = const {},
  });

  final String name;
  final String house;
  final String area;
  final String pin;

  /// Only the LAST 4 digits of the phone are ever read or kept.
  final String phoneLast4;

  /// Fields the reader was unsure about ("Check", amber).
  final Set<LabelField> check;

  /// What the label literally says when it differs from the reading, e.g.
  /// the Malayalam original ("Label says: റോസ് കോട്ടേജ്").
  final Map<LabelField, String> original;

  String value(LabelField f) => switch (f) {
    LabelField.name => name,
    LabelField.house => house,
    LabelField.area => area,
    LabelField.pin => pin,
    LabelField.phone => phoneLast4,
  };

  bool get isEmpty => LabelField.values.every((f) => value(f).trim().isEmpty);

  /// Fields that were read and need no check.
  int get clearCount =>
      LabelField.values.where((f) => value(f).trim().isNotEmpty && !check.contains(f)).length;
}

/// Keeps only the last 4 digits of whatever was typed or read.
String lastFourDigits(String input) {
  final d = input.replaceAll(RegExp(r'\D'), '');
  return d.length <= 4 ? d : d.substring(d.length - 4);
}

enum Check {
  residentName('Resident name'),
  houseName('House name'),
  pin('PIN code'),
  phone('Phone last 4'),
  area('Area or landmark');

  const Check(this.label);

  final String label;
}

enum CheckResult {
  match('Match'),
  close('Close'),
  no('No');

  const CheckResult(this.label);

  final String label;
}

enum MatchBand { strong, maybe, none }

class ParcelScore {
  const ParcelScore(this.job, this.checks);

  final DeliveryJob job;
  final Map<Check, CheckResult> checks;

  /// Number of checks that Match (0-5).
  int get score => checks.values.where((c) => c == CheckResult.match).length;
  int get closeCount => checks.values.where((c) => c == CheckResult.close).length;
  MatchBand get band => bandOf(score);
}

class MatchResult {
  const MatchResult({required this.band, this.best, this.alsoPossible});

  static const none = MatchResult(band: MatchBand.none);

  /// Best assigned parcel, or null when nothing scores at least 2.
  final ParcelScore? best;

  /// The next candidate (shown with its score), if any check matched.
  final ParcelScore? alsoPossible;
  final MatchBand band;
}

MatchBand bandOf(int score) => score >= 4
    ? MatchBand.strong
    : score >= 2
    ? MatchBand.maybe
    : MatchBand.none;

const _shortForms = {
  'rd': 'road',
  'st': 'street',
  'ln': 'lane',
  'nr': 'near',
  'opp': 'opposite',
  'hse': 'house',
  'jn': 'junction',
  'jct': 'junction',
  'po': 'post office',
};

/// Lower case, no punctuation, short forms expanded, single spaces.
String cleanText(String input) {
  final words = input
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\p{M}\s]', unicode: true), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => _shortForms[w] ?? w);
  return words.join(' ');
}

Set<String> _trigrams(String text) {
  // Spaces removed so "RoseCottage" and "Rose Cottage" compare equal.
  final s = '  ${cleanText(text).replaceAll(' ', '')} ';
  if (s.trim().isEmpty) return {};
  return {for (var i = 0; i + 3 <= s.length; i++) s.substring(i, i + 3)};
}

/// Trigram similarity in [0, 1] (Jaccard, like pg_trgm's similarity()).
double similarity(String a, String b) {
  final ta = _trigrams(a);
  final tb = _trigrams(b);
  if (ta.isEmpty || tb.isEmpty) return 0;
  final common = ta.intersection(tb).length;
  return common / (ta.length + tb.length - common);
}

CheckResult _grade(double s) => s >= 0.8
    ? CheckResult.match
    : s >= 0.4
    ? CheckResult.close
    : CheckResult.no;

CheckResult _textCheck(String label, Iterable<String> candidates) {
  final l = cleanText(label);
  if (l.isEmpty) return CheckResult.no;
  var best = 0.0;
  for (final c in candidates) {
    final cc = cleanText(c);
    if (cc.isEmpty) continue;
    // "Mongam" inside "Kozhithai Road, Mongam" is a match.
    if (cc == l || ' $cc '.contains(' $l ')) return CheckResult.match;
    final s = similarity(l, cc);
    if (s > best) best = s;
  }
  return _grade(best);
}

Map<Check, CheckResult> scoreChecks(LabelFields label, DeliveryJob job) {
  final pin = label.pin.replaceAll(RegExp(r'\D'), '');
  final phone = lastFourDigits(label.phoneLast4);
  return {
    Check.residentName: _textCheck(label.name, [job.residentName, job.residentNameMl]),
    Check.houseName: _textCheck(label.house, [job.houseName, job.houseNameMl]),
    Check.pin: pin.length == 6 && pin == job.pin ? CheckResult.match : CheckResult.no,
    Check.phone: phone.length == 4 && phone == job.phoneLast4 ? CheckResult.match : CheckResult.no,
    Check.area: _textCheck(label.area, [job.area, job.road, ...job.landmarks, '${job.road} ${job.area}']),
  };
}

/// Scores every open parcel in [assigned] and returns the best one.
MatchResult matchLabel(LabelFields label, List<DeliveryJob> assigned) {
  if (label.isEmpty) return MatchResult.none;
  final scored = [
    for (final j in assigned)
      if (j.isOpen) ParcelScore(j, scoreChecks(label, j)),
  ]..sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : b.closeCount.compareTo(a.closeCount);
    });
  if (scored.isEmpty || scored.first.band == MatchBand.none) return MatchResult.none;
  final second = scored.length > 1 && scored[1].score > 0 ? scored[1] : null;
  return MatchResult(band: scored.first.band, best: scored.first, alsoPossible: second);
}
