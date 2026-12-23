import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late GraphRepository legacy;
  late UcsEngine ucs;
  late GreedyEngine greedy;

  final results = <Map<String, dynamic>>[];

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_1_0');

    legacy = await GraphRepository.load();

    ucs = UcsEngine(graph);
    greedy = GreedyEngine(graph);
  });

  // Independent shortest path reference.
  // Uses linear minimum selection rather than the UCS heap.

  double referenceCost(
    String originId,
    String destinationId,
    OptimizationObjective objective,
  ) {
    final origin = graph.locations[originId]!;
    final destination = graph.locations[destinationId]!;

    final distances = <String, double>{origin.originNodeId: 0};

    final settled = <String>{};

    while (true) {
      String? current;
      var best = double.infinity;

      for (final entry in distances.entries) {
        if (!settled.contains(entry.key) && entry.value < best) {
          current = entry.key;
          best = entry.value;
        }
      }

      if (current == null) {
        return double.infinity;
      }

      if (current == destination.destinationNodeId) {
        return best;
      }

      settled.add(current);

      for (final edge in graph.outgoingEdges(current)) {
        if (settled.contains(edge.targetNodeId)) {
          continue;
        }

        final candidate = best + edge.cost(objective);

        if (candidate < (distances[edge.targetNodeId] ?? double.infinity)) {
          distances[edge.targetNodeId] = candidate;
        }
      }
    }
  }

  // Validate actual passenger journey.

  void validateJourney(RouteResult route) {
    expect(route.found, isTrue);
    expect(route.edges, isNotEmpty);

    final origin = graph.locations[route.originId]!;
    final destination = graph.locations[route.destinationId]!;

    expect(route.edges.first.sourceNodeId, origin.originNodeId);

    expect(route.edges.last.targetNodeId, destination.destinationNodeId);

    var onboard = false;
    var ridesSinceBoarding = 0;
    var boardings = 0;
    var alightings = 0;

    String? activeRoute;
    String? activeDirection;

    for (var i = 0; i < route.edges.length; i++) {
      final edge = route.edges[i];

      if (i > 0) {
        expect(route.edges[i - 1].targetNodeId, edge.sourceNodeId);
      }

      expect(graph.edges.containsKey(edge.id), isTrue);

      if (edge.isBoarding) {
        expect(onboard, isFalse);
        expect(edge.isBoardNew, isTrue);

        onboard = true;
        ridesSinceBoarding = 0;
        boardings++;

        activeRoute = edge.routeId;
        activeDirection = edge.direction;
      } else if (edge.isRide) {
        expect(onboard, isTrue);

        expect(edge.routeId, activeRoute);
        expect(edge.direction, activeDirection);

        if (ridesSinceBoarding == 0) {
          expect(edge.isFirstRide, isTrue);
        } else {
          expect(edge.isContinueRide, isTrue);
        }

        ridesSinceBoarding++;
      } else if (edge.isAlighting) {
        expect(onboard, isTrue);

        expect(ridesSinceBoarding, greaterThanOrEqualTo(1));

        expect(edge.isAlightAfterRide, isTrue);
        expect(edge.routeId, activeRoute);
        expect(edge.direction, activeDirection);

        onboard = false;
        ridesSinceBoarding = 0;
        alightings++;

        activeRoute = null;
        activeDirection = null;
      } else {
        expect(onboard, isFalse);
      }
    }

    expect(onboard, isFalse);
    expect(boardings, greaterThan(0));
    expect(boardings, alightings);
    expect(route.boardingCount, boardings);
    expect(route.transferCount, boardings - 1);
    expect(route.rideEdgeCount, greaterThan(0));

    final actualCost = route.edges.fold<double>(
      0,
      (sum, edge) => sum + edge.cost(route.objective),
    );

    expect(route.totalCost, closeTo(actualCost, 1e-8));
  }

  // ========================================================
  // A - GRAPH STRUCTURE
  // ========================================================

  test('A01 - Expanded graph dimensions', () {
    expect(graph.nodes.length, 1168);
    expect(graph.edges.length, 4634);
    expect(graph.isStateExpanded, isTrue);
  });

  test('A02 - Newly boarded states', () {
    expect(graph.nodes.values.where((node) => node.isNewlyBoarded).length, 256);
  });

  test('A03 - Ridden states', () {
    expect(graph.nodes.values.where((node) => node.isRidden).length, 256);
  });

  test('A04 - Boarding enters newly boarded state', () {
    var checked = 0;

    for (final edge in graph.edges.values) {
      if (!edge.isBoarding) continue;

      expect(edge.isBoardNew, isTrue);

      expect(graph.nodes[edge.sourceNodeId]!.isWaiting, isTrue);

      expect(graph.nodes[edge.targetNodeId]!.isNewlyBoarded, isTrue);

      checked++;
    }

    expect(checked, 256);
  });

  test('A05 - Newly boarded states cannot alight', () {
    for (final node in graph.nodes.values) {
      if (!node.isNewlyBoarded) continue;

      for (final edge in graph.outgoingEdges(node.id)) {
        expect(edge.isAlighting, isFalse);
        expect(edge.isFirstRide, isTrue);
      }
    }
  });

  test('A06 - First ride changes passenger state', () {
    var checked = 0;

    for (final edge in graph.edges.values) {
      if (!edge.isFirstRide) continue;

      expect(graph.nodes[edge.sourceNodeId]!.isNewlyBoarded, isTrue);

      expect(graph.nodes[edge.targetNodeId]!.isRidden, isTrue);

      checked++;
    }

    expect(checked, 234);
  });

  test('A07 - Continued ride preserves ridden state', () {
    var checked = 0;

    for (final edge in graph.edges.values) {
      if (!edge.isContinueRide) continue;

      expect(graph.nodes[edge.sourceNodeId]!.isRidden, isTrue);

      expect(graph.nodes[edge.targetNodeId]!.isRidden, isTrue);

      checked++;
    }

    expect(checked, 234);
  });

  test('A08 - Alighting requires ridden state', () {
    var checked = 0;

    for (final edge in graph.edges.values) {
      if (!edge.isAlighting) continue;

      expect(edge.isAlightAfterRide, isTrue);

      expect(graph.nodes[edge.sourceNodeId]!.isRidden, isTrue);

      expect(graph.nodes[edge.targetNodeId]!.isAlighting, isTrue);

      checked++;
    }

    expect(checked, 256);
  });

  test('A09 - Terminal newly boarded dead ends', () {
    final deadEnds = graph.nodes.values.where(
      (node) => node.isNewlyBoarded && graph.outgoingEdges(node.id).isEmpty,
    );

    expect(deadEnds.length, 22);
  });

  test('A10 - All graph weights valid', () {
    for (final edge in graph.edges.values) {
      for (final objective in OptimizationObjective.values) {
        final cost = edge.cost(objective);

        expect(cost.isFinite, isTrue);
        expect(cost, greaterThanOrEqualTo(0));
      }
    }
  });

  // ========================================================
  // B - ALGORITHM VALIDATION
  // ========================================================

  const pairs = [
    ('REFERENCE', 'N065', 'N043'),
    ('COMPLEX', 'N066', 'N010'),
    ('REVERSE', 'N043', 'N065'),
    ('UNCOVERED', 'N031', 'N026'),
  ];

  for (final pair in pairs) {
    for (final objective in OptimizationObjective.values) {
      test('B - UCS ${pair.$1} ${objective.name}', () {
        final result = ucs.search(
          originId: pair.$2,
          destinationId: pair.$3,
          objective: objective,
        );

        final optimal = referenceCost(pair.$2, pair.$3, objective);

        expect(result.found, optimal.isFinite);

        if (result.found) {
          validateJourney(result);

          expect(result.totalCost, closeTo(optimal, 1e-6));
        } else {
          expect(result.edges, isEmpty);
        }

        results.add({
          'algorithm': 'UCS',
          'pair': pair.$1,
          'origin_id': pair.$2,
          'destination_id': pair.$3,
          'objective': objective.name,
          'found': result.found,
          'valid_journey': result.found ? true : null,
          'cost': result.found ? result.totalCost : null,
          'reference_cost': optimal.isFinite ? optimal : null,
          'optimal': result.found ? true : null,
          'routes': result.routeIds,
        });
      });

      test('B - Greedy ${pair.$1} ${objective.name}', () {
        final result = greedy.search(
          originId: pair.$2,
          destinationId: pair.$3,
          objective: objective,
        );

        final optimal = referenceCost(pair.$2, pair.$3, objective);

        expect(result.found, optimal.isFinite);

        if (result.found) {
          validateJourney(result);

          expect(result.totalCost, greaterThanOrEqualTo(optimal - 1e-6));
        } else {
          expect(result.edges, isEmpty);
        }

        results.add({
          'algorithm': 'Greedy',
          'pair': pair.$1,
          'origin_id': pair.$2,
          'destination_id': pair.$3,
          'objective': objective.name,
          'found': result.found,
          'valid_journey': result.found ? true : null,
          'cost': result.found ? result.totalCost : null,
          'reference_cost': optimal.isFinite ? optimal : null,
          'optimal': result.found
              ? (result.totalCost - optimal).abs() < 1e-6
              : null,
          'routes': result.routeIds,
        });
      });
    }
  }

  // ========================================================
  // C - REFERENCE AND REGRESSION
  // ========================================================

  test('C01 - Reference route matches Colab', () {
    final result = ucs.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    validateJourney(result);

    expect(result.routeIds, ['03']);
    expect(result.distanceKm, closeTo(3.101123, 1e-6));
    expect(result.timeMinutes, closeTo(16.766898, 1e-6));
    expect(result.fareGeneralIdr, 5000);
    expect(result.fareStudentIdr, 3500);
  });

  test('C02 - Complex distance route matches Colab', () {
    final result = ucs.search(
      originId: 'N066',
      destinationId: 'N010',
      objective: OptimizationObjective.distance,
    );

    validateJourney(result);

    expect(result.distanceKm, closeTo(8.929051, 1e-6));
  });

  test('C03 - Complex time route matches Colab', () {
    final result = ucs.search(
      originId: 'N066',
      destinationId: 'N010',
      objective: OptimizationObjective.time,
    );

    validateJourney(result);

    expect(result.timeMinutes, closeTo(29.277452, 1e-6));

    expect(result.fareGeneralIdr, 15000);
    expect(result.transferCount, 2);
  });

  test('C04 - Legacy compatibility preserved', () {
    final result = UcsEngine(legacy).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    expect(legacy.datasetVersion, '1.0.0');
    expect(result.found, isTrue);
    expect(result.distanceKm, closeTo(2.749293, 1e-6));
    expect(result.timeMinutes, closeTo(11.489446, 1e-6));
  });

  test('C05 - Same origin destination rejected', () {
    for (final result in [
      ucs.search(originId: 'N065', destinationId: 'N065'),
      greedy.search(originId: 'N065', destinationId: 'N065'),
    ]) {
      expect(result.found, isFalse);
      expect(result.edges, isEmpty);
    }
  });

  test('C06 - Repository remains unchanged', () {
    expect(graph.nodes.length, 1168);
    expect(graph.edges.length, 4634);
    expect(legacy.nodes.length, 912);
    expect(legacy.edges.length, 4408);
  });

  // ========================================================
  // EXPORT RESEARCH RESULTS
  // ========================================================

  tearDownAll(() {
    final found = results.where((row) => row['found'] == true).toList();

    final ucsFound = found.where((row) => row['algorithm'] == 'UCS').toList();

    final greedyFound = found
        .where((row) => row['algorithm'] == 'Greedy')
        .toList();

    final summary = {
      'stage': 'Flutter 13E',
      'dataset_version': graph.datasetVersion,
      'executed_algorithm_cases': results.length,
      'reachable_cases': found.length,
      'unreachable_cases': results.length - found.length,
      'valid_journeys': found
          .where((row) => row['valid_journey'] == true)
          .length,
      'ucs_reachable': ucsFound.length,
      'ucs_optimal': ucsFound.where((row) => row['optimal'] == true).length,
      'greedy_reachable': greedyFound.length,
      'greedy_optimal': greedyFound
          .where((row) => row['optimal'] == true)
          .length,
      'results': results,
    };

    final directory = Directory('research_output/state_expanded_v1_1_0');

    directory.createSync(recursive: true);

    File('${directory.path}/state_algorithm_validation.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(summary));
  });
}
