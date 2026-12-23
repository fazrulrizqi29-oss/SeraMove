import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/osrm_routing_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository dynamicTraffic;
  late UcsEngine ucs;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
    dynamicTraffic = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );
    ucs = UcsEngine(graph);
  });

  test('Alun-Alun Serang (N033) -> Mall of Serang (N043) sums walking (5 km/h) + sequential Trayek 02 OSRM driving + traffic delay', () async {
    final plan = dynamicTraffic.createPlan(
      originId: 'N033',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S00',
    );
    final route = ucs.search(
      originId: 'N033',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      trafficPlan: plan,
    );
    expect(route.found, isTrue);
    expect(route.routeIds, ['02']);

    final capturedProfiles = <String>[];
    List<LatLng> capturedWaypoints = const [];

    final service = OsrmRoutingService(
      polylineFetcher: ({required profile, required waypoints}) async {
        capturedProfiles.add(profile);
        capturedWaypoints = waypoints;
        // Exact driving response observed from OSRM for sequential Trayek 02 stops.
        return const OsrmSegmentResponse(
          distanceMeters: 3331.9,
          durationSeconds: 196.5, // 3.275 min
        );
      },
    );

    final estimate = await service.estimateRoute(
      route: route,
      repository: graph,
      trafficPlan: plan,
      extraTrafficMinutes: 10,
    );

    expect(estimate.isLive, isTrue);
    expect(estimate.fallbackReason, isNull);
    expect(
      estimate.sourceLabel,
      'OSRM (trayek berurutan, angkot 20 km/jam) + jalan kaki 5 km/jam',
    );
    // Walking must NOT query OSRM foot profile.
    expect(capturedProfiles, ['driving']);
    // All consecutive Trayek 02 stops must be passed in sequence (not just origin->dest).
    expect(capturedWaypoints.length, greaterThan(10));

    // Verify exact segment breakdown: walking to board, angkot 02, walking to dest.
    expect(estimate.legs.length, 3);
    expect(estimate.legs[0].type, OsrmTripLegType.walkingToBoard);
    expect(estimate.legs[1].type, OsrmTripLegType.angkotRide);
    expect(estimate.legs[1].routeId, '02');
    expect(estimate.legs[2].type, OsrmTripLegType.walkingToDestination);

    final sumLegDist = estimate.legs.fold<double>(
      0,
      (sum, leg) => sum + leg.distanceKm,
    );
    final sumLegTime = estimate.legs.fold<double>(
      0,
      (sum, leg) => sum + leg.durationMinutes,
    );

    expect(estimate.distanceKm, closeTo(sumLegDist, 1e-9));
    expect(estimate.distanceKm, closeTo(0.3446 + 3.3319 + 0.5383, 1e-3));
    expect(estimate.walkingDistanceKm, closeTo(0.3446 + 0.5383, 1e-3));
    expect(
      estimate.walkingTimeMinutes,
      closeTo(estimate.walkingDistanceKm / 5.0 * 60.0, 1e-9),
    );
    final expectedAngkotMin = 3.3319 / 20.0 * 60.0;
    expect(estimate.angkotTimeMinutes, closeTo(expectedAngkotMin, 1e-6));
    expect(estimate.trafficDelayMinutes, 10.0);
    expect(estimate.timeMinutes, closeTo(sumLegTime + 10.0, 1e-9));
    expect(
      estimate.timeMinutes,
      closeTo(estimate.walkingTimeMinutes + expectedAngkotMin + 10.0, 1e-9),
    );

    // Fares, transfers, and objective cost stay anchored to graph route logic.
    expect(estimate.fareGeneralIdr, route.fareGeneralIdr);
    expect(estimate.fareStudentIdr, route.fareStudentIdr);
    expect(estimate.transferCount, route.transferCount);
    expect(estimate.objectiveCost, closeTo(route.totalCost, 1e-9));
  });

  test(
    'OsrmRoutingService falls back to graph data when OSRM is unreachable',
    () async {
      final plan = dynamicTraffic.createPlan(
        originId: 'N033',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        scenarioId: 'S00',
      );
      final route = ucs.search(
        originId: 'N033',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        trafficPlan: plan,
      );
      expect(route.found, isTrue);

      var attempts = 0;
      final service = OsrmRoutingService(
        polylineFetcher: ({required profile, required waypoints}) async {
          attempts++;
          throw StateError('Network unreachable');
        },
      );

      final estimate = await service.estimateRoute(
        route: route,
        repository: graph,
        trafficPlan: plan,
      );

      expect(attempts, 1);
      expect(estimate.isFallback, isTrue);
      expect(
        estimate.sourceLabel,
        'OSRM tidak tersedia — menggunakan data graf',
      );
      expect(estimate.fallbackReason, contains('OSRM tidak dapat diakses'));

      // Total distance = exact sum of legs (walking + fallback graph angkot).
      final sumLegDist = estimate.legs.fold<double>(
        0,
        (sum, leg) => sum + leg.distanceKm,
      );
      expect(estimate.distanceKm, closeTo(sumLegDist, 1e-9));
      expect(estimate.distanceKm, closeTo(route.distanceKm, 1e-6));
      expect(
        estimate.walkingDistanceKm,
        closeTo(route.walkingDistanceKm, 1e-6),
      );
      expect(
        estimate.walkingTimeMinutes,
        closeTo(route.walkingDistanceKm / 5.0 * 60.0, 1e-6),
      );
      expect(
        estimate.angkotTimeMinutes,
        closeTo(estimate.angkotDistanceKm / 20.0 * 60.0, 1e-6),
      );
    },
  );

  test(
    'RouteSearchController integrates OSRM estimates and clears stale state',
    () async {
      final controller = RouteSearchController(
        assetDirectory: 'assets/data_v1_2_0',
        osrmService: OsrmRoutingService(enabled: false),
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      controller.setOrigin('N065');
      controller.setDestination('N043');
      controller.setObjective(OptimizationObjective.time);
      controller.setScenario('S00');
      await controller.search();

      expect(controller.ucsResult?.found, isTrue);
      expect(controller.greedyResult?.found, isTrue);
      expect(controller.ucsOsrmEstimate?.isFallback, isTrue);
      expect(controller.greedyOsrmEstimate?.isFallback, isTrue);

      controller.setObjective(OptimizationObjective.distance);
      expect(controller.ucsOsrmEstimate, isNull);
      expect(controller.greedyOsrmEstimate, isNull);
    },
  );
}
