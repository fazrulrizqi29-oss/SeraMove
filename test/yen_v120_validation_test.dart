import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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
  late DynamicTrafficRepository dynamicTraffic;
  late YenEngine yen;
  late UcsEngine ucs;

  // Deterministic representative sample of 30 covered OD pairs across the graph.
  late List<(String, String)> sampleOds;

  const scenarioIds = ['S00', 'S01', 'S02', 'S03', 'S04', 'S05'];

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
    dynamicTraffic = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );
    yen = YenEngine(graph);
    ucs = UcsEngine(graph);

    final covered = graph.coveredLocations.map((l) => l.id).toList()..sort();
    final pairs = <(String, String)>[
      ('N065', 'N043'),
      ('N043', 'N065'),
      ('N002', 'N003'),
      ('N003', 'N002'),
      ('N002', 'N021'),
      ('N004', 'N007'),
    ];
    final seen = {for (final p in pairs) '${p.$1}|${p.$2}'};

    for (var i = 0; i < covered.length && pairs.length < 30; i += 3) {
      final origin = covered[i];
      final dest = covered[(i * 7 + 13) % covered.length];
      if (origin == dest) continue;
      final key = '$origin|$dest';
      if (seen.add(key)) {
        pairs.add((origin, dest));
      }
    }

    sampleOds = pairs;
  });

  void validateRoute(
    RouteResult route, {
    required String originId,
    required String destinationId,
    required OptimizationObjective objective,
    DynamicTrafficPlan? plan,
  }) {
    final origin = graph.getLocation(originId)!;
    final destination = graph.getLocation(destinationId)!;

    expect(route.found, isTrue);
    expect(route.algorithm, 'Yen');
    expect(route.expandedNodes, greaterThan(0));
    expect(route.originId, originId);
    expect(route.destinationId, destinationId);
    expect(route.objective, objective);
    expect(route.edges, isNotEmpty);
    expect(route.path.length, route.edges.length + 1);
    expect(route.edges.first.sourceNodeId, origin.originNodeId);
    expect(route.edges.last.targetNodeId, destination.destinationNodeId);
    expect(route.path.toSet().length, route.path.length, reason: 'No cycles');

    var riding = false;
    var rideCount = 0;
    var boardings = 0;
    String? activeRoute;
    String? activeDirection;

    var expectedDistance = 0.0;
    var expectedTime = 0.0;
    var expectedFareGeneral = 0;
    var expectedFareStudent = 0;
    var expectedCost = 0.0;

    for (var i = 0; i < route.edges.length; i++) {
      final edge = route.edges[i];
      final base = graph.getEdge(edge.id);
      expect(base, isNotNull, reason: 'Unknown edge ${edge.id}');

      if (i > 0) {
        expect(route.edges[i - 1].targetNodeId, edge.sourceNodeId);
      }

      if (plan != null && plan.isClosure) {
        expect(
          plan.closesEdge(edge.id),
          isFalse,
          reason: 'Closure violation on ${edge.id}',
        );
      }

      if (edge.isBoarding) {
        expect(riding, isFalse);
        expect(edge.isBoardNew, isTrue);
        riding = true;
        rideCount = 0;
        boardings++;
        activeRoute = edge.routeId;
        activeDirection = edge.direction;
      } else if (edge.isRide) {
        expect(riding, isTrue);
        expect(edge.routeId, activeRoute);
        expect(edge.direction, activeDirection);
        if (rideCount == 0) {
          expect(edge.isFirstRide, isTrue);
        } else {
          expect(edge.isContinueRide, isTrue);
        }
        rideCount++;
      } else if (edge.isAlighting) {
        expect(riding, isTrue);
        expect(rideCount, greaterThan(0));
        expect(edge.isAlightAfterRide, isTrue);
        expect(edge.routeId, activeRoute);
        expect(edge.direction, activeDirection);
        riding = false;
      } else {
        expect(riding, isFalse);
      }

      expectedDistance += base!.distanceKm;
      expectedTime += plan != null ? plan.adjustedTime(base) : base.costTime;
      expectedFareGeneral += base.fareGeneralIdr;
      expectedFareStudent += base.fareStudentIdr;
      expectedCost += switch (objective) {
        OptimizationObjective.distance => base.costDistance,
        OptimizationObjective.time =>
          plan != null ? plan.adjustedTime(base) : base.costTime,
        OptimizationObjective.fare => base.costFare,
      };
    }

    expect(riding, isFalse);
    expect(boardings, greaterThan(0));
    expect(YenEngine.validJourney(route.edges), isTrue);
    expect(route.boardingCount, boardings);
    expect(route.transferCount, boardings - 1);
    expect(route.distanceKm, closeTo(expectedDistance, 1e-6));
    expect(route.timeMinutes, closeTo(expectedTime, 1e-6));
    expect(route.fareGeneralIdr, expectedFareGeneral);
    expect(route.fareStudentIdr, expectedFareStudent);
    expect(route.totalCost, closeTo(expectedCost, 1e-6));
  }

  void validateAlternativeSet(
    List<RouteResult> routes, {
    required String originId,
    required String destinationId,
    required OptimizationObjective objective,
    required int maxK,
    DynamicTrafficPlan? plan,
  }) {
    final optimal = ucs.search(
      originId: originId,
      destinationId: destinationId,
      objective: objective,
      trafficPlan: plan,
    );

    if (!optimal.found) {
      expect(routes, isEmpty);
      return;
    }

    expect(routes, isNotEmpty);
    expect(routes.length, lessThanOrEqualTo(maxK));
    expect(
      routes.first.totalCost,
      closeTo(optimal.totalCost, 1e-6),
      reason: 'Rank-1 must match UCS optimum for $originId->$destinationId',
    );

    final signatures = <String>{};
    final edgeKeys = <String>{};

    for (var i = 0; i < routes.length; i++) {
      final route = routes[i];
      validateRoute(
        route,
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        plan: plan,
      );

      final sig = YenEngine.routeSignature(route.edges);
      expect(
        signatures.add(sig),
        isTrue,
        reason: 'Duplicate route signature $sig for $originId->$destinationId',
      );

      final edgeKey = route.edges.map((e) => e.id).join('|');
      expect(edgeKeys.add(edgeKey), isTrue);

      if (i > 0) {
        expect(
          route.totalCost,
          greaterThanOrEqualTo(routes[i - 1].totalCost - 1e-7),
          reason: 'Ranking order violated for $originId->$destinationId',
        );
      }
    }
  }

  group('Yen v1.2.0 Internal Algorithm & Dynamic Traffic Validation', () {
    test('01 - Multi-OD time objective across all 6 dynamic scenarios (K=3)', () {
      var totalCases = 0;
      var reachableCases = 0;
      var unreachableCases = 0;
      var totalAlternatives = 0;
      var exactThreeCount = 0;
      var overlapDetected = 0;
      var tiedCostCount = 0;
      final byScenario = <String, Map<String, int>>{};

      for (final scenarioId in scenarioIds) {
        var scReachable = 0;
        var scUnreachable = 0;
        var scAlts = 0;

        for (final (originId, destinationId) in sampleOds) {
          totalCases++;
          final plan = dynamicTraffic.createPlan(
            originId: originId,
            destinationId: destinationId,
            objective: OptimizationObjective.time,
            scenarioId: scenarioId,
          );

          final routes = yen.search(
            originId: originId,
            destinationId: destinationId,
            objective: OptimizationObjective.time,
            trafficPlan: plan,
            maxAlternatives: 3,
            maxCandidates: graph.config.maxYenCandidates,
          );

          validateAlternativeSet(
            routes,
            originId: originId,
            destinationId: destinationId,
            objective: OptimizationObjective.time,
            maxK: 3,
            plan: plan,
          );

          if (routes.isEmpty) {
            unreachableCases++;
            scUnreachable++;
          } else {
            reachableCases++;
            scReachable++;
            totalAlternatives += routes.length;
            scAlts += routes.length;
            if (routes.length == 3) exactThreeCount++;

            if (routes.length >= 2) {
              final e0 = routes[0].edges.map((e) => e.id).toSet();
              final e1 = routes[1].edges.map((e) => e.id).toSet();
              if (e0.intersection(e1).isNotEmpty) {
                overlapDetected++;
              }
              if ((routes[0].totalCost - routes[1].totalCost).abs() < 1e-7) {
                tiedCostCount++;
              }
            }
          }
        }

        byScenario[scenarioId] = {
          'reachable': scReachable,
          'unreachable': scUnreachable,
          'alternatives': scAlts,
        };
      }

      // ignore: avoid_print
      print(
        'YEN TIME MULTI-OD (K=3): ods=${sampleOds.length}, cases=$totalCases, '
        'reachable=$reachableCases, unreachable=$unreachableCases, '
        'totalAlternatives=$totalAlternatives, exactThree=$exactThreeCount, '
        'overlapPairs=$overlapDetected, tiedCostPairs=$tiedCostCount, '
        'byScenario=$byScenario',
      );
    });

    test(
      '02 - Distance and fare objectives across NORMAL, HEAVY, CLOSURE (K=3)',
      () {
        var totalCases = 0;
        var reachableCases = 0;
        var totalAlternatives = 0;
        final summary = <String, int>{};

        for (final objective in [
          OptimizationObjective.distance,
          OptimizationObjective.fare,
        ]) {
          for (final scenarioId in ['S00', 'S03', 'S05']) {
            var scAlts = 0;
            for (final (originId, destinationId) in sampleOds) {
              totalCases++;
              final plan = dynamicTraffic.createPlan(
                originId: originId,
                destinationId: destinationId,
                objective: objective,
                scenarioId: scenarioId,
              );

              final routes = yen.search(
                originId: originId,
                destinationId: destinationId,
                objective: objective,
                trafficPlan: plan,
                maxAlternatives: 3,
                maxCandidates: graph.config.maxYenCandidates,
              );

              validateAlternativeSet(
                routes,
                originId: originId,
                destinationId: destinationId,
                objective: objective,
                maxK: 3,
                plan: plan,
              );

              if (routes.isNotEmpty) {
                reachableCases++;
                totalAlternatives += routes.length;
                scAlts += routes.length;
              }
            }
            summary['${objective.name}|$scenarioId'] = scAlts;
          }
        }

        // ignore: avoid_print
        print(
          'YEN DIST/FARE MULTI-OD (K=3): cases=$totalCases, '
          'reachable=$reachableCases, totalAlternatives=$totalAlternatives, '
          'byObjScenario=$summary',
        );
      },
    );

    test('03 - Edge cases: invalid inputs, same OD, uncovered, K bounds, closure', () {
      expect(yen.search(originId: 'UNKNOWN', destinationId: 'N043'), isEmpty);
      expect(yen.search(originId: 'N065', destinationId: 'UNKNOWN'), isEmpty);
      expect(yen.search(originId: 'N065', destinationId: 'N065'), isEmpty);

      final uncovered = graph.uncoveredLocations.first.id;
      expect(yen.search(originId: uncovered, destinationId: 'N043'), isEmpty);
      expect(yen.search(originId: 'N065', destinationId: uncovered), isEmpty);

      expect(
        yen.search(originId: 'N065', destinationId: 'N043', maxAlternatives: 0),
        isEmpty,
      );
      expect(
        yen.search(originId: 'N065', destinationId: 'N043', maxCandidates: 0),
        isEmpty,
      );

      // K larger than available candidates: no duplicates, stays valid.
      final capped = yen.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        maxAlternatives: 50,
        maxCandidates: 40,
      );
      validateAlternativeSet(
        capped,
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        maxK: 50,
      );
      expect(capped.length, lessThan(50));

      // Unreachable reference OD under v1.2.0 closure S05.
      final refClosure = dynamicTraffic.createPlan(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S05',
      );
      expect(
        yen.search(
          originId: 'N065',
          destinationId: 'N043',
          objective: OptimizationObjective.time,
          trafficPlan: refClosure,
        ),
        isEmpty,
      );

      // ignore: avoid_print
      print(
        'YEN EDGE CASE: K=50/maxCandidates=40 returned ${capped.length} unique routes',
      );
    });

    test('04 - Base graph remains unchanged after Yen runs', () {
      final baseline = {
        for (final edge in graph.edges.values)
          edge.id: (
            edge.costTime,
            edge.costDistance,
            edge.costFare,
            edge.congestionFactor,
          ),
      };

      for (final scenarioId in scenarioIds) {
        final plan = dynamicTraffic.createPlan(
          originId: 'N002',
          destinationId: 'N003',
          objective: OptimizationObjective.time,
          scenarioId: scenarioId,
        );
        yen.search(
          originId: 'N002',
          destinationId: 'N003',
          objective: OptimizationObjective.time,
          trafficPlan: plan,
          maxAlternatives: 5,
        );
      }

      for (final edge in graph.edges.values) {
        expect((
          edge.costTime,
          edge.costDistance,
          edge.costFare,
          edge.congestionFactor,
        ), baseline[edge.id]);
      }
    });

    test('05 - Performance benchmark: K=3 vs K=5 and repeated caching', () async {
      final rssStart = ProcessInfo.currentRss;

      Map<String, dynamic> bench(int k) {
        final timesMs = <double>[];
        var totalAlts = 0;

        for (final scenarioId in scenarioIds) {
          for (final (originId, destinationId) in sampleOds) {
            final plan = dynamicTraffic.createPlan(
              originId: originId,
              destinationId: destinationId,
              objective: OptimizationObjective.time,
              scenarioId: scenarioId,
            );

            final sw = Stopwatch()..start();
            final routes = yen.search(
              originId: originId,
              destinationId: destinationId,
              objective: OptimizationObjective.time,
              trafficPlan: plan,
              maxAlternatives: k,
              maxCandidates: graph.config.maxYenCandidates,
            );
            sw.stop();

            timesMs.add(sw.elapsedMicroseconds / 1000.0);
            totalAlts += routes.length;
          }
        }

        timesMs.sort();
        final sum = timesMs.fold<double>(0, (a, b) => a + b);
        final p95Index = ((timesMs.length - 1) * 0.95).round();
        final medianIndex = timesMs.length ~/ 2;

        return {
          'k': k,
          'runs': timesMs.length,
          'totalAlts': totalAlts,
          'avgMs': double.parse((sum / timesMs.length).toStringAsFixed(3)),
          'medianMs': double.parse(timesMs[medianIndex].toStringAsFixed(3)),
          'p95Ms': double.parse(timesMs[p95Index].toStringAsFixed(3)),
          'maxMs': double.parse(timesMs.last.toStringAsFixed(3)),
          'totalMs': double.parse(sum.toStringAsFixed(1)),
        };
      }

      final k3 = bench(3);
      final k5 = bench(5);
      final rssEnd = ProcessInfo.currentRss;

      // Verify controller cache hit timing on repeated call.
      final controller = RouteSearchController(
        assetDirectory: 'assets/data_v1_2_0',
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      controller.setOrigin('N065');
      controller.setDestination('N043');
      controller.setScenario('S03');

      final swFirst = Stopwatch()..start();
      await controller.analyzeAlternatives(maxAlternatives: 5);
      swFirst.stop();

      final swCached = Stopwatch()..start();
      await controller.analyzeAlternatives(maxAlternatives: 5);
      swCached.stop();

      expect(controller.yenAnalysisRunCount, 1);

      // ignore: avoid_print
      print(
        'YEN PERF BENCHMARK: K3=$k3 | K5=$k5 | '
        'rssStartMB=${(rssStart / (1024 * 1024)).toStringAsFixed(1)} | '
        'rssEndMB=${(rssEnd / (1024 * 1024)).toStringAsFixed(1)} | '
        'controllerFirstMs=${(swFirst.elapsedMicroseconds / 1000).toStringAsFixed(3)} | '
        'controllerCachedMs=${(swCached.elapsedMicroseconds / 1000).toStringAsFixed(3)}',
      );
    });
  });
}
