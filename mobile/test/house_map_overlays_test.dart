import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/maps/house_map_screen.dart';
import 'package:geopost_ai/maps/kml_pilot_loader.dart';
import 'package:latlong2/latlong.dart';

void main() {
  late KmlPilotData pilotData;

  setUpAll(() {
    final kml = File('assets/images/maps/my area.kml').readAsStringSync();
    pilotData = KmlPilotLoader.parse(kml);
  });

  test('creates complete OSM overlays without clipping outside geometry', () {
    final overlays = KmlFlutterMapOverlays.fromData(pilotData);

    expect(overlays.polygons, hasLength(1));
    expect(overlays.pointMarkers, hasLength(24));
    expect(overlays.routes, hasLength(4));

    final boundary = overlays.polygons.single.points;
    expect(boundary, hasLength(38));
    expect(boundary.first, boundary.last);

    final routeSizes =
        overlays.routes.map((route) => route.points.length).toList()..sort();
    expect(routeSizes, [518, 585, 709, 869]);

    final outsidePoint = overlays.pointMarkers.singleWhere(
      (marker) =>
          (marker.point.longitude - 76.0407222).abs() < 0.000001 &&
          (marker.point.latitude - 11.1516212).abs() < 0.000001,
    );
    expect(outsidePoint.point.longitude, closeTo(76.0407222, 0.000001));
    expect(outsidePoint.point.latitude, closeTo(11.1516212, 0.000001));

    final routeEndingAtOutsidePoint = overlays.routes.singleWhere(
      (route) =>
          (route.points.last.longitude - outsidePoint.point.longitude).abs() <
              0.00001 &&
          (route.points.last.latitude - outsidePoint.point.latitude).abs() <
              0.00001,
    );
    expect(
      routeEndingAtOutsidePoint.points.last.longitude,
      closeTo(outsidePoint.point.longitude, 0.00001),
    );
    expect(
      routeEndingAtOutsidePoint.points.last.latitude,
      closeTo(outsidePoint.point.latitude, 0.00001),
    );
  });

  test('bounds include all KML geometry and an optional house coordinate', () {
    const houseLocation = LatLng(11.2, 76.1);
    final overlays = KmlFlutterMapOverlays.fromData(
      pilotData,
      additionalBoundsPoints: [houseLocation],
    );

    expect(overlays.bounds.north, houseLocation.latitude);
    expect(overlays.bounds.east, houseLocation.longitude);
    expect(overlays.bounds.south, lessThanOrEqualTo(11.1366489));
    expect(overlays.bounds.north, greaterThanOrEqualTo(11.1546804));
    expect(overlays.bounds.west, closeTo(76.0310112, 0.000001));
  });

  test('each KML point marker keeps its source coordinate', () {
    final overlays = KmlFlutterMapOverlays.fromData(pilotData);
    final markerCoordinates = overlays.pointMarkers
        .map((marker) => marker.point)
        .toSet();
    final sourceCoordinates = pilotData.points
        .map(
          (point) =>
              LatLng(point.coordinate.latitude, point.coordinate.longitude),
        )
        .toSet();

    expect(markerCoordinates, sourceCoordinates);
  });
}
