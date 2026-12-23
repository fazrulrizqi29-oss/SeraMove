import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:transit_route_optimizer/transport/models/transport_edge_geometry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<TransportEdgeGeometry> geometries;
  late Map<String, TransportEdgeGeometry> lookup;
  late Map<String, Map<String, dynamic>> rawLookup;

  setUpAll(() async {
    final raw = await rootBundle.loadString(
      'assets/data_v1_1_0/transport_edge_geometries.json',
    );

    final records = (jsonDecode(raw) as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();

    rawLookup = {
      for (final record in records) record['edge_id'] as String: record,
    };

    geometries = records.map(TransportEdgeGeometry.fromJson).toList();

    lookup = {for (final geometry in geometries) geometry.edgeId: geometry};
  });

  test('01 - All geometry records parsed', () {
    expect(geometries.length, 4400);
  });

  test('02 - Unique geometry identifiers', () {
    expect(lookup.length, 4400);
  });

  test('03 - LineString count', () {
    expect(geometries.where((g) => g.isLineString).length, 3085);
  });

  test('04 - Point count', () {
    expect(geometries.where((g) => g.isPoint).length, 1315);
  });

  test('05 - Total network coordinates', () {
    final total = geometries.fold<int>(
      0,
      (sum, g) => sum + g.coordinates.length,
    );

    expect(total, 36530);
  });

  test('06 - Coordinate conversion', () {
    final point = lookup['TR000993']!.sourceCoordinate;

    expect(point.latitude, closeTo(-6.10983113, 1e-9));
    expect(point.longitude, closeTo(106.16783012, 1e-9));
  });

  test('07 - All coordinate ranges', () {
    for (final g in geometries) {
      for (final point in [
        g.sourceCoordinate,
        g.targetCoordinate,
        ...g.coordinates,
        ...g.sourceConnector,
        ...g.targetConnector,
      ]) {
        expect(point.latitude, inInclusiveRange(-7, -6));
        expect(point.longitude, inInclusiveRange(106, 107));
      }
    }
  });

  test('08 - Ride geometry count', () {
    expect(geometries.where((g) => g.isRide).length, 234);
  });

  test('09 - OSMnx walking geometry count', () {
    expect(geometries.where((g) => g.isOsmWalkingGeometry).length, 2886);
  });

  test('10 - Reference ride coordinates', () {
    final g = lookup['TR000616']!;

    expect(g.isRide, isTrue);
    expect(g.isOsmRideGeometry, isTrue);
    expect(g.coordinates.length, 86);
    expect(g.routeId, '03');
    expect(g.direction, 'inbound');
    expect(g.geometryReferenceId, 'BUS00104');
  });

  test('11 - Ride geometry and graph weights remain distinct', () {
    final g = lookup['TR000616']!;

    expect(g.networkDistanceM, closeTo(2370.271913, 1e-6));

    expect(g.candidateDistanceM, closeTo(2371.80052, 1e-6));

    expect(g.candidateDistanceKm, closeTo(2.37180052, 1e-9));
  });

  test('12 - Reference access geometry', () {
    final g = lookup['TR000993']!;

    expect(g.isWalking, isTrue);
    expect(g.coordinates.length, 16);
    expect(g.geometryReferenceId, 'WP00137');
    expect(g.candidateDistanceM, closeTo(374.167848, 1e-6));
    expect(g.candidateTimeMinutes, closeTo(5.612518, 1e-6));
  });

  test('13 - Reference egress geometry', () {
    final g = lookup['TR000998']!;

    expect(g.isWalking, isTrue);
    expect(g.coordinates.length, 18);
    expect(g.candidateDistanceM, closeTo(232.332266, 1e-6));
    expect(g.connectorDistanceM, closeTo(24.909272, 1e-6));
  });

  test('14 - Boarding activity is not rendered as a line', () {
    final g = lookup['TR000215']!;

    expect(g.isActivity, isTrue);
    expect(g.isPoint, isTrue);
    expect(g.canRenderNetwork, isFalse);
    expect(g.candidateTimeMinutes, 3.0);
    expect(g.geometryReferenceId, isNull);
  });

  test('15 - Alighting activity is not rendered as a line', () {
    final g = lookup['TR000220']!;

    expect(g.isActivity, isTrue);
    expect(g.isPoint, isTrue);
    expect(g.canRenderNetwork, isFalse);
    expect(g.candidateTimeMinutes, 0.5);
  });

  test('16 - Source and target connector records', () {
    expect(geometries.where((g) => g.sourceConnector.isNotEmpty).length, 2886);

    expect(geometries.where((g) => g.targetConnector.isNotEmpty).length, 2886);
  });

  test('17 - Significant connector count', () {
    expect(geometries.where((g) => g.hasSignificantConnector).length, 444);
  });

  test('18 - Long connector count', () {
    expect(geometries.where((g) => g.hasLongConnector).length, 158);
  });

  test('19 - Zero-length connector is not drawable', () {
    final g = lookup['TR001328']!;

    expect(g.sourceConnector.length, 2);
    expect(g.targetConnector.length, 2);
    expect(g.hasSourceConnector, isFalse);
    expect(g.hasTargetConnector, isFalse);
    expect(g.hasConnector, isFalse);
    expect(g.drawableComponents.length, 1);
  });

  test('20 - Source connector remains separate', () {
    final g = lookup['TR000993']!;

    expect(g.hasSourceConnector, isTrue);
    expect(g.hasTargetConnector, isFalse);
    expect(g.drawableComponents.length, 2);
    expect(g.drawableComponents.first, g.sourceConnector);
    expect(g.drawableComponents.last, g.coordinates);
  });

  test('21 - Target connector remains separate', () {
    final g = lookup['TR000998']!;

    expect(g.hasSourceConnector, isFalse);
    expect(g.hasTargetConnector, isTrue);
    expect(g.drawableComponents.length, 2);
    expect(g.drawableComponents.first, g.coordinates);
    expect(g.drawableComponents.last, g.targetConnector);
  });

  test('22 - Geometry warning preserved', () {
    final g = lookup['TR000993']!;

    expect(g.hasWarning, isTrue);
    expect(g.warningReasons, contains('EXTREME_DETOUR'));
    expect(g.warningReasons, contains('HIGH_WEIGHT_DIFFERENCE'));
    expect(g.investigationPriority, 'P1_EXTREME_DETOUR');
  });

  test('23 - Field validation status preserved', () {
    expect(geometries.where((g) => g.fieldVerified).length, 0);

    expect(lookup['TR000993']!.hasUnverifiedConnector, isTrue);
  });

  test('24 - All geometries structurally valid', () {
    expect(geometries.every((g) => g.geometryValid), isTrue);
  });

  test('25 - All Point network geometries excluded from lines', () {
    for (final g in geometries.where((g) => g.isPoint)) {
      expect(g.canRenderNetwork, isFalse);
      expect(g.renderAsRoute, isFalse);
    }
  });

  test('26 - Geometry coordinate lists are immutable', () {
    final g = lookup['TR000993']!;

    expect(
      () => g.coordinates.add(const LatLng(-6.1, 106.1)),
      throwsUnsupportedError,
    );

    expect(() => g.sourceConnector.clear(), throwsUnsupportedError);

    expect(() => g.targetConnector.clear(), throwsUnsupportedError);
  });

  test('27 - Reject unsupported coordinate order', () {
    final json = Map<String, dynamic>.from(rawLookup['TR000616']!);

    json['coordinate_order'] = 'latitude_longitude';

    expect(() => TransportEdgeGeometry.fromJson(json), throwsFormatException);
  });

  test('28 - Reject invalid coordinate values', () {
    final json = Map<String, dynamic>.from(rawLookup['TR000616']!);

    json['coordinates'] = [
      [106.1, 100.0],
      [106.2, -6.1],
    ];

    expect(() => TransportEdgeGeometry.fromJson(json), throwsFormatException);
  });

  test('29 - Reject invalid geometry type', () {
    final json = Map<String, dynamic>.from(rawLookup['TR000616']!);

    json['geometry_type'] = 'Polygon';

    expect(() => TransportEdgeGeometry.fromJson(json), throwsFormatException);
  });

  test('30 - Reject negative distance', () {
    final json = Map<String, dynamic>.from(rawLookup['TR000616']!);

    json['candidate_distance_m'] = -1;

    expect(() => TransportEdgeGeometry.fromJson(json), throwsFormatException);
  });

  test('31 - Reject invalid Point rendering', () {
    final json = Map<String, dynamic>.from(rawLookup['TR000215']!);

    json['render_as_route'] = true;

    expect(() => TransportEdgeGeometry.fromJson(json), throwsFormatException);
  });

  test('32 - Reject degenerate LineString', () {
    final json = Map<String, dynamic>.from(rawLookup['TR000616']!);

    json['coordinates'] = [
      [106.1, -6.1],
      [106.1, -6.1],
    ];

    expect(() => TransportEdgeGeometry.fromJson(json), throwsFormatException);
  });
}
