import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/delivery/matcher.dart';

const _rose = MatchCandidate(
  houseKey: 'h-rose',
  name: 'Rose Cottage',
  road: 'Kozhithai Road',
  area: 'Mongam, Manjeri',
  pin: '676121',
  householdNames: ['Rashid Ali (You)', 'Sameera Rashid', 'Ayisha Rashid'],
  insidePilot: true,
  assignedJobId: 'j-1',
);
const _roseVilla = MatchCandidate(
  houseKey: 'h-villa',
  name: 'Rose Villa',
  road: 'Kozhithai Road',
  area: 'Mongam',
  pin: '676121',
  householdNames: ['Abdul Kareem'],
  insidePilot: true,
);
const _outside = MatchCandidate(
  houseKey: 'h-out',
  name: 'Rose Cottage',
  road: 'Kozhithai Road',
  area: 'Manjeri',
  pin: '676121',
  householdNames: ['Sameera Rashid'],
  insidePilot: false,
  assignedJobId: 'j-9',
);

const _label = LabelFields(
  recipient: 'Sameera Rashid',
  houseName: 'Rose Cottage',
  road: 'Kozhithai Rd.',
  areaAndPin: 'Mongam, Manjeri 676121',
  maskedPhone: '+91 94•••• 0873',
);

void main() {
  group('cleanText and similarity', () {
    test('lower case, punctuation removed, short forms expanded', () {
      expect(cleanText('Kozhithai Rd., Opp. Mosque'), 'kozhithai road opposite mosque');
    });

    test('"RoseCottage" and "Rose Cottage" are treated alike', () {
      expect(similarity('RoseCottage', 'Rose Cottage'), 1.0);
    });

    test('similar names score between 0 and 1; empty scores 0', () {
      final s = similarity('Rose Villa', 'Rose Cottage');
      expect(s, greaterThan(0));
      expect(s, lessThan(0.6));
      expect(similarity('', 'Rose Cottage'), 0);
    });

    test('PIN is parsed from the area field', () {
      expect(_label.pin, '676121');
      expect(_label.area, 'Mongam, Manjeri');
    });
  });

  group('scoring weights and bands', () {
    test('perfect label scores 100: name 40 + road 20 + PIN 15 + area 10 + recipient 15', () {
      final f = scoreFields(_label, _rose);
      expect(scoreOf(f), 100);
    });

    test('bands: >=80 strong, 55-79 possible, <55 none', () {
      expect(bandOf(80), MatchBand.strong);
      expect(bandOf(79), MatchBand.possible);
      expect(bandOf(55), MatchBand.possible);
      expect(bandOf(54), MatchBand.none);
    });
  });

  group('matchLabel', () {
    test('strong match on the assigned house', () {
      final r = matchLabel(_label, const [_rose, _roseVilla]);
      expect(r.score, 100);
      expect(r.best, _rose);
      expect(r.band, MatchBand.strong);
      expect(FieldScores.grade(r.fields!.houseName), FieldMatch.matched);
    });

    test('never opens an unassigned house, even if it matches perfectly', () {
      const label = LabelFields(
        recipient: 'Abdul Kareem',
        houseName: 'Rose Villa',
        road: 'Kozhithai Road',
        areaAndPin: 'Mongam 676121',
      );
      final r = matchLabel(label, const [_rose, _roseVilla]);
      expect(r.best == _roseVilla, isFalse);
      expect(r.lockedSimilarCount, 1, reason: 'counted, not named');
    });

    test('an unassigned house below 55 is not counted as similar', () {
      // Rose Villa shares road, PIN and part of the name (~50 points) but
      // stays under the "possible" threshold for this label.
      final villa = scoreOf(scoreFields(_label, _roseVilla));
      expect(villa, lessThan(possibleThreshold));
      expect(matchLabel(_label, const [_rose, _roseVilla]).lockedSimilarCount, 0);
    });

    test('nothing outside the pilot area', () {
      final r = matchLabel(_label, const [_outside]);
      expect(r.best, isNull);
      expect(r.band, MatchBand.none);
    });

    test('weak label is no match; empty label is no match', () {
      const weak = LabelFields(houseName: 'Green House', road: 'Station Road', areaAndPin: 'Calicut 673001');
      expect(matchLabel(weak, const [_rose]).band, MatchBand.none);
      expect(matchLabel(const LabelFields(), const [_rose]).band, MatchBand.none);
    });

    test('a misspelt road still gives a possible or strong match', () {
      const typo = LabelFields(
        recipient: 'Sameera',
        houseName: 'Rose Cotage',
        road: 'Kozhitai Road',
        areaAndPin: 'Mongam 676121',
      );
      final r = matchLabel(typo, const [_rose]);
      expect(r.best, _rose);
      expect(r.band, isNot(MatchBand.none));
    });
  });
}
