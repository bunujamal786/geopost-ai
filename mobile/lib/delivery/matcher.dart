/// Label-to-house matcher (build guide, chapter 9 "How a label becomes a
/// house"). Pure Dart, text only: no coordinates are read or returned.
///
/// 1. Clean the text (lower case, no punctuation, short forms expanded,
///    "RoseCottage" == "Rose Cottage").
/// 2. Candidates: houses assigned to this partner first, then houses with the
///    same PIN code inside the pilot area. Nothing outside the pilot.
/// 3. Score out of 100: house name 40, road 20, PIN 15, area 10, recipient
///    vs household names 15 (trigram similarity, like pg_trgm).
/// 4. Band: >= 80 strong, 55-79 possible (partner must confirm), < 55 none.
/// 5. Lock the rest: houses not assigned to this partner are never opened
///    and never named; only a count is returned.
/// 6. Always confirm: the UI asks "Yes, this is the house" before any
///    entrance is shown.
library;

class LabelFields {
  const LabelFields({
    this.recipient = '',
    this.houseName = '',
    this.road = '',
    this.areaAndPin = '',
    this.maskedPhone = '',
  });

  final String recipient;
  final String houseName;
  final String road;

  /// e.g. "Mongam, Manjeri 676121"; the PIN is parsed from it.
  final String areaAndPin;

  /// Only the masked phone is kept ("+91 94•••• 0873"); it is not scored.
  final String maskedPhone;

  String get pin => RegExp(r'\b[1-9]\d{5}\b').firstMatch(areaAndPin)?.group(0) ?? '';
  String get area => areaAndPin.replaceAll(RegExp(r'\b\d{6}\b'), '').trim();

  bool get isEmpty =>
      recipient.trim().isEmpty && houseName.trim().isEmpty && road.trim().isEmpty && areaAndPin.trim().isEmpty;
}

/// A registered house as the matcher sees it (text fields only).
class MatchCandidate {
  const MatchCandidate({
    required this.houseKey,
    required this.name,
    required this.road,
    required this.area,
    required this.pin,
    required this.householdNames,
    required this.insidePilot,
    this.assignedJobId,
  });

  /// Internal key; never shown for locked houses.
  final String houseKey;
  final String name;
  final String road;
  final String area;
  final String pin;
  final List<String> householdNames;
  final bool insidePilot;

  /// Set when this house has a job assigned to the current partner.
  final String? assignedJobId;

  bool get assigned => assignedJobId != null;
}

enum MatchBand { strong, possible, none }

enum FieldMatch { matched, partial, missing }

class FieldScores {
  const FieldScores({
    required this.houseName,
    required this.road,
    required this.pin,
    required this.area,
    required this.recipient,
  });

  final double houseName;
  final double road;
  final double pin;
  final double area;
  final double recipient;

  static FieldMatch grade(double similarity) => similarity >= 0.8
      ? FieldMatch.matched
      : similarity >= 0.4
      ? FieldMatch.partial
      : FieldMatch.missing;
}

class MatchResult {
  const MatchResult({
    required this.band,
    required this.lockedSimilarCount,
    this.best,
    this.score = 0,
    this.fields,
  });

  /// Best assigned house (only ever an assigned one), or null.
  final MatchCandidate? best;
  final int score;
  final MatchBand band;
  final FieldScores? fields;

  /// Unassigned houses that also scored as possible or strong. Shown only as
  /// "A similar house, not on your list" — never named.
  final int lockedSimilarCount;
}

const strongThreshold = 80;
const possibleThreshold = 55;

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
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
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

FieldScores scoreFields(LabelFields label, MatchCandidate house) {
  double best(Iterable<String> names) {
    var top = 0.0;
    for (final n in names) {
      final s = similarity(label.recipient, n.replaceAll('(You)', ''));
      if (s > top) top = s;
    }
    return top;
  }

  return FieldScores(
    houseName: similarity(label.houseName, house.name),
    road: similarity(label.road, house.road),
    pin: label.pin.isNotEmpty && label.pin == house.pin ? 1 : 0,
    area: similarity(label.area, house.area),
    recipient: best(house.householdNames),
  );
}

int scoreOf(FieldScores f) => (40 * f.houseName +
        20 * f.road +
        15 * f.pin +
        10 * f.area +
        15 * f.recipient)
    .round()
    .clamp(0, 100);

MatchBand bandOf(int score) => score >= strongThreshold
    ? MatchBand.strong
    : score >= possibleThreshold
    ? MatchBand.possible
    : MatchBand.none;

/// Matches [label] against [houses]. Only assigned houses can be returned as
/// [MatchResult.best]; unassigned similar houses are counted, not named.
MatchResult matchLabel(LabelFields label, List<MatchCandidate> houses) {
  if (label.isEmpty) {
    return const MatchResult(band: MatchBand.none, lockedSimilarCount: 0);
  }
  final pin = label.pin;
  final candidates = [
    ...houses.where((h) => h.assigned && h.insidePilot),
    ...houses.where((h) => !h.assigned && h.insidePilot && (pin.isEmpty || h.pin == pin)),
  ];

  MatchCandidate? best;
  var bestScore = -1;
  FieldScores? bestFields;
  var locked = 0;
  for (final h in candidates) {
    final fields = scoreFields(label, h);
    final score = scoreOf(fields);
    if (!h.assigned) {
      if (score >= possibleThreshold) locked++;
      continue;
    }
    if (score > bestScore) {
      best = h;
      bestScore = score;
      bestFields = fields;
    }
  }

  if (best == null || bestScore < possibleThreshold) {
    return MatchResult(band: MatchBand.none, lockedSimilarCount: locked);
  }
  return MatchResult(
    best: best,
    score: bestScore,
    band: bandOf(bestScore),
    fields: bestFields,
    lockedSimilarCount: locked,
  );
}
