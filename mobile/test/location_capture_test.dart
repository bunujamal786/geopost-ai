import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:latlong2/latlong.dart';

void main() {
  group('GPS accuracy status', () {
    test('classifies the configured inclusive boundaries', () {
      expect(gpsAccuracyStatus(0), GpsAccuracyStatus.excellent);
      expect(gpsAccuracyStatus(5), GpsAccuracyStatus.excellent);
      expect(gpsAccuracyStatus(5.01), GpsAccuracyStatus.good);
      expect(gpsAccuracyStatus(10), GpsAccuracyStatus.good);
      expect(gpsAccuracyStatus(10.01), GpsAccuracyStatus.moderate);
      expect(gpsAccuracyStatus(20), GpsAccuracyStatus.moderate);
      expect(gpsAccuracyStatus(20.01), GpsAccuracyStatus.poor);
    });

    test('rejects non-finite or negative accuracy values', () {
      expect(() => gpsAccuracyStatus(-1), throwsArgumentError);
      expect(() => gpsAccuracyStatus(double.nan), throwsArgumentError);
    });
  });

  group('LocationCaptureService', () {
    test('requests missing permission and reports a denial', () async {
      final platform = _FakeLocationPlatform(
        permission: LocationPermissionState.denied,
        requestedPermission: LocationPermissionState.denied,
      );
      final service = LocationCaptureService(platform: platform);

      await expectLater(
        service.capture(),
        throwsA(
          isA<LocationCaptureException>().having(
            (error) => error.failure,
            'failure',
            LocationCaptureFailure.permissionDenied,
          ),
        ),
      );
      expect(platform.permissionRequestCount, 1);
      expect(platform.locationReadCount, 0);
    });

    test('does not request permission again after permanent denial', () async {
      final platform = _FakeLocationPlatform(
        permission: LocationPermissionState.deniedForever,
      );
      final service = LocationCaptureService(platform: platform);

      await expectLater(
        service.capture(),
        throwsA(
          isA<LocationCaptureException>().having(
            (error) => error.failure,
            'failure',
            LocationCaptureFailure.permissionDeniedForever,
          ),
        ),
      );
      expect(platform.permissionRequestCount, 0);
    });

    test(
      'reports disabled location services before permission or GPS calls',
      () async {
        final platform = _FakeLocationPlatform(serviceEnabled: false);
        final service = LocationCaptureService(platform: platform);

        await expectLater(
          service.capture(),
          throwsA(
            isA<LocationCaptureException>().having(
              (error) => error.failure,
              'failure',
              LocationCaptureFailure.serviceDisabled,
            ),
          ),
        );
        expect(platform.permissionCheckCount, 0);
        expect(platform.locationReadCount, 0);
      },
    );

    test('maps device capture failure to a retryable error', () async {
      final platform = _FakeLocationPlatform(failLocationRead: true);
      final service = LocationCaptureService(platform: platform);

      await expectLater(
        service.capture(),
        throwsA(
          isA<LocationCaptureException>().having(
            (error) => error.failure,
            'failure',
            LocationCaptureFailure.captureFailed,
          ),
        ),
      );
    });

    test(
      'preserves coordinates, actual accuracy and capture timestamp',
      () async {
        final capturedAt = DateTime.utc(2025, 3, 4, 5, 6, 7);
        final sourceReading = LocationReading(
          latitude: 11.2345678,
          longitude: 76.1234567,
          accuracyMeters: 18.375,
          capturedAt: capturedAt,
        );
        final service = LocationCaptureService(
          platform: _FakeLocationPlatform(reading: sourceReading),
        );

        final result = await service.capture();

        expect(result.latitude, sourceReading.latitude);
        expect(result.longitude, sourceReading.longitude);
        expect(result.accuracyMeters, sourceReading.accuracyMeters);
        expect(result.capturedAt, capturedAt);
      },
    );

    test(
      'rejects invalid coordinates or accuracy instead of storing them',
      () async {
        final service = LocationCaptureService(
          platform: _FakeLocationPlatform(
            reading: LocationReading(
              latitude: 95,
              longitude: 76,
              accuracyMeters: 4,
              capturedAt: DateTime.utc(2025),
            ),
          ),
        );

        await expectLater(
          service.capture(),
          throwsA(
            isA<LocationCaptureException>().having(
              (error) => error.failure,
              'failure',
              LocationCaptureFailure.invalidReading,
            ),
          ),
        );
      },
    );
  });

  test(
    'keeps initial, entrance GPS and citizen-confirmed coordinates separate',
    () {
      final initial = LocationReading(
        latitude: 11.1,
        longitude: 76.1,
        accuracyMeters: 32,
        capturedAt: DateTime.utc(2025, 1, 1),
      );
      final entranceGps = LocationReading(
        latitude: 11.1001,
        longitude: 76.1001,
        accuracyMeters: 8,
        capturedAt: DateTime.utc(2025, 1, 1, 0, 5),
      );
      final confirmationTime = DateTime.utc(2025, 1, 1, 0, 7);
      final capture = HouseLocationCapture(
        initialLocation: initial,
        entranceGpsLocation: entranceGps,
        confirmedEntrance: const LatLng(11.1002, 76.1003),
        entranceConfirmationTimestamp: confirmationTime,
      );

      expect(capture.initialLocation, same(initial));
      expect(capture.entranceGpsLocation, same(entranceGps));
      expect(capture.confirmedEntrance, const LatLng(11.1002, 76.1003));
      expect(capture.entranceConfirmationTimestamp, confirmationTime);
      expect(capture.initialAccuracyM, 32);
      expect(capture.initialCapturedAt, initial.capturedAt);
      expect(capture.entranceGpsAccuracyM, 8);
      expect(capture.entranceGpsCapturedAt, entranceGps.capturedAt);
      expect(capture.confirmedEntranceLatitude, 11.1002);
      expect(capture.confirmedEntranceLongitude, 76.1003);
      expect(
        capture.verificationStatus,
        LocationVerificationStatus.residentConfirmed,
      );
      expect(gpsAccuracyStatus(initial.accuracyMeters), GpsAccuracyStatus.poor);
      expect(
        gpsAccuracyStatus(entranceGps.accuracyMeters),
        GpsAccuracyStatus.good,
      );
      expect(
        gpsPointSeparationMeters(initial, entranceGps),
        inInclusiveRange(15, 16),
      );
    },
  );

  test('GPS alone is only captured, not citizen-confirmed', () {
    final capture = HouseLocationCapture(
      initialLocation: LocationReading(
        latitude: 11,
        longitude: 76,
        accuracyMeters: 5,
        capturedAt: DateTime.utc(2025),
      ),
    );

    expect(capture.verificationStatus, LocationVerificationStatus.gpsCaptured);
  });
}

class _FakeLocationPlatform implements LocationPlatform {
  _FakeLocationPlatform({
    this.serviceEnabled = true,
    this.permission = LocationPermissionState.granted,
    this.requestedPermission = LocationPermissionState.granted,
    LocationReading? reading,
    this.failLocationRead = false,
  }) : reading =
           reading ??
           LocationReading(
             latitude: 11.1,
             longitude: 76.1,
             accuracyMeters: 7,
             capturedAt: DateTime.utc(2025),
           );

  final bool serviceEnabled;
  final LocationPermissionState permission;
  final LocationPermissionState requestedPermission;
  final LocationReading reading;
  final bool failLocationRead;

  int permissionCheckCount = 0;
  int permissionRequestCount = 0;
  int locationReadCount = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermissionState> checkPermission() async {
    permissionCheckCount++;
    return permission;
  }

  @override
  Future<LocationPermissionState> requestPermission() async {
    permissionRequestCount++;
    return requestedPermission;
  }

  @override
  Future<LocationReading> getCurrentLocation() async {
    locationReadCount++;
    if (failLocationRead) throw StateError('simulated location failure');
    return reading;
  }
}
