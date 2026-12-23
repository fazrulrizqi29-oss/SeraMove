import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/models/transport_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TransportConfig legacyConfig;
  late TransportConfig newConfig;

  Future<TransportConfig> loadConfig(String directory) async {
    final raw = await rootBundle.loadString('$directory/transport_config.json');

    final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);

    return TransportConfig.fromJson(data);
  }

  setUpAll(() async {
    legacyConfig = await loadConfig('assets/data');

    newConfig = await loadConfig('assets/data_v1_1_0');
  });

  test('01 - Legacy dataset version remains 1.0.0', () {
    expect(legacyConfig.datasetVersion, '1.0.0');
  });

  test('02 - Legacy geometry configuration remains disabled', () {
    expect(legacyConfig.geometryEnabled, isFalse);
    expect(legacyConfig.isStateExpanded, isFalse);
    expect(legacyConfig.usesNetworkWalkingWeights, isFalse);
  });

  test('03 - Legacy walking distance factor remains 1.3', () {
    expect(legacyConfig.walkingDistanceFactor, closeTo(1.3, 1e-9));
  });

  test('04 - New dataset version is 1.1.0', () {
    expect(newConfig.datasetVersion, '1.1.0');
  });

  test('05 - State-expanded graph configuration is enabled', () {
    expect(newConfig.graphStructure, 'state_expanded');
    expect(newConfig.isStateExpanded, isTrue);
  });

  test('06 - Geometry configuration is enabled', () {
    expect(newConfig.geometryEnabled, isTrue);
  });

  test('07 - Geometry asset is correctly registered', () async {
    expect(newConfig.geometryAsset, 'transport_edge_geometries.json');

    final geometry = await rootBundle.loadString(
      'assets/data_v1_1_0/${newConfig.geometryAsset}',
    );

    expect(geometry.isNotEmpty, isTrue);
  });

  test('08 - Geometry reference field is geometry_edge_id', () {
    expect(newConfig.geometryReferenceField, 'geometry_edge_id');
  });

  test('09 - Geometry uses longitude latitude order', () {
    expect(newConfig.geometryCoordinateOrder, 'longitude_latitude');

    expect(newConfig.usesLongitudeLatitude, isTrue);
  });

  test('10 - Walking weights use OSMnx network distances', () {
    expect(
      newConfig.walkingWeightModel,
      'network_distance_with_snap_connectors',
    );

    expect(newConfig.usesNetworkWalkingWeights, isTrue);

    expect(newConfig.walkingDistanceFactor, closeTo(1.0, 1e-9));
  });

  test('11 - Walking speed remains 4 km per hour', () {
    expect(newConfig.walkingSpeedKmh, 4.0);
    expect(legacyConfig.walkingSpeedKmh, 4.0);
  });

  test('12 - At least one ride is required before alighting', () {
    expect(newConfig.minimumRideEdgesPerBoarding, 1);
    expect(newConfig.requiresRideBeforeAlighting, isTrue);
    expect(legacyConfig.requiresRideBeforeAlighting, isFalse);
  });

  test('13 - Traffic uses expanded edge references', () {
    expect(newConfig.trafficEdgeReference, 'affected_state_edge_ids');

    expect(newConfig.usesStateEdgeTrafficReferences, isTrue);

    expect(legacyConfig.usesStateEdgeTrafficReferences, isFalse);
  });

  test('14 - Fare and activity settings remain compatible', () {
    expect(newConfig.fareGeneralIdr, 5000);
    expect(newConfig.fareStudentIdr, 3500);

    expect(newConfig.boardingTimeMinutes, 3.0);
    expect(newConfig.alightingTimeMinutes, 0.5);

    expect(newConfig.fareGeneralIdr, legacyConfig.fareGeneralIdr);

    expect(newConfig.fareStudentIdr, legacyConfig.fareStudentIdr);
  });

  test('15 - Alternative recommendation limits are preserved', () {
    expect(newConfig.maxAlternatives, 3);
    expect(newConfig.maxYenCandidates, 300);
    expect(newConfig.maxPrimaryRecommendations, 3);

    expect(legacyConfig.maxAlternatives, 3);
    expect(legacyConfig.maxYenCandidates, 300);
  });
}
