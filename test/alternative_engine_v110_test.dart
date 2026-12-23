import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/pareto_filter.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late RouteGeometryService geometry;
  late YenEngine yen;
  late UcsEngine ucs;
  late ParetoFilter pareto;

  final alternatives = <String, List<RouteResult>>{};
  final results = <Map<String, dynamic>>[];

  var recommendedCount = 0;
  var backupCount = 0;

  const scenarioIds = ['S00', 'S03', 'S04', 'S05'];

  const expectedRoutes = {
    'S00': ['03', '04,02', '04,01'],
    'S03': ['03', '04,02', '04,01'],
    'S04': ['03', '04,02', '04,01'],
    'S05': ['04,02', '04,01', '04,02,01'],
  };

  const expectedTimes = {
    'S00': [16.766898, 25.450301, 26.745740],
    'S03': [20.936293, 25.450301, 26.745740],
    'S04': [25.105689, 25.450301, 26.745740],
    'S05': [25.450301, 26.745740, 28.944763],
  };

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_1_0');

    geometry = await RouteGeometryService.load(graph);

    yen = YenEngine(graph);
    ucs = UcsEngine(graph);

    pareto = ParetoFilter();

    for (final id in scenarioIds) {
      alternatives[id] = yen.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenario: graph.trafficScenarios[id],
        maxAlternatives: 3,
        maxCandidates: 300,
      );
    }
  });

  void validateJourney(RouteResult route, String scenarioId) {
    expect(route.found, isTrue);
    expect(route.edges, isNotEmpty);

    final scenario = graph.trafficScenarios[scenarioId]!;

    var onboard = false;
    var rideCount = 0;
    var boardings = 0;

    String? activeRoute;
    String? activeDirection;

    for (var i = 0; i < route.edges.length; i++) {
      final edge = route.edges[i];
      final base = graph.edges[edge.id]!;

      if (i > 0) {
        expect(route.edges[i - 1].targetNodeId, edge.sourceNodeId);
      }

      expect(edge.geometryEdgeId, base.geometryEdgeId);

      expect(edge.stateTransition, base.stateTransition);

      if (scenario.closed) {
        expect(scenario.effectiveAffectedEdgeIds.contains(edge.id), isFalse);
      }

      if (edge.isBoarding) {
        expect(onboard, isFalse);
        expect(edge.isBoardNew, isTrue);

        onboard = true;
        rideCount = 0;
        boardings++;

        activeRoute = edge.routeId;
        activeDirection = edge.direction;
      } else if (edge.isRide) {
        expect(onboard, isTrue);
        expect(edge.routeId, activeRoute);
        expect(edge.direction, activeDirection);

        if (rideCount == 0) {
          expect(edge.isFirstRide, isTrue);
        } else {
          expect(edge.isContinueRide, isTrue);
        }

        rideCount++;
      } else if (edge.isAlighting) {
        expect(onboard, isTrue);
        expect(rideCount, greaterThan(0));
        expect(edge.isAlightAfterRide, isTrue);
        expect(edge.routeId, activeRoute);
        expect(edge.direction, activeDirection);

        onboard = false;
      } else {
        expect(onboard, isFalse);
      }

      final resolved = geometry.resolver!.geometryForEdge(edge);

      expect(resolved.edgeId, base.geometryReferenceId);
    }

    expect(onboard, isFalse);
    expect(boardings, greaterThan(0));
    expect(route.boardingCount, boardings);
    expect(route.transferCount, boardings - 1);

    expect(
      route.edges.first.sourceNodeId,
      graph.locations['N065']!.originNodeId,
    );

    expect(
      route.edges.last.targetNodeId,
      graph.locations['N043']!.destinationNodeId,
    );

    expect(route.path.toSet().length, route.path.length);

    expect(route.totalCost, closeTo(route.timeMinutes, 1e-8));

    expect(geometry.rideSegments(route), isNotEmpty);

    for (final segment in geometry.routeSegments(route)) {
      expect(segment.isNetworkGeometry, isTrue);
      expect(segment.isLegacyGeometry, isFalse);
    }

    for (final connector in geometry.connectorSegments(route)) {
      expect(connector.isConnector, isTrue);
      expect(connector.fieldVerified, isFalse);
    }
  }

  String signature(RouteResult route) {
    return route.edges
        .where((edge) => edge.isBoarding)
        .map((edge) => '${edge.routeId}:${edge.direction}')
        .join('|');
  }

  // Independent Pareto dominance check.

  bool dominates(RouteResult a, RouteResult b) {
    const epsilon = 1e-7;

    final av = <double>[
      a.distanceKm,
      a.timeMinutes,
      a.fareGeneralIdr.toDouble(),
      a.transferCount.toDouble(),
    ];

    final bv = <double>[
      b.distanceKm,
      b.timeMinutes,
      b.fareGeneralIdr.toDouble(),
      b.transferCount.toDouble(),
    ];

    var strictlyBetter = false;

    for (var i = 0; i < av.length; i++) {
      if (av[i] > bv[i] + epsilon) {
        return false;
      }

      if (av[i] < bv[i] - epsilon) {
        strictlyBetter = true;
      }
    }

    return strictlyBetter;
  }

  // ========================================================
  // 4 SCENARIOS x 6 TESTS = 24 TESTS
  // ========================================================

  for (final id in scenarioIds) {
    group('Scenario $id', () {
      test('01 - Three alternatives available', () {
        expect(alternatives[id]!.length, 3);
      });

      test('02 - Route sequence matches Colab', () {
        final routes = alternatives[id]!;

        expect(
          routes.map((route) => route.routeIds.join(',')).toList(),
          expectedRoutes[id],
        );
      });

      test('03 - Travel time matches Colab', () {
        final routes = alternatives[id]!;

        for (var i = 0; i < routes.length; i++) {
          expect(routes[i].timeMinutes, closeTo(expectedTimes[id]![i], 1e-6));
        }
      });

      test('04 - Valid and unique passenger journeys', () {
        final routes = alternatives[id]!;

        for (final route in routes) {
          validateJourney(route, id);
        }

        expect(routes.map(signature).toSet().length, routes.length);
      });

      test('05 - Rank one matches UCS optimum', () {
        final routes = alternatives[id]!;

        final optimal = ucs.search(
          originId: 'N065',
          destinationId: 'N043',
          objective: OptimizationObjective.time,
          scenario: graph.trafficScenarios[id],
        );

        expect(optimal.found, isTrue);

        expect(routes.first.totalCost, closeTo(optimal.totalCost, 1e-6));

        for (var i = 1; i < routes.length; i++) {
          expect(
            routes[i].totalCost,
            greaterThanOrEqualTo(routes[i - 1].totalCost - 1e-7),
          );
        }
      });

      test('06 - Pareto filtering and research export', () {
        final routes = alternatives[id]!;

        final filtered = pareto.filter(routes, maxRecommendations: 3);

        expect(filtered.recommended.length, 1);
        expect(filtered.backup.length, 2);

        expect(filtered.recommended.single, routes.first);

        for (final recommended in filtered.recommended) {
          expect(
            routes.any(
              (other) =>
                  !identical(other, recommended) &&
                  dominates(other, recommended),
            ),
            isFalse,
          );
        }

        for (final backup in filtered.backup) {
          expect(
            routes.any(
              (other) => !identical(other, backup) && dominates(other, backup),
            ),
            isTrue,
          );
        }

        recommendedCount += filtered.recommended.length;
        backupCount += filtered.backup.length;

        for (var i = 0; i < routes.length; i++) {
          final route = routes[i];

          results.add({
            'scenario_id': id,
            'rank': i + 1,
            'route_ids': route.routeIds,
            'route_signature': signature(route),
            'distance_km': route.distanceKm,
            'time_minutes': route.timeMinutes,
            'fare_general_idr': route.fareGeneralIdr,
            'fare_student_idr': route.fareStudentIdr,
            'transfers': route.transferCount,
            'valid_journey': true,
            'recommended': filtered.recommended.contains(route),
            'edge_ids': route.edges.map((edge) => edge.id).toList(),
          });
        }
      });
    });
  }

  tearDownAll(() {
    final directory = Directory('research_output/alternative_v1_1_0');

    directory.createSync(recursive: true);

    final summary = {
      'stage': 'Flutter 13G',
      'dataset_version': graph.datasetVersion,
      'scenarios': scenarioIds.length,
      'alternatives': results.length,
      'recommended': recommendedCount,
      'backup': backupCount,
      'results': results,
      'pareto_scope': 'generated_yen_candidates',
      'traffic_mode': 'simulation',
    };

    File('${directory.path}/alternative_validation.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(summary));
  });
}
