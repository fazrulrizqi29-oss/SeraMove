import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/traffic_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/dynamic_traffic_plan.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository trafficRepo;
  late YenEngine yen;
  late UcsEngine ucs;
  late GreedyEngine greedy;
  late TrafficEngine traffic;

  const allScenarios = ['S00', 'S01', 'S02', 'S03', 'S04', 'S05'];

  // Deterministic diverse OD pairs (including known references and closure cases)
  final sampleOds = <(String, String)>[
    ('N065', 'N043'), // reference OD (unreachable under S05)
    ('N002', 'N003'), // dynamic traffic fixture sample #1
    (
      'N076',
      'N075',
    ), // dynamic traffic fixture last row (unreachable under S05)
    ('N003', 'N002'),
    ('N002', 'N021'),
    ('N002', 'N047'),
    ('N003', 'N016'),
    ('N004', 'N007'),
    ('N006', 'N024'),
    ('N006', 'N042'),
    ('N007', 'N004'),
    ('N043', 'N065'),
  ];

  void assertValidAndAccurateRoute({
    required RouteResult route,
    required String originId,
    required String destinationId,
    required OptimizationObjective objective,
    required DynamicTrafficPlan plan,
  }) {
    final origin = graph.getLocation(originId)!;
    final destination = graph.getLocation(destinationId)!;

    expect(route.found, isTrue);
    expect(route.algorithm, 'Yen');
    expect(route.objective, objective);
    expect(route.originId, originId);
    expect(route.destinationId, destinationId);
    expect(route.edges, isNotEmpty);
    expect(route.path.length, route.edges.length + 1);
    expect(route.path.first, origin.originNodeId);
    expect(route.path.last, destination.destinationNodeId);

    // Simple path (no repeated node IDs)
    expect(
      route.path.toSet().length,
      route.path.length,
      reason: 'Path contains cycle for $originId->$destinationId',
    );

    // Strict state-expanded journey FSM + edge existence + closure check
    var onboard = false;
    var rideCount = 0;
    var boardings = 0;
    String? activeRoute;
    String? activeDirection;

    double expectedDistance = 0;
    double expectedTime = 0;
    int expectedFareGeneral = 0;
    int expectedFareStudent = 0;
    double expectedObjectiveCost = 0;

    for (var i = 0; i < route.edges.length; i++) {
      final edge = route.edges[i];
      final base = graph.getEdge(edge.id);
      expect(base, isNotNull, reason: 'Edge ${edge.id} missing from graph');
      expect(edge.sourceNodeId, route.path[i]);
      expect(edge.targetNodeId, route.path[i + 1]);

      if (i > 0) {
        expect(route.edges[i - 1].targetNodeId, edge.sourceNodeId);
      }

      // Closure violation check
      if (plan.isClosure) {
        expect(
          plan.closesEdge(edge.id),
          isFalse,
          reason:
              'Closure violation on edge ${edge.id} for '
              '$originId->$destinationId [${plan.scenario.id}]',
        );
      }

      final adjusted = traffic.adjustEdge(base!, trafficPlan: plan);
      expect(
        adjusted,
        isNotNull,
        reason: 'Edge ${edge.id} returned null from TrafficEngine.adjustEdge',
      );

      expectedDistance += adjusted!.distanceKm;
      expectedTime += adjusted.costTime;
      expectedFareGeneral += adjusted.fareGeneralIdr;
      expectedFareStudent += adjusted.fareStudentIdr;
      expectedObjectiveCost += adjusted.cost(objective);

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
    }

    expect(onboard, isFalse);
    expect(boardings, greaterThan(0));
    expect(YenEngine.validJourney(route.edges), isTrue);

    expect(route.distanceKm, closeTo(expectedDistance, 1e-6));
    expect(route.timeMinutes, closeTo(expectedTime, 1e-6));
    expect(route.fareGeneralIdr, expectedFareGeneral);
    expect(route.fareStudentIdr, expectedFareStudent);
    expect(route.boardingCount, boardings);
    expect(route.transferCount, boardings - 1);
    expect(route.totalCost, closeTo(expectedObjectiveCost, 1e-6));
  }

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
    trafficRepo = await DynamicTrafficRepository.load(graphRepository: graph);
    yen = YenEngine(graph);
    ucs = UcsEngine(graph);
    greedy = GreedyEngine(graph);
    traffic = TrafficEngine(graph);
  });

  test('01 - Dataset v1.2.0 scenario names and config verified', () {
    expect(graph.datasetVersion, '1.2.0');
    expect(graph.nodes.length, 1168);
    expect(graph.edges.length, 4634);
    expect(graph.config.maxAlternatives, 3);
    expect(graph.config.maxYenCandidates, 300);

    final scenarioKeys = {
      for (final entry in trafficRepo.scenarios.entries)
        entry.key: (
          entry.value.scenarioKey,
          entry.value.factor,
          entry.value.closed,
        ),
    };
    // ignore: avoid_print
    print('SCENARIOS v1.2.0: $scenarioKeys');
    expect(trafficRepo.scenarios['S00']!.scenarioKey, 'NORMAL');
    expect(trafficRepo.scenarios['S01']!.scenarioKey, 'LIGHT');
    expect(trafficRepo.scenarios['S02']!.scenarioKey, 'MEDIUM');
    expect(trafficRepo.scenarios['S03']!.scenarioKey, 'HEAVY');
    expect(trafficRepo.scenarios['S04']!.scenarioKey, 'SEVERE');
    expect(trafficRepo.scenarios['S05']!.scenarioKey, 'CLOSURE');
  });

  test('02 - Stratified internal validation across 6 scenarios x 3 objectives', () {
    var totalCases = 0;
    var reachableCases = 0;
    var unreachableCases = 0;
    var totalAlternatives = 0;
    var casesWithLessThanK = 0;
    var displayLabelCollisions = 0;
    final collisionExamples = <String>[];
    final countHistogram = <int, int>{};

    for (final (originId, destinationId) in sampleOds) {
      for (final objective in OptimizationObjective.values) {
        for (final scenarioId in allScenarios) {
          totalCases++;
          final plan = trafficRepo.createPlan(
            originId: originId,
            destinationId: destinationId,
            objective: objective,
            scenarioId: scenarioId,
          );

          final optimal = ucs.search(
            originId: originId,
            destinationId: destinationId,
            objective: objective,
            trafficPlan: plan,
          );

          final alternatives = yen.search(
            originId: originId,
            destinationId: destinationId,
            objective: objective,
            trafficPlan: plan,
            maxAlternatives: 5,
            maxCandidates: graph.config.maxYenCandidates,
          );

          countHistogram[alternatives.length] =
              (countHistogram[alternatives.length] ?? 0) + 1;

          if (!optimal.found) {
            unreachableCases++;
            expect(
              alternatives,
              isEmpty,
              reason:
                  'Yen found path when UCS returned unreachable: '
                  '$originId->$destinationId [$scenarioId/${objective.name}]',
            );
            continue;
          }

          reachableCases++;
          expect(
            alternatives,
            isNotEmpty,
            reason:
                'Yen returned empty when UCS found path: '
                '$originId->$destinationId [$scenarioId/${objective.name}]',
          );
          expect(alternatives.length, lessThanOrEqualTo(5));
          if (alternatives.length < 5) {
            casesWithLessThanK++;
          }

          totalAlternatives += alternatives.length;

          // Rank 1 matches UCS optimum
          expect(
            alternatives.first.totalCost,
            closeTo(optimal.totalCost, 1e-6),
            reason:
                'Rank 1 != UCS optimum for '
                '$originId->$destinationId [$scenarioId/${objective.name}]',
          );

          final seenPaths = <String>{};
          final seenSignatures = <String>{};
          final seenDisplayLabels = <String>{};
          var caseHasLabelCollision = false;

          for (var i = 0; i < alternatives.length; i++) {
            final route = alternatives[i];

            assertValidAndAccurateRoute(
              route: route,
              originId: originId,
              destinationId: destinationId,
              objective: objective,
              plan: plan,
            );

            // Exact node path uniqueness
            expect(seenPaths.add(route.path.join('|')), isTrue);
            // Route signature uniqueness (routeId:direction)
            expect(
              seenSignatures.add(YenEngine.routeSignature(route.edges)),
              isTrue,
            );

            // Track UI label ambiguity (routeIds without direction)
            final displayLabel = route.routeIds.join(' -> ');
            if (!seenDisplayLabels.add(displayLabel)) {
              caseHasLabelCollision = true;
              if (collisionExamples.length < 10) {
                collisionExamples.add(
                  '$originId->$destinationId [$scenarioId/${objective.name}] '
                  'label="$displayLabel" sig="${YenEngine.routeSignature(route.edges)}"',
                );
              }
            }

            // Non-decreasing cost ranking
            if (i > 0) {
              expect(
                route.totalCost,
                greaterThanOrEqualTo(alternatives[i - 1].totalCost - 1e-9),
                reason:
                    'Ranking violation at rank ${i + 1} for '
                    '$originId->$destinationId [$scenarioId/${objective.name}]',
              );
            }
          }

          if (caseHasLabelCollision) {
            displayLabelCollisions++;
          }
        }
      }
    }

    // ignore: avoid_print
    print(
      'INTERNAL VALIDATION (K=5): totalCases=$totalCases, '
      'reachable=$reachableCases, unreachable=$unreachableCases, '
      'totalAlternatives=$totalAlternatives, '
      'casesWithLessThanK=$casesWithLessThanK, '
      'histogram=$countHistogram, '
      'displayLabelCollisions=$displayLabelCollisions',
    );
    if (collisionExamples.isNotEmpty) {
      // ignore: avoid_print
      print('LABEL COLLISION EXAMPLES:\n${collisionExamples.join('\n')}');
    }
  });

  test('03 - K prefix monotonicity and K exceeding available routes', () {
    final ks = [1, 2, 3, 5, 8];
    final testCases = [
      ('N065', 'N043', OptimizationObjective.time, 'S00'),
      ('N065', 'N043', OptimizationObjective.time, 'S03'),
      ('N002', 'N003', OptimizationObjective.distance, 'S00'),
      ('N002', 'N003', OptimizationObjective.time, 'S05'),
    ];

    for (final (originId, destinationId, objective, scenarioId) in testCases) {
      final plan = trafficRepo.createPlan(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        scenarioId: scenarioId,
      );

      final maxRun = yen.search(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        trafficPlan: plan,
        maxAlternatives: 20,
        maxCandidates: graph.config.maxYenCandidates,
      );

      // ignore: avoid_print
      print(
        'K=20 CHECK $originId->$destinationId [$scenarioId/${objective.name}]: '
        'returned=${maxRun.length}',
      );

      for (final k in ks) {
        final run = yen.search(
          originId: originId,
          destinationId: destinationId,
          objective: objective,
          trafficPlan: plan,
          maxAlternatives: k,
          maxCandidates: graph.config.maxYenCandidates,
        );

        final expectedLen = k < maxRun.length ? k : maxRun.length;
        expect(run.length, expectedLen);

        for (var i = 0; i < run.length; i++) {
          expect(run[i].path, maxRun[i].path);
          expect(run[i].totalCost, closeTo(maxRun[i].totalCost, 1e-9));
        }
      }
    }
  });

  test(
    '04 - Edge cases: invalid, uncovered, same OD, zero K, unreachable S05',
    () {
      final uncovered = graph.uncoveredLocations.first.id;

      expect(yen.search(originId: 'INVALID', destinationId: 'N043'), isEmpty);
      expect(yen.search(originId: 'N065', destinationId: 'INVALID'), isEmpty);
      expect(yen.search(originId: 'N065', destinationId: 'N065'), isEmpty);
      expect(yen.search(originId: uncovered, destinationId: 'N043'), isEmpty);
      expect(yen.search(originId: 'N065', destinationId: uncovered), isEmpty);
      expect(
        yen.search(originId: 'N065', destinationId: 'N043', maxAlternatives: 0),
        isEmpty,
      );
      expect(
        yen.search(
          originId: 'N065',
          destinationId: 'N043',
          maxAlternatives: -3,
        ),
        isEmpty,
      );
      expect(
        yen.search(originId: 'N065', destinationId: 'N043', maxCandidates: 0),
        isEmpty,
      );

      // Known unreachable OD under S05 dynamic closure
      final s05Ref = trafficRepo.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S05',
      );
      expect(
        ucs
            .search(
              originId: 'N065',
              destinationId: 'N043',
              objective: OptimizationObjective.time,
              trafficPlan: s05Ref,
            )
            .found,
        isFalse,
      );
      expect(
        yen.search(
          originId: 'N065',
          destinationId: 'N043',
          objective: OptimizationObjective.time,
          trafficPlan: s05Ref,
        ),
        isEmpty,
      );
    },
  );

  test('05 - Reachable closure scan across 100 OD pairs (time, S05)', () {
    final covered = graph.coveredLocations.map((l) => l.id).toList()..sort();
    var scanned = 0;
    var reachable = 0;
    var unreachable = 0;
    var totalAlts = 0;
    var violations = 0;
    var invalidCount = 0;
    var rank1Mismatch = 0;

    // Step through evenly spaced OD pairs to inspect 100 S05 cases
    outer:
    for (var i = 0; i < covered.length; i += 5) {
      for (var j = 0; j < covered.length; j += 5) {
        if (i == j) continue;
        final originId = covered[i];
        final destId = covered[j];
        final plan = trafficRepo.createPlan(
          originId: originId,
          destinationId: destId,
          objective: OptimizationObjective.time,
          scenarioId: 'S05',
        );
        final ucsRes = ucs.search(
          originId: originId,
          destinationId: destId,
          objective: OptimizationObjective.time,
          trafficPlan: plan,
        );
        final alts = yen.search(
          originId: originId,
          destinationId: destId,
          objective: OptimizationObjective.time,
          trafficPlan: plan,
          maxAlternatives: 3,
          maxCandidates: graph.config.maxYenCandidates,
        );
        scanned++;

        if (!ucsRes.found) {
          unreachable++;
          if (alts.isNotEmpty) violations++;
        } else {
          reachable++;
          totalAlts += alts.length;
          if (alts.isEmpty ||
              (alts.first.totalCost - ucsRes.totalCost).abs() > 1e-6) {
            rank1Mismatch++;
          }
          for (final route in alts) {
            if (!YenEngine.validJourney(route.edges)) invalidCount++;
            if (route.edges.any((e) => plan.closesEdge(e.id))) violations++;
          }
        }

        if (scanned >= 100) break outer;
      }
    }

    // ignore: avoid_print
    print(
      'S05 100-OD SCAN: scanned=$scanned, reachable=$reachable, '
      'unreachable=$unreachable, totalAlts=$totalAlts, '
      'violations=$violations, invalid=$invalidCount, rank1Mismatch=$rank1Mismatch',
    );
    expect(violations, 0);
    expect(invalidCount, 0);
    expect(rank1Mismatch, 0);
  });

  test('06 - Performance benchmark (UCS vs Greedy vs Yen K=1,3,5,8) & cache', () async {
    final benchOds = sampleOds.take(10).toList();
    final rssBefore = ProcessInfo.currentRss;

    double measureAvgMs(void Function(String o, String d) fn) {
      final sw = Stopwatch()..start();
      for (final (o, d) in benchOds) {
        fn(o, d);
      }
      sw.stop();
      return (sw.elapsedMicroseconds / 1000.0) / benchOds.length;
    }

    final ucsAvg = measureAvgMs(
      (o, d) => ucs.search(
        originId: o,
        destinationId: d,
        objective: OptimizationObjective.time,
      ),
    );
    final greedyAvg = measureAvgMs(
      (o, d) => greedy.search(
        originId: o,
        destinationId: d,
        objective: OptimizationObjective.time,
      ),
    );

    final yenStats = <int, Map<String, num>>{};
    for (final k in [1, 3, 5, 8]) {
      final times = <double>[];
      var foundSum = 0;
      for (final (o, d) in benchOds) {
        final sw = Stopwatch()..start();
        final res = yen.search(
          originId: o,
          destinationId: d,
          objective: OptimizationObjective.time,
          maxAlternatives: k,
          maxCandidates: graph.config.maxYenCandidates,
        );
        sw.stop();
        times.add(sw.elapsedMicroseconds / 1000.0);
        foundSum += res.length;
      }
      times.sort();
      final avg = times.reduce((a, b) => a + b) / times.length;
      yenStats[k] = {
        'avg_ms': double.parse(avg.toStringAsFixed(3)),
        'min_ms': double.parse(times.first.toStringAsFixed(3)),
        'max_ms': double.parse(times.last.toStringAsFixed(3)),
        'avg_alts': double.parse(
          (foundSum / benchOds.length).toStringAsFixed(2),
        ),
      };
    }

    final rssAfter = ProcessInfo.currentRss;
    final rssDeltaMb = (rssAfter - rssBefore) / (1024 * 1024);

    // Controller cache hit timing check
    final controller = RouteSearchController(
      assetDirectory: 'assets/data_v1_2_0',
    );
    await controller.initialize();
    controller.setOrigin('N065');
    controller.setDestination('N043');
    controller.setObjective(OptimizationObjective.time);

    final swCold = Stopwatch()..start();
    await controller.analyzeAlternatives(maxAlternatives: 5);
    swCold.stop();

    final swWarm = Stopwatch()..start();
    await controller.analyzeAlternatives(maxAlternatives: 5);
    swWarm.stop();

    expect(controller.yenAnalysisRunCount, 1);

    // Check subtle controller behavior: setMaxAlternatives + search(includeAlternatives: true)
    // Documented only; clean up.
    controller.dispose();

    // ignore: avoid_print
    print(
      'PERF BENCHMARK (10 ODs, v1.2.0: ${graph.nodes.length} nodes / ${graph.edges.length} edges):\n'
      '  UCS avg: ${ucsAvg.toStringAsFixed(3)} ms\n'
      '  Greedy avg: ${greedyAvg.toStringAsFixed(3)} ms\n'
      '  Yen: $yenStats\n'
      '  RSS delta: ${rssDeltaMb.toStringAsFixed(2)} MB '
      '(before=${(rssBefore / (1024 * 1024)).toStringAsFixed(2)} MB, '
      'after=${(rssAfter / (1024 * 1024)).toStringAsFixed(2)} MB)\n'
      '  Controller cold=${(swCold.elapsedMicroseconds / 1000.0).toStringAsFixed(3)} ms, '
      'cacheHit=${(swWarm.elapsedMicroseconds / 1000.0).toStringAsFixed(3)} ms',
    );
  });

  test('07 - Graph repository weights remain immutable after Yen runs', () {
    final snapshot = {
      for (final edge in graph.edges.values)
        edge.id: (
          edge.costDistance,
          edge.costTime,
          edge.costFare,
          edge.congestionFactor,
        ),
    };

    for (final scenarioId in allScenarios) {
      final plan = trafficRepo.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: scenarioId,
      );
      yen.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: plan,
        maxAlternatives: 5,
      );
    }

    for (final edge in graph.edges.values) {
      expect((
        edge.costDistance,
        edge.costTime,
        edge.costFare,
        edge.congestionFactor,
      ), snapshot[edge.id]);
    }
  });
}
