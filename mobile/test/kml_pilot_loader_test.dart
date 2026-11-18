import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/maps/kml_pilot_loader.dart';

void main() {
  test('parses all Manjeri–Mongam pilot KML geometry without clipping', () {
    final kml = File('assets/images/maps/my area.kml').readAsStringSync();
    final data = KmlPilotLoader.parse(kml);

    expect(data.polygons, hasLength(1));
    expect(data.points, hasLength(24));
    expect(data.routes, hasLength(4));

    final boundary = data.polygons.single.outerBoundary;
    expect(boundary.length, 38);
    expect(boundary.first.latitude, boundary.last.latitude);
    expect(boundary.first.longitude, boundary.last.longitude);

    final routeVertexCounts =
        data.routes.map((route) => route.coordinates.length).toList()..sort();
    expect(routeVertexCounts, [518, 585, 709, 869]);

    final outsidePoint = data.points.singleWhere(
      (point) => point.name.startsWith('522R+M7Q'),
    );
    expect(outsidePoint.coordinate.longitude, closeTo(76.0407222, 0.000001));
    expect(outsidePoint.coordinate.latitude, closeTo(11.1516212, 0.000001));

    final routeToOutsidePoint = data.routes.singleWhere(
      (route) => route.name.startsWith('Directions from 42WM+549'),
    );
    expect(
      routeToOutsidePoint.coordinates.last.longitude,
      closeTo(outsidePoint.coordinate.longitude, 0.00001),
    );
    expect(
      routeToOutsidePoint.coordinates.last.latitude,
      closeTo(outsidePoint.coordinate.latitude, 0.00001),
    );
  });
}
