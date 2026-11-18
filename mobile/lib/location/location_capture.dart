import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, kDebugMode;
import 'package:geolocator/geolocator.dart' as geolocator;
import 'package:latlong2/latlong.dart';

/// Product-facing accuracy bands. These describe the device-reported radius;
/// they are not guarantees about the true location error.
enum GpsAccuracyStatus {
  excellent('Excellent', '0–5 m'),
  good('Good', '>5–10 m'),
  moderate('Moderate', '>10–20 m'),
  poor('Poor', '>20 m');

  const GpsAccuracyStatus(this.label, this.rangeLabel);

  final String label;
  final String rangeLabel;
}

GpsAccuracyStatus gpsAccuracyStatus(double accuracyMeters) {
  if (!accuracyMeters.isFinite || accuracyMeters < 0) {
    throw ArgumentError.value(
      accuracyMeters,
      'accuracyMeters',
      'Must be a finite, non-negative distance.',
    );
  }
  if (accuracyMeters <= 5) return GpsAccuracyStatus.excellent;
  if (accuracyMeters <= 10) return GpsAccuracyStatus.good;
  if (accuracyMeters <= 20) return GpsAccuracyStatus.moderate;
  return GpsAccuracyStatus.poor;
}

enum LocationPermissionState { denied, deniedForever, granted }

