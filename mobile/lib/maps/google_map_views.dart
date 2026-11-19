import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import 'package:latlong2/latlong.dart';

/// Moves the camera of whichever map is shown (real Google map, or a fake in
/// tests).
abstract interface class MapMover {
  Future<void> moveTo(LatLng point, double zoom);
  Future<void> zoomBy(double delta);
  Future<void> fitPoints(List<LatLng> points);
}

class GoogleMover implements MapMover {
  GoogleMover(this._c);

  final gm.GoogleMapController _c;

  static gm.LatLng _g(LatLng p) => gm.LatLng(p.latitude, p.longitude);

  @override
  Future<void> moveTo(LatLng point, double zoom) =>
      _c.animateCamera(gm.CameraUpdate.newLatLngZoom(_g(point), zoom));

  @override
  Future<void> zoomBy(double delta) => _c.animateCamera(gm.CameraUpdate.zoomBy(delta));

  @override
  Future<void> fitPoints(List<LatLng> points) {
    if (points.length == 1) return moveTo(points.single, 17);
    final lats = points.map((p) => p.latitude);
    final lngs = points.map((p) => p.longitude);
    return _c.animateCamera(gm.CameraUpdate.newLatLngBounds(
      gm.LatLngBounds(
        southwest: gm.LatLng(lats.reduce((a, b) => a < b ? a : b), lngs.reduce((a, b) => a < b ? a : b)),
        northeast: gm.LatLng(lats.reduce((a, b) => a > b ? a : b), lngs.reduce((a, b) => a > b ? a : b)),
      ),
      56,
    ));
  }
}

enum MarkerKind { entrance, partner }

/// A marker on a Google map. Its position is never shown as text.
class MapMarkerSpec {
  const MapMarkerSpec({required this.id, required this.point, required this.kind, required this.title});

  final String id;
  final LatLng point;
  final MarkerKind kind;
  final String title;
}

typedef GoogleMarkersMapBuilder = Widget Function({
  required List<MapMarkerSpec> markers,
  required ValueChanged<MapMover> onReady,
});

/// Real Google map with markers (Navigate, Delivery house). Only built when
/// the app-wide provider is Google. Fits all markers when ready.
Widget buildGoogleMarkersMap({
  required List<MapMarkerSpec> markers,
  required ValueChanged<MapMover> onReady,
}) {
  final first = markers.first.point;
  return gm.GoogleMap(
    initialCameraPosition: gm.CameraPosition(target: gm.LatLng(first.latitude, first.longitude), zoom: 17),
    minMaxZoomPreference: const gm.MinMaxZoomPreference(12, 20),
    myLocationEnabled: false,
    myLocationButtonEnabled: false,
    zoomControlsEnabled: false,
    mapToolbarEnabled: false,
    rotateGesturesEnabled: false,
    tiltGesturesEnabled: false,
    markers: {
      for (final m in markers)
        gm.Marker(
          markerId: gm.MarkerId(m.id),
          position: gm.LatLng(m.point.latitude, m.point.longitude),
          infoWindow: gm.InfoWindow(title: m.title),
          icon: gm.BitmapDescriptor.defaultMarkerWithHue(
            m.kind == MarkerKind.entrance ? 10 : gm.BitmapDescriptor.hueAzure,
          ),
        ),
    },
    onMapCreated: (c) {
      final mover = GoogleMover(c);
      onReady(mover);
      if (markers.length > 1) {
        // Fit after the first layout so the bounds have a size to fit into.
        Future<void>.delayed(const Duration(milliseconds: 300), () => mover.fitPoints([for (final m in markers) m.point]));
      }
    },
  );
}
