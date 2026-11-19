import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geopost_ai/data/demo_data.dart';
import 'package:geopost_ai/location/location_capture.dart';
import 'package:geopost_ai/maps/osm_tiles.dart';
import 'package:geopost_ai/maps/satellite.dart';
import 'package:geopost_ai/screens/register/reg_pin_screen.dart';
import 'package:geopost_ai/theme/geopost_theme.dart';

class _NoGps implements LocationPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => false;
  @override
  Future<LocationPermissionState> checkPermission() async => LocationPermissionState.denied;
  @override
  Future<LocationPermissionState> requestPermission() async => LocationPermissionState.denied;
  @override
  Future<LocationReading> getCurrentLocation() => throw UnimplementedError();
}

Future<void> _open(WidgetTester tester, String key) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: GeoTheme.light(),
      home: RegPinScreen(
        registration: DemoRegistrationRepository(houses: DemoHouseRepository()),
        locationService: LocationCaptureService(platform: _NoGps()),
        search: const DemoAddressSearch(),
        reverse: const DemoReverseGeocoder(),
        satelliteKey: key,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('no key is compiled in by default (tests build without .env)', () {
    expect(EsriImagery.apiKey, isEmpty);
  });

  testWidgets('without a key the Satellite toggle is hidden; OSM is the default', (tester) async {
    await _open(tester, '');
    expect(find.byTooltip('Satellite'), findsNothing);
    expect(tester.widget<TileLayer>(find.byType(TileLayer)).urlTemplate, OsmTiles.urlTemplate);
    expect(find.text(OsmTiles.attribution), findsOneWidget);
  });

  testWidgets('with a key: Esri imagery, key only in a header, credit shown', (tester) async {
    const key = 'test-key-not-real';
    await _open(tester, key);
    final pin = tester.getCenter(find.byKey(const ValueKey('entrance-pin')));
    expect(tester.widget<TileLayer>(find.byType(TileLayer)).urlTemplate, OsmTiles.urlTemplate);

    await tester.tap(find.byTooltip('Satellite'));
    await tester.pumpAndSettle();
    final layer = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(layer.urlTemplate, EsriImagery.urlTemplate);
    expect(layer.urlTemplate!.contains(key), isFalse, reason: 'key never in the URL');
    expect(layer.tileProvider.headers['X-Esri-Authorization'], 'Bearer $key');
    expect(find.text(EsriImagery.attribution), findsOneWidget);
    expect(find.textContaining(key), findsNothing, reason: 'key never shown');
    expect(tester.getCenter(find.byKey(const ValueKey('entrance-pin'))), pin, reason: 'pin stays centred');

    await tester.tap(find.byTooltip('Show map'));
    await tester.pumpAndSettle();
    expect(tester.widget<TileLayer>(find.byType(TileLayer)).urlTemplate, OsmTiles.urlTemplate);
    expect(find.text(OsmTiles.attribution), findsOneWidget);
  });
}
