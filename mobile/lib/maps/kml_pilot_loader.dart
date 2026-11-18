import 'package:flutter/services.dart';
import 'package:xml/xml.dart';

/// Loads and parses the GEOPOST AI Manjeri–Mongam pilot KML asset.
///
/// KML coordinate tuples are written as longitude, latitude, altitude. This
/// loader converts them into named fields so a map renderer can later create
/// its own coordinate objects without accidentally swapping latitude/longitude.
class KmlPilotLoader {
  KmlPilotLoader._();

  static const assetPath = 'assets/images/maps/my area.kml';

  /// Loads the configured pilot-area KML from the Flutter asset bundle.
  static Future<KmlPilotData> loadAsset() async {
    final kml = await rootBundle.loadString(assetPath);
    return parse(kml);
  }

  /// Parses KML placemarks into polygon, point, and route records.
  ///
  /// The parser uses XML local names, so it accepts KML documents whether
  /// their elements use a default namespace or an explicit KML prefix.
  static KmlPilotData parse(String kml) {
    final document = XmlDocument.parse(kml);
    final polygons = <KmlPolygonFeature>[];
    final points = <KmlPointFeature>[];
    final routes = <KmlRouteFeature>[];

    for (final placemark in _descendants(document, 'Placemark')) {
      final name = _directChildText(placemark, 'name') ?? 'Unnamed feature';
      final description = _directChildText(placemark, 'description');

      for (final polygon in _descendants(placemark, 'Polygon')) {
        final outerBoundary = _firstDescendant(polygon, 'outerBoundaryIs');
        final outerRing = outerBoundary == null
            ? null
            : _firstDescendant(outerBoundary, 'LinearRing');
        final outerCoordinates = outerRing == null
            ? null
            : _firstDescendant(outerRing, 'coordinates');

        if (outerCoordinates == null) {
          throw FormatException(
            'Polygon "$name" does not contain an outer boundary ring.',
          );
        }

        final innerBoundaries = <List<KmlCoordinate>>[];
        for (final innerBoundary in _descendants(polygon, 'innerBoundaryIs')) {
          final innerRing = _firstDescendant(innerBoundary, 'LinearRing');
          final innerCoordinates = innerRing == null
              ? null
              : _firstDescendant(innerRing, 'coordinates');
          if (innerCoordinates == null) {
            throw FormatException(
              'Polygon "$name" contains an incomplete inner boundary ring.',
            );
          }
          innerBoundaries.add(_parseCoordinates(innerCoordinates, name));
        }

        polygons.add(
          KmlPolygonFeature(
            name: name,
            description: description,
            outerBoundary: _parseCoordinates(outerCoordinates, name),
            innerBoundaries: innerBoundaries,
          ),
        );
      }

      for (final point in _descendants(placemark, 'Point')) {
        final coordinatesElement = _firstDescendant(point, 'coordinates');
        if (coordinatesElement == null) {
          throw FormatException('Point "$name" has no coordinates.');
        }
        final coordinates = _parseCoordinates(coordinatesElement, name);
        if (coordinates.length != 1) {
          throw FormatException(
            'Point "$name" must contain exactly one coordinate tuple.',
          );
        }
        points.add(
          KmlPointFeature(
            name: name,
            description: description,
            coordinate: coordinates.single,
          ),
        );
      }

      for (final lineString in _descendants(placemark, 'LineString')) {
        final coordinatesElement = _firstDescendant(lineString, 'coordinates');
        if (coordinatesElement == null) {
          throw FormatException('Route "$name" has no coordinates.');
        }
        final coordinates = _parseCoordinates(coordinatesElement, name);
        if (coordinates.length < 2) {
          throw FormatException(
            'Route "$name" must contain at least two coordinate tuples.',
          );
        }
        routes.add(
          KmlRouteFeature(
            name: name,
            description: description,
            coordinates: coordinates,
          ),
        );
      }
    }

    return KmlPilotData(polygons: polygons, points: points, routes: routes);
  }

