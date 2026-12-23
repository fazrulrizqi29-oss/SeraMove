import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository repository;
  late GraphRepository legacy;
  late Map<String, Map<String, dynamic>> geometries;

  setUpAll(() async {
    legacy = await GraphRepository.load();

    repository = await GraphRepository.load(
      assetDirectory: 'assets/data_v1_1_0',
    );

    final raw = await rootBundle.loadString(
      '${repository.assetDirectory}/${repository.config.geometryAsset}',
    );

    final records = (jsonDecode(raw) as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();

    geometries = {
      for (final record in records) record['edge_id'] as String: record,
    };

    expect(records.length, 4400);
    expect(geometries.length, 4400);
  });

  test('01 - Dataset and configuration consistency', () {
    expect(repository.datasetVersion, '1.1.0');
    expect(repository.config.isStateExpanded, isTrue);
    expect(repository.config.geometryEnabled, isTrue);
    expect(repository.config.walkingDistanceFactor, 1.0);

    expect(
      repository.metadata['dataset_version'],
      repository.config.datasetVersion,
    );
  });

  test('02 - Location references match graph nodes', () {
    for (final location in repository.locations.values) {
      expect(location.hasExplicitNodeReferences, isTrue);

      final origin = repository.nodes[location.originNodeId]!;
      final destination = repository.nodes[location.destinationNodeId]!;

      expect(origin.locationId, location.id);
      expect(destination.locationId, location.id);

      expect(origin.latitude, closeTo(location.latitude, 1e-6));
      expect(origin.longitude, closeTo(location.longitude, 1e-6));

      expect(destination.latitude, closeTo(location.latitude, 1e-6));

      expect(destination.longitude, closeTo(location.longitude, 1e-6));
    }
  });

  test('03 - Expanded nodes match their original nodes', () {
    var checked = 0;

    for (final node in repository.nodes.values) {
      if (!node.isNewlyBoarded) continue;

      final original = repository.nodes[node.baseNodeId];

      expect(original, isNotNull);
      expect(original!.isRidden, isTrue);

      expect(node.latitude, original.latitude);
      expect(node.longitude, original.longitude);
      expect(node.routeId, original.routeId);
      expect(node.direction, original.direction);

      checked++;
    }

    expect(checked, 256);
  });

  test('04 - All boarding transitions enter newly boarded state', () {
    var checked = 0;

    for (final edge in repository.edges.values) {
      if (!edge.isBoarding) continue;

      final source = repository.nodes[edge.sourceNodeId]!;
      final target = repository.nodes[edge.targetNodeId]!;

      expect(source.isWaiting, isTrue);
      expect(target.isNewlyBoarded, isTrue);
      expect(edge.isBoardNew, isTrue);

      checked++;
    }

    expect(checked, 256);
  });

  test('05 - First ride transitions enter ridden state', () {
    var checked = 0;

    for (final edge in repository.edges.values) {
      if (!edge.isFirstRide) continue;

      final source = repository.nodes[edge.sourceNodeId]!;
      final target = repository.nodes[edge.targetNodeId]!;

      expect(source.isNewlyBoarded, isTrue);
      expect(target.isRidden, isTrue);
      expect(edge.isRide, isTrue);

      checked++;
    }

    expect(checked, 234);
  });

  test('06 - Continue ride transitions remain in ridden state', () {
    var checked = 0;

    for (final edge in repository.edges.values) {
      if (!edge.isContinueRide) continue;

      final source = repository.nodes[edge.sourceNodeId]!;
      final target = repository.nodes[edge.targetNodeId]!;

      expect(source.isRidden, isTrue);
      expect(target.isRidden, isTrue);

      checked++;
    }

    expect(checked, 234);
  });

  test('07 - Alighting is only permitted after riding', () {
    var checked = 0;

    for (final edge in repository.edges.values) {
      if (!edge.isAlighting) continue;

      final source = repository.nodes[edge.sourceNodeId]!;
      final target = repository.nodes[edge.targetNodeId]!;

      expect(source.isRidden, isTrue);
      expect(target.isAlighting, isTrue);
      expect(edge.isAlightAfterRide, isTrue);

      checked++;
    }

    expect(checked, 256);
  });

  test('08 - Every expanded edge has an actual geometry record', () {
    var checked = 0;

    for (final edge in repository.edges.values) {
      expect(
        geometries.containsKey(edge.geometryReferenceId),
        isTrue,
        reason: edge.id,
      );

      checked++;
    }

    expect(checked, 4634);
  });

  test('09 - Geometry endpoints match original graph endpoints', () {
    for (final edge in repository.edges.values) {
      final geometry = geometries[edge.geometryReferenceId]!;

      final source = repository.nodes[edge.sourceNodeId]!;
      final target = repository.nodes[edge.targetNodeId]!;

      expect(geometry['source_node_id'], source.baseNodeId, reason: edge.id);

      expect(geometry['target_node_id'], target.baseNodeId, reason: edge.id);
    }
  });

  test('10 - Geometry coordinates have valid longitude latitude order', () {
    var checked = 0;

    for (final geometry in geometries.values) {
      expect(geometry['coordinate_order'], 'longitude_latitude');

      final coordinates = geometry['coordinates'] as List;

      expect(coordinates.isNotEmpty, isTrue);

      for (final coordinate in coordinates) {
        final point = coordinate as List;

        expect(point.length, 2);

        final longitude = (point[0] as num).toDouble();
        final latitude = (point[1] as num).toDouble();

        expect(longitude.isFinite, isTrue);
        expect(latitude.isFinite, isTrue);

        expect(longitude, inInclusiveRange(-180, 180));
        expect(latitude, inInclusiveRange(-90, 90));

        // Local coordinate range for Kota Serang.
        expect(longitude, inInclusiveRange(106, 107));
        expect(latitude, inInclusiveRange(-7, -6));

        checked++;
      }
    }

    expect(checked, greaterThan(0));
  });

  test('11 - Geometry types and rendering flags are consistent', () {
    var lines = 0;
    var points = 0;

    for (final geometry in geometries.values) {
      final type = geometry['geometry_type'];
      final coordinates = geometry['coordinates'] as List;

      if (type == 'LineString') {
        expect(coordinates.length, greaterThanOrEqualTo(2));
        lines++;
      } else if (type == 'Point') {
        expect(coordinates.length, 1);
        expect(geometry['render_as_route'], isFalse);
        points++;
      } else {
        fail('Unexpected geometry type: $type');
      }
    }

    expect(lines, 3085);
    expect(points, 1315);
  });

  test('12 - First and continue ride share geometry and weights', () {
    var checked = 0;

    for (final edge in repository.edges.values) {
      if (!edge.isFirstRide) continue;

      final original = repository.edges[edge.baseEdgeId]!;

      expect(original.isContinueRide, isTrue);

      expect(edge.geometryReferenceId, original.geometryReferenceId);

      expect(edge.costDistance, original.costDistance);
      expect(edge.costTime, original.costTime);
      expect(edge.costFare, original.costFare);

      checked++;
    }

    expect(checked, 234);
  });

  test('13 - Traffic mapping matches original edge references', () {
    for (final scenario in repository.trafficScenarios.values) {
      for (final id in scenario.effectiveAffectedEdgeIds) {
        final edge = repository.edges[id]!;

        expect(edge.isRide, isTrue);

        expect(
          scenario.affectedOriginalEdgeIds.contains(edge.baseEdgeId),
          isTrue,
        );

        expect(geometries.containsKey(edge.geometryReferenceId), isTrue);
      }
    }
  });

  test('14 - Reference route is connected and has expected costs', () {
    const ids = [
      'TR000993',
      'TR000215',
      'FIRST_TR000616',
      'TR000617',
      'TR000220',
      'TR000998',
    ];

    final edges = ids.map((id) => repository.edges[id]!).toList();

    expect(
      edges.first.sourceNodeId,
      repository.locations['N065']!.originNodeId,
    );

    expect(
      edges.last.targetNodeId,
      repository.locations['N043']!.destinationNodeId,
    );

    for (var i = 1; i < edges.length; i++) {
      expect(edges[i - 1].targetNodeId, edges[i].sourceNodeId);
    }

    final distance = edges.fold<double>(
      0,
      (sum, edge) => sum + edge.costDistance,
    );

    final time = edges.fold<double>(0, (sum, edge) => sum + edge.costTime);

    final fare = edges.fold<int>(0, (sum, edge) => sum + edge.fareGeneralIdr);

    expect(distance, closeTo(3.101123, 1e-6));
    expect(time, closeTo(16.766898, 1e-6));
    expect(fare, 5000);

    expect(edges.where((e) => e.isBoarding).length, 1);
    expect(edges.where((e) => e.isRide).length, 2);
    expect(edges.where((e) => e.isAlighting).length, 1);
  });

  test('15 - Legacy and new dataset remain independent', () {
    expect(legacy.datasetVersion, '1.0.0');
    expect(legacy.nodes.length, 912);
    expect(legacy.edges.length, 4408);

    expect(repository.datasetVersion, '1.1.0');
    expect(repository.nodes.length, 1168);
    expect(repository.edges.length, 4634);

    expect(legacy.config.geometryEnabled, isFalse);
    expect(repository.config.geometryEnabled, isTrue);
  });
}
