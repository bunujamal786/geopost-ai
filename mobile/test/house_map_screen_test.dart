import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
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

  testWidgets('OSM picker renders without KML and returns a manually selected point', (
    WidgetTester tester,
  ) async {
    const initial = LatLng(11.1001, 76.1001);
    LatLng? returnedEntrance;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                returnedEntrance = await Navigator.of(context).push<LatLng>(
                  MaterialPageRoute(
                    builder: (_) => HouseMapScreen(
                      initialLocation: initial,
                      pilotDataFuture: Future<KmlPilotData>.value(pilotData),
                    ),
                  ),
                );
              },
              child: const Text('Open map picker'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open map picker'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(TileLayer), findsOneWidget);
    // The pilot KML is not part of the default view (owner decision).
    expect(find.byType(PolygonLayer), findsNothing);
    expect(find.byType(PolylineLayer), findsNothing);
    expect(find.byType(MarkerLayer), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.text('Satellite'), findsNothing);
    expect(find.text('Hybrid'), findsNothing);
    expect(
      find.bySemanticsLabel(
        'Selected house entrance marker. Use Move entrance pin to drag.',
      ),
      findsOneWidget,
    );

    final mapRect = tester.getRect(find.byType(FlutterMap));
    await tester.tapAt(
      Offset(
        mapRect.left + mapRect.width * 0.52,
        mapRect.top + mapRect.height * 0.25,
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('Latitude'), findsNothing);
    final tappedPin = _pinPoint(tester);
    expect(tappedPin, isNot(initial));

    await tester.tap(find.byTooltip('Move entrance pin'));
    await tester.pump();
    final markerRect = tester.getRect(find.byIcon(Icons.location_pin));
    final markerDrag = await tester.startGesture(markerRect.center);
    await markerDrag.moveTo(markerRect.center + const Offset(40, -30));
    await tester.pump();
    await markerDrag.up();
    await tester.pump();
    expect(_pinPoint(tester), isNot(tappedPin));

    await tester.tap(find.text('Confirm House Location'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(returnedEntrance, isNotNull);
    expect(returnedEntrance!.latitude, isNot(initial.latitude));
  });
}

/// The entrance pin's position (coordinates are not shown as text).
LatLng _pinPoint(WidgetTester tester) => tester
    .widget<MarkerLayer>(find.byType(MarkerLayer))
    .markers
    .firstWhere((m) => m.key == const ValueKey<String>('selected-house-entrance'))
    .point;
