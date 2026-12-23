import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/transport_heuristic.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository repository;
  late GreedyEngine greedy;
  late UcsEngine ucs;
  late TransportHeuristic heuristic;

  setUpAll(() async {
    repository = await GraphRepository.load();

    greedy = GreedyEngine(repository);
    ucs = UcsEngine(repository);
    heuristic = TransportHeuristic(repository);
  });

  test('01 - Haversine identical coordinates', () {
    expect(
      TransportHeuristic.haversine(-6.12, 106.15, -6.12, 106.15),
      closeTo(0, 0.000001),
    );
  });

  test('02 - Haversine known distance', () {
    final distance = TransportHeuristic.haversine(0, 0, 0, 1);

    expect(distance, closeTo(111.19508, 0.0001));
  });

  test('03 - Goal heuristic equals zero', () {
    for (final objective in OptimizationObjective.values) {
      expect(heuristic.estimate('DEST_N043', 'DEST_N043', objective), 0);
    }
  });

  test('04 - Time heuristic consistency', () {
    final distance = heuristic.estimate(
      'ORIGIN_N065',
      'DEST_N043',
      OptimizationObjective.distance,
    );

    final duration = heuristic.estimate(
      'ORIGIN_N065',
      'DEST_N043',
      OptimizationObjective.time,
    );

    expect(duration, closeTo(distance / 40 * 60, 0.000001));
  });

  test('05 - Fare heuristic by node type', () {
    for (final node in repository.nodes.values) {
      final value = heuristic.estimate(
        node.id,
        'DEST_N043',
        OptimizationObjective.fare,
      );

      final expected =
          node.id == 'DEST_N043' || node.isOnboard || node.isAlighting
          ? 0.0
          : 5000.0;

      expect(value, expected, reason: node.id);
    }
  });

  for (final objective in OptimizationObjective.values) {
    test('Greedy reference OD - ${objective.name}', () {
      final result = greedy.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: objective,
      );

      final reference = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: objective,
      );

      debugPrint(const JsonEncoder.withIndent('  ').convert(result.toJson()));

      expect(result.found, isTrue);
      expect(reference.found, isTrue);

      expect(result.path.first, 'ORIGIN_N065');
      expect(result.path.last, 'DEST_N043');

      expect(result.edges.length, result.path.length - 1);

      expect(result.path.toSet().length, result.path.length);

      expect(result.expandedNodes, greaterThan(0));

      for (var i = 0; i < result.edges.length; i++) {
        expect(result.edges[i].sourceNodeId, result.path[i]);

        expect(result.edges[i].targetNodeId, result.path[i + 1]);
      }

      final calculatedCost = result.edges.fold<double>(
        0,
        (total, edge) => total + edge.cost(objective),
      );

      expect(result.totalCost, closeTo(calculatedCost, 0.000001));

      expect(
        result.totalCost + 0.000001,
        greaterThanOrEqualTo(reference.totalCost),
      );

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

  test('09 - Reference journey metrics', () {
    final result = greedy.search(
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

  test('10 - Unknown location handling', () {
    final result = greedy.search(originId: 'INVALID', destinationId: 'N043');

    expect(result.found, isFalse);
    expect(result.failureReason, 'LOCATION_NOT_FOUND');
  });

  test('11 - Same origin and destination', () {
    final result = greedy.search(originId: 'N065', destinationId: 'N065');

    expect(result.found, isFalse);

    expect(result.failureReason, 'SAME_ORIGIN_DESTINATION');
  });

  test('12 - Uncovered location handling', () {
    final uncovered = repository.uncoveredLocations.first;
    final covered = repository.coveredLocations.first;

    final result = greedy.search(
      originId: uncovered.id,
      destinationId: covered.id,
    );

    expect(result.found, isFalse);
    expect(result.failureReason, 'LOCATION_NOT_COVERED');
  });

  test('13 - Original graph remains unchanged', () {
    final edgeIds = repository.edges.keys.toList();
    final nodeIds = repository.nodes.keys.toList();

    for (final objective in OptimizationObjective.values) {
      greedy.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: objective,
      );
    }

    expect(repository.edges.keys.toList(), edgeIds);
    expect(repository.nodes.keys.toList(), nodeIds);
    expect(repository.edges.length, 4408);
    expect(repository.nodes.length, 912);
  });

  test('14 - Compare UCS and Greedy reference results', () {
    debugPrint('\n=== UCS VS GREEDY ===');

    for (final objective in OptimizationObjective.values) {
      final a = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: objective,
      );

      final b = greedy.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: objective,
      );

      expect(a.found, isTrue);
      expect(b.found, isTrue);

      final gap = a.totalCost == 0
          ? 0.0
          : (b.totalCost - a.totalCost) / a.totalCost * 100;

      debugPrint('\nObjective: ${objective.name}');

      debugPrint('UCS cost: ${a.totalCost.toStringAsFixed(4)}');

      debugPrint('Greedy cost: ${b.totalCost.toStringAsFixed(4)}');

      debugPrint('UCS expanded: ${a.expandedNodes}');

      debugPrint('Greedy expanded: ${b.expandedNodes}');

      debugPrint('UCS runtime: ${a.executionTimeMs.toStringAsFixed(4)} ms');

      debugPrint('Greedy runtime: ${b.executionTimeMs.toStringAsFixed(4)} ms');

      debugPrint('Optimality gap: ${gap.toStringAsFixed(4)}%');

      expect(gap, closeTo(0, 0.01));
    }
  });
}