/// "±12.0 m · Moderate (>10–20 m) · captured 10:42:05" (local time).
String describeReading(LocationReading reading) {
  final band = gpsAccuracyStatus(reading.accuracyMeters);
  final t = reading.capturedAt.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '±${reading.accuracyMeters.toStringAsFixed(1)} m · ${band.label} '
      '(${band.rangeLabel}) · captured ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// Optional abilities beyond a single fix. The device platform implements
/// this so capture can listen for a short while and keep the best reading.
abstract interface class StreamingLocationPlatform {
  /// Continuous position updates; cancelled when capture finishes.
  Stream<LocationReading> positionStream();

  /// False when the OS granted only approximate location (Android 12+
  /// "Use precise location" off, iOS "Precise" off).
  Future<bool> isPreciseLocationGranted();
}

/// Device-location operations used by [LocationCaptureService]. Keeping the
/// platform boundary small makes permission and failure paths testable without
/// invoking native location services in widget tests.
abstract interface class LocationPlatform {
  Future<bool> isLocationServiceEnabled();

  Future<LocationPermissionState> checkPermission();

  Future<LocationPermissionState> requestPermission();

  Future<LocationReading> getCurrentLocation();
}

class LocationReading {
  const LocationReading({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.capturedAt,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime capturedAt;

  LatLng get latLng => LatLng(latitude, longitude);
}

/// Returns nominal great-circle separation between two reported points.
/// It does not account for either reading's accuracy radius and must not be
/// interpreted as an accuracy estimate or a reason to average coordinates.
double gpsPointSeparationMeters(LocationReading first, LocationReading second) {
  const earthRadiusMeters = 6371008.8;
  final firstLatitude = _degreesToRadians(first.latitude);
  final secondLatitude = _degreesToRadians(second.latitude);
  final latitudeDelta = _degreesToRadians(second.latitude - first.latitude);
  final longitudeDelta = _degreesToRadians(second.longitude - first.longitude);
  final haversine =
      math.pow(math.sin(latitudeDelta / 2), 2) +
      math.cos(firstLatitude) *
          math.cos(secondLatitude) *
          math.pow(math.sin(longitudeDelta / 2), 2);
  final boundedHaversine = haversine.clamp(0.0, 1.0).toDouble();
  return earthRadiusMeters *
      2 *
      math.atan2(math.sqrt(boundedHaversine), math.sqrt(1 - boundedHaversine));
}

double _degreesToRadians(double degrees) => degrees * math.pi / 180;

enum LocationCaptureFailure {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  captureFailed,
  invalidReading,
  approximateOnly,
}

class LocationCaptureException implements Exception {
  const LocationCaptureException(this.failure, this.message);

  final LocationCaptureFailure failure;
  final String message;

  @override
  String toString() => message;
}

class LocationCaptureService {
  const LocationCaptureService({
    required this.platform,
    this.window = const Duration(seconds: 15),
    this.goodEnoughMeters = 10,
  });

  factory LocationCaptureService.device() =>
      LocationCaptureService(platform: GeolocatorLocationPlatform());

  final LocationPlatform platform;

  /// How long to listen for better readings (streaming platforms only).
  final Duration window;

  /// Stop listening early once a reading is this accurate or better.
  final double goodEnoughMeters;

  Future<LocationReading> capture() async {
    try {
      if (!await platform.isLocationServiceEnabled()) {
        throw const LocationCaptureException(
          LocationCaptureFailure.serviceDisabled,
          'Location services are turned off. Enable them and retry.',
        );
      }

      var permission = await platform.checkPermission();
      if (permission == LocationPermissionState.denied) {
        permission = await platform.requestPermission();
      }
      if (permission == LocationPermissionState.deniedForever) {
        throw const LocationCaptureException(
          LocationCaptureFailure.permissionDeniedForever,
          'Location permission is blocked. Allow location access in Settings, then retry.',
        );
      }
      if (permission != LocationPermissionState.granted) {
        throw const LocationCaptureException(
          LocationCaptureFailure.permissionDenied,
          'Location permission was not granted. Allow it to capture a GPS reading.',
        );
      }

      final source = platform;
      final LocationReading reading;
      if (source is StreamingLocationPlatform) {
        final streaming = source as StreamingLocationPlatform;
        if (!await streaming.isPreciseLocationGranted()) {
          throw const LocationCaptureException(
            LocationCaptureFailure.approximateOnly,
            'Precise location is off for GEOPOST, so readings are only '
            'approximate. In Settings > Apps > GEOPOST AI > Permissions > '
            'Location, turn on "Use precise location", then retry.',
          );
        }
        reading = await _bestFromStream(streaming);
      } else {
        reading = await platform.getCurrentLocation();
      }
      _validate(reading);
      return LocationReading(
        latitude: reading.latitude,
        longitude: reading.longitude,
        accuracyMeters: reading.accuracyMeters,
        capturedAt: reading.capturedAt.toUtc(),
      );
    } on LocationCaptureException {
      rethrow;
    } on TimeoutException catch (error, stackTrace) {
      _logCaptureError(error, stackTrace);
      throw const LocationCaptureException(
        LocationCaptureFailure.captureFailed,
        'Timed out waiting for a GPS fix. Retry, or move near an outdoor opening. '
        'On an emulator, set a location in Extended Controls and press Set Location.',
      );
    } catch (error, stackTrace) {
      _logCaptureError(error, stackTrace);
      throw const LocationCaptureException(
        LocationCaptureFailure.captureFailed,
        'Could not capture a GPS reading. Retry, or move near an outdoor opening.',
      );
    }
  }

  /// Debug builds only: print the real error type so failures are not hidden.
  /// Release builds stay silent, and no coordinates are ever logged.
  void _logCaptureError(Object error, StackTrace stackTrace) {
    if (kDebugMode) {
      debugPrint('GPS capture failed: ${error.runtimeType}: $error');
      debugPrint('$stackTrace');
    }
  }

  /// Listens for up to [window] and keeps the reading with the smallest
  /// accuracy radius, stopping early at [goodEnoughMeters] or better. The
  /// first fix is often a coarse network/fused one, so it is not taken as is.
  /// No reading in the window -> TimeoutException (handled by [capture]).
  Future<LocationReading> _bestFromStream(StreamingLocationPlatform source) {
    final done = Completer<LocationReading>();
    LocationReading? best;
    StreamSubscription<LocationReading>? subscription;
    Timer? timer;

    void finish([Object? error, StackTrace? stackTrace]) {
      timer?.cancel();
      unawaited(subscription?.cancel());
      if (done.isCompleted) return;
      if (best != null) {
        done.complete(best);
      } else if (error != null) {
        done.completeError(error, stackTrace);
      } else {
        done.completeError(
          TimeoutException('No GPS reading within the capture window', window),
        );
      }
    }

    subscription = source.positionStream().listen(
      (reading) {
        if (!_isValid(reading)) return;
        if (best == null || reading.accuracyMeters < best!.accuracyMeters) {
          best = reading;
        }
        if (best!.accuracyMeters <= goodEnoughMeters) finish();
      },
      onError: finish,
      onDone: finish,
    );
    timer = Timer(window, finish);
    return done.future;
  }

  bool _isValid(LocationReading reading) =>
      reading.latitude.isFinite &&
      reading.longitude.isFinite &&
      reading.latitude.abs() <= 90 &&
      reading.longitude.abs() <= 180 &&
      reading.accuracyMeters.isFinite &&
      reading.accuracyMeters >= 0;

  void _validate(LocationReading reading) {
    final validCoordinates =
        reading.latitude.isFinite &&
        reading.longitude.isFinite &&
        reading.latitude >= -90 &&
        reading.latitude <= 90 &&
        reading.longitude >= -180 &&
        reading.longitude <= 180;
    final validAccuracy =
        reading.accuracyMeters.isFinite && reading.accuracyMeters >= 0;
    if (!validCoordinates || !validAccuracy) {
      throw const LocationCaptureException(
        LocationCaptureFailure.invalidReading,
        'The device returned invalid coordinates or accuracy. Retry GPS capture.',
      );
    }
  }
}

class GeolocatorLocationPlatform
    implements LocationPlatform, StreamingLocationPlatform {
  @override
  Future<bool> isLocationServiceEnabled() =>
      geolocator.Geolocator.isLocationServiceEnabled();

  @override
  Future<LocationPermissionState> checkPermission() async =>
      _permissionState(await geolocator.Geolocator.checkPermission());

  @override
  Future<LocationPermissionState> requestPermission() async =>
      _permissionState(await geolocator.Geolocator.requestPermission());

  @override
  Stream<LocationReading> positionStream() {
    final geolocator.LocationSettings settings =
        defaultTargetPlatform == TargetPlatform.android
        ? geolocator.AndroidSettings(
            accuracy: geolocator.LocationAccuracy.best,
            distanceFilter: 0,
            intervalDuration: const Duration(seconds: 1),
          )
        : const geolocator.LocationSettings(
            accuracy: geolocator.LocationAccuracy.best,
            distanceFilter: 0,
          );
    return geolocator.Geolocator.getPositionStream(locationSettings: settings)
        .map(
          (position) => LocationReading(
            latitude: position.latitude,
            longitude: position.longitude,
            accuracyMeters: position.accuracy,
            capturedAt: position.timestamp,
          ),
        );
  }

  @override
  Future<bool> isPreciseLocationGranted() async {
    try {
      return await geolocator.Geolocator.getLocationAccuracy() ==
          geolocator.LocationAccuracyStatus.precise;
    } catch (_) {
      // Not supported on this platform/version: do not block capture.
      return true;
    }
  }

  @override
  Future<LocationReading> getCurrentLocation() async {
    final position = await geolocator.Geolocator.getCurrentPosition(
      locationSettings: const geolocator.LocationSettings(
        accuracy: geolocator.LocationAccuracy.high,
        timeLimit: Duration(seconds: 25),
      ),
    );
    return LocationReading(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyMeters: position.accuracy,
      capturedAt: position.timestamp,
    );
  }

  LocationPermissionState _permissionState(
    geolocator.LocationPermission permission,
  ) {
    return switch (permission) {
      geolocator.LocationPermission.whileInUse ||
      geolocator.LocationPermission.always => LocationPermissionState.granted,
      geolocator.LocationPermission.deniedForever =>
        LocationPermissionState.deniedForever,
      geolocator.LocationPermission.denied ||
      geolocator.LocationPermission.unableToDetermine =>
        LocationPermissionState.denied,
    };
  }
}

enum LocationVerificationStatus {
  notCaptured('Not captured'),
  gpsCaptured('GPS captured; not independently verified'),
  /// Placed or confirmed by the resident on the map. Not a GPS fix and not
  /// independent verification.
  residentConfirmed('Resident-confirmed entrance');

  const LocationVerificationStatus(this.label);

  final String label;
}

/// In-memory registration record. Persistence and backend serialization belong
/// to Stage 5 and later; this model keeps GPS candidates separate from the
/// resident-confirmed entrance in the current client flow.
class HouseLocationCapture {
  const HouseLocationCapture({
    this.initialLocation,
    this.entranceGpsLocation,
    this.confirmedEntrance,
    this.entranceConfirmationTimestamp,
  });

  final LocationReading? initialLocation;
  final LocationReading? entranceGpsLocation;
  final LatLng? confirmedEntrance;
  final DateTime? entranceConfirmationTimestamp;

  double? get initialLatitude => initialLocation?.latitude;
  double? get initialLongitude => initialLocation?.longitude;
  double? get initialAccuracyM => initialLocation?.accuracyMeters;
  DateTime? get initialCapturedAt => initialLocation?.capturedAt;

  double? get entranceGpsLatitude => entranceGpsLocation?.latitude;
  double? get entranceGpsLongitude => entranceGpsLocation?.longitude;
  double? get entranceGpsAccuracyM => entranceGpsLocation?.accuracyMeters;
  DateTime? get entranceGpsCapturedAt => entranceGpsLocation?.capturedAt;

  double? get confirmedEntranceLatitude => confirmedEntrance?.latitude;
  double? get confirmedEntranceLongitude => confirmedEntrance?.longitude;

  LocationVerificationStatus get verificationStatus {
    if (confirmedEntrance != null && entranceConfirmationTimestamp != null) {
      return LocationVerificationStatus.residentConfirmed;
    }
    if (initialLocation != null || entranceGpsLocation != null) {
      return LocationVerificationStatus.gpsCaptured;
    }
    return LocationVerificationStatus.notCaptured;
  }
}
