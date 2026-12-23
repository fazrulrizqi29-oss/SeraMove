import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/min_priority_queue.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository repository;
  late UcsEngine engine;

  setUpAll(() async {
    repository = await GraphRepository.load();
    engine = UcsEngine(repository);
  });

  test('01 - Priority queue ordering', () {
    final queue = MinPriorityQueue<String>();

    queue.add('A', 5);
    queue.add('B', 1);
    queue.add('C', 3);
    queue.add('D', 0);

    expect(queue.removeMin().value, 'D');
    expect(queue.removeMin().value, 'B');
    expect(queue.removeMin().value, 'C');
    expect(queue.removeMin().value, 'A');
    expect(queue.isEmpty, isTrue);
  });

  test('02 - Priority queue stable tie breaking', () {
    final queue = MinPriorityQueue<String>();

    queue.add('A', 2);
    queue.add('B', 2);
    queue.add('C', 2);

    expect(queue.removeMin().value, 'A');
    expect(queue.removeMin().value, 'B');
    expect(queue.removeMin().value, 'C');
  });

  for (final objective in OptimizationObjective.values) {
    test('UCS reference OD - ${objective.name}', () {
      final result = engine.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: objective,
      );

      debugPrint(const JsonEncoder.withIndent('  ').convert(result.toJson()));

      expect(result.found, isTrue);
      expect(result.path.first, 'ORIGIN_N065');
      expect(result.path.last, 'DEST_N043');
      expect(result.expandedNodes, greaterThan(0));
      expect(result.rideEdgeCount, greaterThan(0));

      expect(result.edges.length, result.path.length - 1);

      for (var i = 0; i < result.edges.length; i++) {
        expect(result.edges[i].sourceNodeId, result.path[i]);

        expect(result.edges[i].targetNodeId, result.path[i + 1]);
      }

      final calculatedCost = result.edges.fold<double>(
        0,
        (total, edge) => total + edge.cost(objective),
      );

      expect(result.totalCost, closeTo(calculatedCost, 0.000001));

      switch (objective) {
        case OptimizationObjective.distance:
          expect(result.totalCost, closeTo(2.7493, 0.0001));
          break;

        case OptimizationObjective.time:
          expect(result.totalCost, closeTo(11.4894, 0.0001));
          break;

        case OptimizationObjective.fare:
          expect(result.totalCost, 5000);
          break;
      }
    });
  }

  test('06 - Reference journey metrics', () {
    final result = engine.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    expect(result.found, isTrue);
    expect(result.routeIds, ['03']);
    expect(result.distanceKm, closeTo(2.7493, 0.0001));
    expect(result.timeMinutes, closeTo(11.4894, 0.0001));
    expect(result.fareGeneralIdr, 5000);
    expect(result.fareStudentIdr, 3500);
    expect(result.walkingDistanceKm, closeTo(0.2547, 0.0001));
    expect(result.boardingCount, 1);
    expect(result.transferCount, 0);
    expect(result.rideEdgeCount, 2);
  });

  test('07 - Unknown location handling', () {
    final result = engine.search(originId: 'INVALID', destinationId: 'N043');

    expect(result.found, isFalse);
    expect(result.failureReason, 'LOCATION_NOT_FOUND');
  });

  test('08 - Same origin and destination', () {
    final result = engine.search(originId: 'N065', destinationId: 'N065');

    expect(result.found, isFalse);

    expect(result.failureReason, 'SAME_ORIGIN_DESTINATION');
  });

  test('09 - Uncovered location handling', () {
    final uncovered = repository.uncoveredLocations.first;
    final covered = repository.coveredLocations.first;

    final result = engine.search(
      originId: uncovered.id,
      destinationId: covered.id,
    );

    expect(result.found, isFalse);
    expect(result.failureReason, 'LOCATION_NOT_COVERED');
  });

  test('10 - Search does not modify original graph', () {
    final nodeCount = repository.nodes.length;
    final edgeCount = repository.edges.length;

    for (final objective in OptimizationObjective.values) {
      engine.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: objective,
      );
    }

    expect(repository.nodes.length, nodeCount);
    expect(repository.edges.length, edgeCount);
    expect(nodeCount, 912);
    expect(edgeCount, 4408);
  });
}
