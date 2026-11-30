import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../api/api_client.dart';
import '../location/location_capture.dart';
import 'auth_repository.dart';
import 'house_repository.dart';

/// Address parts looked up from a map position. Any part may be empty when
/// the map has no name there (common in Mongam); the resident then types it.
@immutable
class PlaceAddress {
  const PlaceAddress({this.road = '', this.area = '', this.postcode = ''});

  static const empty = PlaceAddress();

  final String road;
  final String area;
  final String postcode;

  bool get isEmpty => road.isEmpty && area.isEmpty && postcode.isEmpty;

  /// Short label for the chip above the pin.
  String get chipLabel {
    final parts = [road, area].where((p) => p.isNotEmpty);
    return parts.isEmpty ? 'Road name not on the map here' : parts.join(', ');
  }
}

/// One search result. Coordinates are used only to move the map; they are
/// never shown in the UI.
@immutable
class PlaceResult {
  const PlaceResult({required this.label, required this.point});

  final String label;
  final LatLng point;
}

/// Reverse lookup (pin -> road/area/PIN). Must never throw: on any failure
/// it returns [PlaceAddress.empty].
abstract interface class ReverseGeocoder {
  Future<PlaceAddress> lookup(LatLng point);
}

/// Forward search for a road or landmark. Throws on network failure so the
/// UI can show an error.
abstract interface class AddressSearch {
  Future<List<PlaceResult>> search(String query);
}

/// Everything the resident enters during registration. The three location
/// values stay separate: inside reading, entrance GPS reading and the
/// resident-confirmed entrance (the pin). A hand-placed pin is never a GPS fix.
class RegistrationDraft {
  LocationReading? insideReading;
  LocationReading? entranceReading;

  /// Map centre at "Confirm entrance". Never shown as text.
  LatLng? confirmedEntrance;
  DateTime? confirmedAt;

  String houseName = '';
  String road = '';
  String area = '';
  String pinCode = '';
  String landmark = '';

  String get addressLine {
    final parts = [road, area].where((p) => p.trim().isNotEmpty).join(', ');
    final pin = pinCode.trim();
    if (parts.isEmpty) return pin;
    return pin.isEmpty ? parts : '$parts $pin';
  }

  bool get hasEntrance => confirmedEntrance != null;
  bool get hasDetails => houseName.trim().isNotEmpty;
}

/// Registration boundary. The demo implementation (demo_data.dart) issues a
/// demo House ID in memory; the API replaces it from Stage 5.
abstract class RegistrationRepository extends ChangeNotifier {
  bool get isDemo;

  RegistrationDraft get draft;

  void update(void Function(RegistrationDraft draft) change);

  /// Issues a House ID for the current draft (pending verification).
  Future<HouseSummary> submit();

  /// Starts a new, empty draft (e.g. "Register another house").
  void reset();

  /// Owner edit from House ID: loads [house] into a fresh draft so the
  /// details form and the entrance pin open with the current values.
  void startHouseEdit(HouseSummary house);

  /// Saves the edited draft to the registered house. The House ID and QR
  /// token stay the same; the status goes back to pending verification.
  Future<HouseSummary> saveHouseEdit();
}

/// A registration or house edit the server refused (A2). [message] is the
/// app's own text; [fields] are the refused parts (never their values).
class RegistrationException implements Exception {
  const RegistrationException(this.message, {this.fields = const {}});

  factory RegistrationException.from(ApiException e) => switch (e.code) {
    'invalid_request' => RegistrationException(
      checkFields(e.fields),
      fields: e.fields.toSet(),
    ),
    'too_many_houses' => const RegistrationException(tooManyHouses),
    'owner_only' => const RegistrationException(ownerOnly),
    'network' => const RegistrationException(AuthCopy.network),
    'not_signed_in' => const RegistrationException(AuthCopy.signInAgain),
    _ => const RegistrationException(AuthCopy.somethingWrong),
  };

  static const tooManyHouses = 'You can register up to 5 houses.';
  static const ownerOnly = 'Only the house owner can change this.';

  /// What the resident sees for each refused field.
  static const fieldNames = {
    'house_name': 'house name',
    'road': 'road',
    'area': 'area / locality',
    'pin_code': 'PIN code',
    'entrance': 'entrance pin',
    'entrance_note': 'entrance note',
    'landmarks': 'landmark',
    'inside_reading': 'inside reading',
    'entrance_reading': 'entrance GPS reading',
  };

  /// "Please check: PIN code." (the value is never repeated).
  static String checkFields(List<String> fields) {
    final names = [
      for (final f in fields)
        if (fieldNames[f] != null) fieldNames[f]!,
    ];
    return names.isEmpty ? 'Please check your details.' : 'Please check: ${names.join(', ')}.';
  }

  final String message;
  final Set<String> fields;

  @override
  String toString() => message;
}

/// PIN code rule: 6 digits, first digit 1-9 (India Post).
String? validatePinCode(String? value) {
  final v = (value ?? '').trim();
  if (v.isEmpty) return null; // optional when the map gives none
  return RegExp(r'^[1-9][0-9]{5}$').hasMatch(v)
      ? null
      : 'Enter a 6-digit PIN code.';
}
