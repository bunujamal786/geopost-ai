import 'dart:async';

import 'package:flutter/material.dart';

import '../data/google_maps_services.dart';
import 'osm_tiles.dart';

enum MapProviderKind { google, osm }

/// App-wide map provider, decided ONCE per app session.
///
/// Today (owner decision 2026-11-19, updated): OSM + Nominatim is the main
/// map. Google Maps is built but switched off — no key and no billing — so
/// every map screen uses OSM. Google turns on only if a key is added to
/// mobile/.env later:
/// - Key present (mobile/.env -> --dart-define-from-file) -> Google on every
///   map screen. No key (the current setup) -> OSM on every map screen.
/// - If Google rejects the key on any screen, the whole app switches to OSM
///   for the rest of the session and shows one short message.
/// - One provider per screen; Google content is never drawn on an OSM map.
///
/// Key check: Google's Maps SDK gives the app no signal when a key is
/// rejected (it just shows a blank map), so the first Google map screen of a
/// session runs ONE Geocoding request for the pilot-area centre (a public
/// point, never a house). This proves only the Geocoding API works; the one
/// key must have all three APIs enabled: Maps SDK for Android, Places API
/// (New), Geocoding API. Neither the key nor the request URL is ever logged.
class MapProvider extends ChangeNotifier {
  MapProvider({required String googleKey, GoogleMapsServices? services})
    : _kind = googleKey.isEmpty ? MapProviderKind.osm : MapProviderKind.google,
      google = googleKey.isEmpty ? null : (services ?? GoogleMapsServices(apiKey: googleKey));

  static const fallbackMessage = 'Google map is not available. Using the OSM map instead.';

  /// Null when no key is configured.
  final GoogleMapsServices? google;
  MapProviderKind _kind;
  Future<void>? _check;
  bool _messagePending = false;

  MapProviderKind get kind => _kind;
  bool get useGoogle => _kind == MapProviderKind.google;

  /// Runs the session key check once (no-op for OSM or if already done).
  Future<void> verifyOnce() {
    final g = google;
    if (!useGoogle || g == null) return Future.value();
    return _check ??= () async {
      try {
        await g.reverse(OsmTiles.pilotAreaCentre); // public point, not a house
      } on GoogleApiFailure catch (e) {
        if (e.keyRejected) reject();
      } catch (_) {
        // Network problems do not switch providers; tiles may still load.
      }
    }();
  }

  /// Google rejected the key: OSM for the rest of the session.
  void reject() {
    if (_kind == MapProviderKind.osm) return;
    _kind = MapProviderKind.osm;
    _messagePending = true;
    notifyListeners();
  }

  /// True exactly once after a fallback, so only one message is shown.
  bool takeFallbackMessage() {
    final pending = _messagePending;
    _messagePending = false;
    return pending;
  }
}

/// Builds the Google or the OSM version of a map, follows the app-wide
/// switch, runs the session key check and shows the one fallback message.
class MapProviderSwitch extends StatefulWidget {
  const MapProviderSwitch({
    super.key,
    required this.provider,
    required this.google,
    required this.osm,
  });

  final MapProvider provider;
  final WidgetBuilder google;
  final WidgetBuilder osm;

  @override
  State<MapProviderSwitch> createState() => _MapProviderSwitchState();
}

class _MapProviderSwitchState extends State<MapProviderSwitch> {
  @override
  void initState() {
    super.initState();
    widget.provider.addListener(_changed);
    unawaited(widget.provider.verifyOnce());
  }

  @override
  void dispose() {
    widget.provider.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (widget.provider.takeFallbackMessage()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text(MapProvider.fallbackMessage)));
      });
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.provider.useGoogle ? widget.google(context) : widget.osm(context);
}
