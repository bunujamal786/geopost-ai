import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/house_api.dart';
import '../data/auth_repository.dart';
import '../data/house_repository.dart';
import '../data/registration_repository.dart';
import '../data/server_house_repository.dart';
import '../photos/photo_capture.dart';

/// Keeps the session's gate and house photos ([SessionPhotos], memory only)
/// in step with the server (A2 item 7, backend B3).
///
/// - Take / Upload: the new bytes are sent with
///   `PUT /houses/{id}/photos/{gate|house}` (raw JPEG/PNG body). A photo
///   taken during registration, before the house exists, is sent right after
///   the House ID is issued. Remove -> `DELETE`.
/// - When a house loads, its photos are read with `GET` into memory only;
///   never written to a file or the gallery.
/// - A failed upload or removal puts the previous photo back and sets
///   [error] to a short text (no silent mismatch).
/// - Log out: the house is cleared first, then the photos (nothing is sent).
class ServerPhotoSync {
  ServerPhotoSync({required this.houses, required this.photos}) {
    houses.addListener(_followHouse);
    photos.addListener(_followPhotos);
  }

  final ServerHouseRepository houses;
  final SessionPhotos photos;

  /// A failed photo change (shown once, then cleared).
  final error = ValueNotifier<String?>(null);

  static const tooLarge = 'This photo is too large (over 5 MB). Choose a smaller one.';

  HouseApi get _api => houses.api;

  String? _houseId; // the house whose photos are in [photos]
  final Map<String, Uint8List?> _synced = {'gate': null, 'house': null};
  bool _applying = false;
  final Set<String> _busy = {};

  Uint8List? _local(String kind) => kind == 'gate' ? photos.gate : photos.house;

  void _setLocal(String kind, Uint8List? bytes) {
    _applying = true;
    try {
      if (kind == 'gate') {
        photos.gate = bytes;
      } else {
        photos.house = bytes;
      }
    } finally {
      _applying = false;
    }
  }

  /// Log out: drop both photos from memory (also one taken during an
  /// unfinished registration). Call after the house is cleared.
  void clear() {
    _houseId = null;
    _synced.updateAll((_, _) => null);
    _setLocal('gate', null);
    _setLocal('house', null);
    error.value = null;
  }

  void _followHouse() {
    final house = houses.current;
    if (houses.loadState == HouseLoad.none || houses.loadState == HouseLoad.loading) {
      // Signed out, no house, or a full (re)load: drop the photos of the old
      // house (nothing is sent) so the server's copy is read fresh. Before
      // registering (no house yet), a photo taken on About your house stays
      // until the House ID exists.
      if (_houseId != null) {
        _houseId = null;
        _synced.updateAll((_, _) => null);
        _setLocal('gate', null);
        _setLocal('house', null);
      }
      return;
    }
    if (houses.loadState != HouseLoad.ready || house == null || house.id == _houseId) return;
    _houseId = house.id;
    _synced.updateAll((_, _) => null);
    for (final kind in const ['gate', 'house']) {
      final onServer = kind == 'gate' ? house.gatePhoto : house.housePhoto;
      if (onServer) {
        _download(house.id, kind);
      } else if (_local(kind) != null && house.isOwner) {
        _upload(house.id, kind, _local(kind)!); // taken before the House ID existed
      }
    }
  }

  Future<void> _download(String id, String kind) async {
    try {
      final bytes = await _api.downloadPhoto(id, kind);
      if (id != _houseId) return;
      _synced[kind] = bytes;
      _setLocal(kind, bytes);
    } on ApiException {
      // Not shown; Home offers "Add gate photo" again only if none is here.
    }
  }

  void _followPhotos() {
    final id = _houseId;
    final house = houses.current;
    if (_applying || id == null || house == null || !house.isOwner) return;
    for (final kind in const ['gate', 'house']) {
      if (_busy.contains(kind)) continue;
      final local = _local(kind);
      if (identical(local, _synced[kind])) continue;
      if (local == null) {
        _remove(id, kind);
      } else {
        _upload(id, kind, local);
      }
    }
  }

  Future<void> _upload(String id, String kind, Uint8List bytes) async {
    _busy.add(kind);
    try {
      await _api.uploadPhoto(id, kind, bytes);
      if (id != _houseId) return;
      _synced[kind] = bytes;
      _mark(kind, true);
    } on ApiException catch (e) {
      if (id != _houseId) return;
      _setLocal(kind, _synced[kind]); // the previous photo shows again
      error.value = messageFor(e);
    } finally {
      _busy.remove(kind);
    }
    _followPhotos(); // a change made meanwhile
  }

  Future<void> _remove(String id, String kind) async {
    _busy.add(kind);
    try {
      await _api.deletePhoto(id, kind);
      if (id != _houseId) return;
      _synced[kind] = null;
      _mark(kind, false);
    } on ApiException catch (e) {
      if (id != _houseId) return;
      if (e.code == 'not_found') {
        _synced[kind] = null; // already gone on the server
        _mark(kind, false);
      } else {
        _setLocal(kind, _synced[kind]);
        error.value = messageFor(e);
      }
    } finally {
      _busy.remove(kind);
    }
    _followPhotos();
  }

  void _mark(String kind, bool present) {
    final house = houses.current;
    if (house == null) return;
    houses.setHouse(kind == 'gate' ? house.copyWith(gatePhoto: present) : house.copyWith(housePhoto: present));
  }

  static String messageFor(ApiException e) => switch (e.code) {
    'photo_too_large' => tooLarge,
    'unsupported_photo' => PhotoCopy.unsupported,
    'network' => AuthCopy.network,
    'owner_only' => RegistrationException.ownerOnly,
    'not_signed_in' => AuthCopy.signInAgain,
    _ => AuthCopy.somethingWrong,
  };
}
