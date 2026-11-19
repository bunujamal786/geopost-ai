import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a URI in another app; returns false if nothing could open it.
typedef UrlOpener = Future<bool> Function(Uri uri);

Future<bool> defaultUrlOpener(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// Hand-off URIs to the phone's maps app (FLOW.md navigation standard), in
/// order: Google navigation intent (Android), a geo: link, then a Google Maps
/// directions URL in driving mode. Coordinates live only in these URIs; they
/// are never displayed or logged.
List<Uri> directionsUris(LatLng destination, {TargetPlatform? platform}) {
  final p = platform ?? defaultTargetPlatform;
  final ll = '${destination.latitude},${destination.longitude}';
  return [
    if (p == TargetPlatform.android) Uri.parse('google.navigation:q=$ll&mode=d'),
    Uri.parse('geo:$ll?q=$ll'),
    Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': ll,
      'travelmode': 'driving',
    }),
  ];
}

/// Tries each hand-off URI until one opens. Returns false when no maps app
/// is available (the caller stays on the in-app map).
Future<bool> openDirections(LatLng destination, UrlOpener open, {TargetPlatform? platform}) async {
  for (final uri in directionsUris(destination, platform: platform)) {
    if (await open(uri)) return true;
  }
  return false;
}

/// Rounded distance for display: "850 m" / "1.4 km". Never coordinates.
String roundedDistance(double meters) {
  if (meters < 1000) return '${(meters / 50).round() * 50} m';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}

/// ETA at a two-wheeler pace in village lanes (~12 km/h), at least 1 min.
String etaMinutes(double meters) => '${math.max(1, (meters / 200).round())} min';

double metersBetween(LatLng a, LatLng b) =>
    const Distance().as(LengthUnit.Meter, a, b);
