import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository legacy;
  late GraphRepository current;

  setUpAll(() async {
    legacy = await GraphRepository.load();

    current = await GraphRepository.load(assetDirectory: 'assets/data_v1_1_0');
  });

  test('01 - Default repository remains v1.0.0', () {
    expect(legacy.datasetVersion, '1.0.0');
    expect(legacy.assetDirectory, 'assets/data');
    expect(legacy.isStateExpanded, isFalse);
    expect(legacy.supportsGeometry, isFalse);
  });

  test('02 - Legacy graph counts remain unchanged', () {
    expect(legacy.locations.length, 72);
    expect(legacy.nodes.length, 912);
    expect(legacy.edges.length, 4408);
    expect(legacy.coveredLocations.length, 56);
  });

  test('03 - Repository loads dataset v1.1.0', () {
    expect(current.datasetVersion, '1.1.0');
    expect(current.assetDirectory, 'assets/data_v1_1_0');
    expect(current.isStateExpanded, isTrue);
    expect(current.supportsGeometry, isTrue);
  });

  test('04 - Dataset v1.1.0 graph counts are correct', () {
    expect(current.locations.length, 72);
    expect(current.nodes.length, 1168);
    expect(current.edges.length, 4634);
  });

  test('05 - Dataset v1.1.0 location coverage is correct', () {
    expect(current.coveredLocations.length, 55);
    expect(current.uncoveredLocations.length, 17);
  });

  test('06 - Both repositories retain 11 routes', () {
    expect(legacy.routeIds.length, 11);
    expect(current.routeIds.length, 11);
  });

  test('07 - All origin and destination references exist', () {
    for (final location in current.locations.values) {
      final origin = current.nodes[location.originNodeId];
      final destination = current.nodes[location.destinationNodeId];

      expect(origin, isNotNull);
      expect(destination, isNotNull);

      expect(origin!.isOrigin, isTrue);
      expect(destination!.isDestination, isTrue);
    }
  });

  test('08 - All edge endpoints exist', () {
    for (final edge in current.edges.values) {
      expect(current.nodes.containsKey(edge.sourceNodeId), isTrue);

      expect(current.nodes.containsKey(edge.targetNodeId), isTrue);
    }
  });

  test('09 - Outgoing adjacency contains every edge exactly once', () {
    final ids = <String>{};
    var count = 0;

    for (final node in current.nodes.values) {
      for (final edge in current.outgoingEdges(node.id)) {
        expect(edge.sourceNodeId, node.id);
        expect(ids.add(edge.id), isTrue);
        count++;
      }
    }

    expect(count, 4634);
    expect(ids.length, 4634);
  });

  test('10 - Incoming adjacency contains every edge exactly once', () {
    final ids = <String>{};
    var count = 0;

    for (final node in current.nodes.values) {
      for (final edge in current.incomingEdges(node.id)) {
        expect(edge.targetNodeId, node.id);
        expect(ids.add(edge.id), isTrue);
        count++;
      }
    }

    expect(count, 4634);
    expect(ids.length, 4634);
  });

  test('11 - Expanded node distribution is correct', () {
    expect(current.nodes.values.where((n) => n.isNewlyBoarded).length, 256);

    expect(current.nodes.values.where((n) => n.isRidden).length, 256);
  });

  test('12 - Expanded edge distribution is correct', () {
    expect(current.edges.values.where((e) => e.isFirstRide).length, 234);

    expect(current.edges.values.where((e) => e.isContinueRide).length, 234);
  });

  test('13 - Newly boarded nodes cannot alight directly', () {
    for (final node in current.nodes.values) {
      if (!node.isNewlyBoarded) continue;

      for (final edge in current.outgoingEdges(node.id)) {
        expect(edge.isAlighting, isFalse);
        expect(edge.isFirstRide, isTrue);
      }
    }
  });

  test('14 - All optimization weights are valid', () {
    var checked = 0;

    for (final edge in current.edges.values) {
      for (final objective in OptimizationObjective.values) {
        final cost = edge.cost(objective);

        expect(cost.isFinite, isTrue);
        expect(cost, greaterThanOrEqualTo(0));

        checked++;
      }
    }

    expect(checked, 13902);
  });

  test('15 - All geometry references are retained', () {
    final references = <String>{};

    for (final edge in current.edges.values) {
      expect(edge.hasGeometryReference, isTrue);
      references.add(edge.geometryReferenceId);
    }

    expect(references.length, 4400);
  });

  test('16 - Both versions retain six traffic scenarios', () {
    expect(legacy.trafficScenarios.length, 6);
    expect(current.trafficScenarios.length, 6);
  });

  test('17 - Closure references four expanded ride edges', () {
    final closure = current.trafficScenarios['S05']!;

    expect(closure.closed, isTrue);
    expect(closure.effectiveAffectedEdgeIds.length, 4);

    for (final id in closure.effectiveAffectedEdgeIds) {
      expect(current.edges[id], isNotNull);
      expect(current.edges[id]!.isRide, isTrue);
    }
  });

  test('18 - Metadata version matches configuration', () {
    expect(current.metadata['dataset_version'], current.datasetVersion);

    expect(current.metadata['reachable_pairs'], 2970);
    expect(current.metadata['total_covered_pairs'], 2970);
  });

  test('19 - Polda Banten coverage differs by dataset version', () {
    expect(legacy.locations['N026']!.transportCovered, isTrue);

    expect(current.locations['N026']!.transportCovered, isFalse);
  });

  test('20 - All 2970 covered OD pairs are reachable', () {
    final covered = current.coveredLocations.toList();

    var reachablePairs = 0;

    for (final origin in covered) {
      final visited = <String>{origin.originNodeId};
      final queue = <String>[origin.originNodeId];

      var index = 0;

      while (index < queue.length) {
        final nodeId = queue[index++];

        for (final edge in current.outgoingEdges(nodeId)) {
          if (visited.add(edge.targetNodeId)) {
            queue.add(edge.targetNodeId);
          }
        }
      }

      for (final destination in covered) {
        if (origin.id == destination.id) continue;

        expect(
          visited.contains(destination.destinationNodeId),
          isTrue,
          reason: '${origin.id} -> ${destination.id}',
        );

        reachablePairs++;
      }
    }

    expect(reachablePairs, 2970);
  });

  test('21 - Explicit legacy directory remains supported', () async {
    final repository = await GraphRepository.load(
      assetDirectory: 'assets/data',
    );

    expect(repository.datasetVersion, '1.0.0');
    expect(repository.edges.length, 4408);
  });

  test('22 - Trailing slash is normalized', () async {
    final repository = await GraphRepository.load(
      assetDirectory: 'assets/data_v1_1_0/',
    );

    expect(repository.datasetVersion, '1.1.0');

    expect(repository.assetDirectory, 'assets/data_v1_1_0');
  });

  test('23 - Empty asset directory is rejected', () async {
    await expectLater(
      GraphRepository.load(assetDirectory: ''),
      throwsArgumentError,
    );
  });

  test('24 - Missing dataset directory fails explicitly', () async {
    await expectLater(
      GraphRepository.load(assetDirectory: 'assets/nonexistent_dataset'),
      throwsA(anything),
    );
  });

  test('25 - Both repository versions remain independent', () {
    expect(identical(legacy, current), isFalse);

    expect(legacy.edges.containsKey('FIRST_TR000616'), isFalse);

    expect(current.edges.containsKey('FIRST_TR000616'), isTrue);

    expect(legacy.nodes.length, 912);
    expect(current.nodes.length, 1168);
  });
}