  static List<KmlCoordinate> _parseCoordinates(
    XmlElement element,
    String featureName,
  ) {
    final text = element.innerText.trim();
    if (text.isEmpty) {
      throw FormatException('Feature "$featureName" has empty coordinates.');
    }

    return text
        .split(RegExp(r'\s+'))
        .map((tuple) => _parseCoordinate(tuple, featureName))
        .toList(growable: false);
  }

  static KmlCoordinate _parseCoordinate(String tuple, String featureName) {
    final values = tuple.split(',');
    if (values.length < 2 || values.length > 3) {
      throw FormatException(
        'Invalid coordinate tuple "$tuple" in feature "$featureName".',
      );
    }

    final longitude = double.tryParse(values[0]);
    final latitude = double.tryParse(values[1]);
    final altitude = values.length == 3 && values[2].isNotEmpty
        ? double.tryParse(values[2])
        : null;

    if (longitude == null || latitude == null) {
      throw FormatException(
        'Invalid longitude or latitude in feature "$featureName".',
      );
    }
    if ((values.length == 3 && values[2].isNotEmpty && altitude == null) ||
        !longitude.isFinite ||
        !latitude.isFinite ||
        (altitude != null && !altitude.isFinite)) {
      throw FormatException(
        'Non-numeric coordinate value in feature "$featureName".',
      );
    }
    if (longitude < -180 ||
        longitude > 180 ||
        latitude < -90 ||
        latitude > 90) {
      throw FormatException(
        'Coordinate out of longitude/latitude range in feature '
        '"$featureName": "$tuple".',
      );
    }

    return KmlCoordinate(
      latitude: latitude,
      longitude: longitude,
      altitude: altitude,
    );
  }

  static String? _directChildText(XmlElement parent, String localName) {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == localName) {
        final value = child.innerText.trim();
        return value.isEmpty ? null : value;
      }
    }
    return null;
  }

  static XmlElement? _firstDescendant(XmlNode parent, String localName) {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == localName) return child;
      final match = _firstDescendant(child, localName);
      if (match != null) return match;
    }
    return null;
  }

  static Iterable<XmlElement> _descendants(
    XmlNode parent,
    String localName,
  ) sync* {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == localName) yield child;
      yield* _descendants(child, localName);
    }
  }
}

class KmlPilotData {
  KmlPilotData({
    required List<KmlPolygonFeature> polygons,
    required List<KmlPointFeature> points,
    required List<KmlRouteFeature> routes,
  }) : polygons = List.unmodifiable(polygons),
       points = List.unmodifiable(points),
       routes = List.unmodifiable(routes);

  final List<KmlPolygonFeature> polygons;
  final List<KmlPointFeature> points;
  final List<KmlRouteFeature> routes;
}

class KmlPolygonFeature {
  KmlPolygonFeature({
    required this.name,
    required this.outerBoundary,
    required List<List<KmlCoordinate>> innerBoundaries,
    this.description,
  }) : innerBoundaries = List.unmodifiable(
         innerBoundaries.map(List<KmlCoordinate>.unmodifiable),
       );

  final String name;
  final String? description;
  final List<KmlCoordinate> outerBoundary;
  final List<List<KmlCoordinate>> innerBoundaries;
}

class KmlPointFeature {
  const KmlPointFeature({
    required this.name,
    required this.coordinate,
    this.description,
  });

  final String name;
  final String? description;
  final KmlCoordinate coordinate;
}

class KmlRouteFeature {
  KmlRouteFeature({
    required this.name,
    required List<KmlCoordinate> coordinates,
    this.description,
  }) : coordinates = List.unmodifiable(coordinates);

  final String name;
  final String? description;
  final List<KmlCoordinate> coordinates;
}

class KmlCoordinate {
  const KmlCoordinate({
    required this.latitude,
    required this.longitude,
    this.altitude,
  });

  final double latitude;
  final double longitude;
  final double? altitude;
}
