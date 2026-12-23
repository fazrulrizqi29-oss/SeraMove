import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/location_group.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('14G.39 Performance Benchmark (VM JIT / Test Mode)', () async {
    double ms(Stopwatch sw) => sw.elapsedMicroseconds / 1000.0;

    final rssStart = ProcessInfo.currentRss;

    // 1. Dataset loading breakdown (cold in this isolate)
    final swGraph = Stopwatch()..start();
    final graph = await GraphRepository.load(
      assetDirectory: 'assets/data_v1_2_0',
    );
    swGraph.stop();

    final swGeo = Stopwatch()..start();
    final geometry = await RouteGeometryService.load(graph);
    swGeo.stop();

    final swTraffic = Stopwatch()..start();
    final dynamicTraffic = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );
    swTraffic.stop();

    final rssAfterRepos = ProcessInfo.currentRss;

    // 2. Full RouteSearchController.initialize() (average of 3 runs)
    final initTimes = <double>[];
    for (var i = 0; i < 3; i++) {
      final ctrl = RouteSearchController(assetDirectory: 'assets/data_v1_2_0');
      final sw = Stopwatch()..start();
      await ctrl.initialize();
      sw.stop();
      initTimes.add(ms(sw));
      ctrl.dispose();
    }
    final avgInitMs = initTimes.reduce((a, b) => a + b) / initTimes.length;

    // 3. Location getter & search filter latency (1000 iterations)
    final ctrl = RouteSearchController(assetDirectory: 'assets/data_v1_2_0');
    await ctrl.initialize();

    final swLocGetter = Stopwatch()..start();
    var locLen = 0;
    for (var i = 0; i < 1000; i++) {
      locLen += ctrl.locations.length;
    }
    swLocGetter.stop();
    expect(locLen, 1000 * 55);

    final swLocSearch = Stopwatch()..start();
    for (var i = 0; i < 1000; i++) {
      LocationGroup.build(ctrl.locations, query: 'Ciceri');
    }
    swLocSearch.stop();

    // 4. Algorithms across 20 deterministic OD pairs
    final covered = graph.coveredLocations.map((l) => l.id).toList()..sort();
    final ods = <(String, String)>[];
    for (var i = 0; i < covered.length && ods.length < 20; i += 3) {
      final d = covered[(i + 17) % covered.length];
      if (covered[i] != d) {
        ods.add((covered[i], d));
      }
    }

    final ucs = UcsEngine(graph);
    final greedy = GreedyEngine(graph);
    final yen = YenEngine(graph);

    final swPlan = Stopwatch()..start();
    final plans = ods
        .map(
          (od) => dynamicTraffic.createPlan(
            originId: od.$1,
            destinationId: od.$2,
            objective: OptimizationObjective.time,
            scenarioId: 'S03',
          ),
        )
        .toList();
    swPlan.stop();

    // UCS
    final swUcs = Stopwatch()..start();
    final ucsResults = [
      for (var i = 0; i < ods.length; i++)
        ucs.search(
          originId: ods[i].$1,
          destinationId: ods[i].$2,
          objective: OptimizationObjective.time,
          trafficPlan: plans[i],
        ),
    ];
    swUcs.stop();

    // Greedy
    final swGreedy = Stopwatch()..start();
    for (var i = 0; i < ods.length; i++) {
      greedy.search(
        originId: ods[i].$1,
        destinationId: ods[i].$2,
        objective: OptimizationObjective.time,
        trafficPlan: plans[i],
      );
    }
    swGreedy.stop();

    // Yen K=3 & K=5 (on first 10 ODs)
    final swYen3 = Stopwatch()..start();
    for (var i = 0; i < 10; i++) {
      yen.search(
        originId: ods[i].$1,
        destinationId: ods[i].$2,
        objective: OptimizationObjective.time,
        trafficPlan: plans[i],
        maxAlternatives: 3,
      );
    }
    swYen3.stop();

    final swYen5 = Stopwatch()..start();
    for (var i = 0; i < 10; i++) {
      yen.search(
        originId: ods[i].$1,
        destinationId: ods[i].$2,
        objective: OptimizationObjective.time,
        trafficPlan: plans[i],
        maxAlternatives: 5,
      );
    }
    swYen5.stop();

    // 5. Geometry service extraction (ride/walk/connector/dynamic traffic)
    final swGeoExtract = Stopwatch()..start();
    var segCount = 0;
    for (var i = 0; i < ucsResults.length; i++) {
      final r = ucsResults[i];
      if (!r.found) continue;
      segCount += geometry.rideSegments(r).length;
      segCount += geometry.walkingSegments(r).length;
      segCount += geometry.connectorSegments(r).length;
      segCount += geometry.dynamicTrafficSegments(plans[i]).length;
    }
    swGeoExtract.stop();
    expect(segCount, greaterThan(0));

    // 6. Controller repeated dynamicTrafficSegments (simulate 4 calls per frame)
    final swDynRepeat = Stopwatch()..start();
    for (var f = 0; f < 100; f++) {
      geometry.dynamicTrafficSegments(plans.first);
    }
    swDynRepeat.stop();

    final rssEnd = ProcessInfo.currentRss;
    ctrl.dispose();

    // ignore: avoid_print
    print('''
=== 14G.39 BENCHMARK (VM JIT / flutter test mode) ===
GraphRepository.load():         ${ms(swGraph).toStringAsFixed(2)} ms
RouteGeometryService.load():    ${ms(swGeo).toStringAsFixed(2)} ms
DynamicTrafficRepository.load():${ms(swTraffic).toStringAsFixed(2)} ms
Sequential repo sum:            ${(ms(swGraph) + ms(swGeo) + ms(swTraffic)).toStringAsFixed(2)} ms
Controller.initialize() avg(3): ${avgInitMs.toStringAsFixed(2)} ms (runs=${initTimes.map((t) => t.toStringAsFixed(1)).toList()})
ctrl.locations x1000:           ${ms(swLocGetter).toStringAsFixed(2)} ms (${(ms(swLocGetter) / 1000).toStringAsFixed(4)} ms/call)
LocationGroup search x1000:     ${ms(swLocSearch).toStringAsFixed(2)} ms (${(ms(swLocSearch) / 1000).toStringAsFixed(4)} ms/call)
DynamicTrafficPlan x20:         ${ms(swPlan).toStringAsFixed(2)} ms (${(ms(swPlan) / 20).toStringAsFixed(4)} ms/call)
UCS (20 ODs, S03):              ${ms(swUcs).toStringAsFixed(2)} ms (${(ms(swUcs) / 20).toStringAsFixed(3)} ms/OD)
Greedy (20 ODs, S03):           ${ms(swGreedy).toStringAsFixed(2)} ms (${(ms(swGreedy) / 20).toStringAsFixed(3)} ms/OD)
Yen K=3 (10 ODs, S03):          ${ms(swYen3).toStringAsFixed(2)} ms (${(ms(swYen3) / 10).toStringAsFixed(3)} ms/OD)
Yen K=5 (10 ODs, S03):          ${ms(swYen5).toStringAsFixed(2)} ms (${(ms(swYen5) / 10).toStringAsFixed(3)} ms/OD)
Geometry extract (20 ODs):      ${ms(swGeoExtract).toStringAsFixed(2)} ms (${(ms(swGeoExtract) / 20).toStringAsFixed(3)} ms/OD, segs=$segCount)
dynamicTrafficSegments x100:    ${ms(swDynRepeat).toStringAsFixed(2)} ms (${(ms(swDynRepeat) / 100).toStringAsFixed(4)} ms/call)
RSS start:                      ${(rssStart / (1024 * 1024)).toStringAsFixed(2)} MB
RSS after repos:                ${(rssAfterRepos / (1024 * 1024)).toStringAsFixed(2)} MB
RSS end:                        ${(rssEnd / (1024 * 1024)).toStringAsFixed(2)} MB
''');
  });
}
