import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/data/delivery_repository.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/delivery/matcher.dart';
import 'package:latlong2/latlong.dart';

/// r5 item 5: 5-check matcher over ASSIGNED, open parcels only.

const _rose = DeliveryJob(
  id: 'j-1', houseKey: 'h-rose', houseName: 'Rose Cottage', houseNameMl: 'റോസ് കോട്ടേജ്', houseId: 'GP-7K4-92M-Q31',
  road: 'Kozhithai Road', area: 'Mongam', pin: '676121', kind: 'Parcel', status: JobStatus.next,
  landmarks: ['India Post, Olamathil'], entrance: LatLng(11.1, 76.1), reviewedByPilotTeam: true,
  residentConsented: true, residentName: 'Sameera Rashid', residentNameMl: 'സമീറ റഷീദ്', phoneLast4: '4821',
);
const _kunnath = DeliveryJob(
  id: 'j-2', houseKey: 'h-k', houseName: 'Kunnath Villa', houseId: 'GP-8MR-24T-W53', road: 'Kozhithai Road',
  area: 'Kozhithai Road', pin: '676121', kind: 'Parcel', status: JobStatus.queued, entrance: LatLng(11.1, 76.1),
  reviewedByPilotTeam: false, residentConsented: false, residentName: 'Suresh Kunnath', phoneLast4: '9140',
);

const _full = LabelFields(name: 'Sameera Rashid', house: 'Rose Cottage', area: 'Mongam', pin: '676121', phoneLast4: '4821');

void main() {
  group('helpers', () {
    test('cleanText: lower case, punctuation removed, short forms expanded', () {
      expect(cleanText('Kozhithai Rd., Opp. Mosque'), 'kozhithai road opposite mosque');
    });
    test('similarity: RoseCottage == Rose Cottage; empty is 0', () {
      expect(similarity('RoseCottage', 'Rose Cottage'), 1);
      expect(similarity('', 'Rose'), 0);
    });
    test('lastFourDigits keeps only the last 4', () {
      expect(lastFourDigits('+91 98470 14821'), '4821');
      expect(lastFourDigits('21'), '21');
    });
  });

  group('checks and score', () {
    test('a perfect label: 5 of 5, strong', () {
      final c = scoreChecks(_full, _rose);
      expect(c.values, everyElement(CheckResult.match));
      expect(ParcelScore(_rose, c).score, 5);
      expect(ParcelScore(_rose, c).band, MatchBand.strong);
    });

    test('bands: >=4 strong, 2-3 maybe, <2 none', () {
      expect(bandOf(5), MatchBand.strong);
      expect(bandOf(4), MatchBand.strong);
      expect(bandOf(3), MatchBand.maybe);
      expect(bandOf(2), MatchBand.maybe);
      expect(bandOf(1), MatchBand.none);
      expect(bandOf(0), MatchBand.none);
    });

    test('a misread area is Close and does not count: 4 of 5', () {
      const label = LabelFields(name: 'Sameera Rashid', house: 'Rose Cottage', area: 'Mongm', pin: '676121', phoneLast4: '4821');
      final c = scoreChecks(label, _rose);
      expect(c[Check.area], CheckResult.close);
      expect(ParcelScore(_rose, c).score, 4);
    });

    test('Malayalam names match', () {
      const label = LabelFields(name: 'സമീറ റഷീദ്', house: 'റോസ് കോട്ടേജ്');
      final c = scoreChecks(label, _rose);
      expect(c[Check.residentName], CheckResult.match);
      expect(c[Check.houseName], CheckResult.match);
    });

    test('area matches a landmark or a word in the address', () {
      expect(scoreChecks(const LabelFields(area: 'India Post, Olamathil'), _rose)[Check.area], CheckResult.match);
      expect(scoreChecks(const LabelFields(area: 'kozhithai rd'), _rose)[Check.area], CheckResult.match);
    });

    test('PIN and phone are exact; phone uses the last 4 digits only', () {
      expect(scoreChecks(const LabelFields(pin: '676122'), _rose)[Check.pin], CheckResult.no);
      expect(scoreChecks(const LabelFields(phoneLast4: '98470 14821'), _rose)[Check.phone], CheckResult.match);
      expect(scoreChecks(const LabelFields(phoneLast4: '4822'), _rose)[Check.phone], CheckResult.no);
    });
  });

  group('matchLabel', () {
    test('best assigned parcel and the next candidate with its score', () {
      final r = matchLabel(DemoDeliveryRepository.demoLabel, const [_kunnath, _rose]);
      expect(r.band, MatchBand.strong);
      expect(r.best!.job.id, 'j-1');
      expect(r.best!.score, 4);
      expect(r.alsoPossible!.job.id, 'j-2');
      expect(r.alsoPossible!.score, lessThan(r.best!.score));
    });

    test('maybe band with 2-3 matches', () {
      const label = LabelFields(house: 'Rose Cottage', pin: '676121', name: 'Someone Else');
      final r = matchLabel(label, const [_rose]);
      expect(r.band, MatchBand.maybe);
      expect(r.best!.score, 2);
    });

    test('weak or empty label: no match', () {
      expect(matchLabel(const LabelFields(house: 'Green House', pin: '673001'), const [_rose]).band, MatchBand.none);
      expect(matchLabel(const LabelFields(), const [_rose]).best, isNull);
    });

    test('done parcels are never scored (access has ended)', () {
      final r = matchLabel(_full, [_rose.withStatus(JobStatus.done)]);
      expect(r.best, isNull);
    });

    test('demo repository: unassigned houses never appear', () {
      final repo = DemoDeliveryRepository();
      const villa = LabelFields(name: 'Abdul Kareem', house: 'Rose Villa', area: 'Kalikavu', pin: '679329');
      expect(repo.match(villa).band, MatchBand.none);
      expect(repo.match(DemoDeliveryRepository.demoLabel).best!.job.houseName, 'Rose Cottage');
    });
  });
}
