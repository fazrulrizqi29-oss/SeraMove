import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late RouteGeometryService service;

  late UcsEngine ucs;
  late GreedyEngine greedy;
  late YenEngine yen;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_1_0');

    service = await RouteGeometryService.load(graph);

    ucs = UcsEngine(graph);
    greedy = GreedyEngine(graph);
    yen = YenEngine(graph);
  });

  // ========================================================
  // SHARED ROUTE GEOMETRY VALIDATION
  // ========================================================

  void validateGeometry(RouteResult route) {
    if (!route.found) {
      expect(service.routeSegments(route), isEmpty);
      expect(service.rideSegments(route), isEmpty);
      expect(service.walkingSegments(route), isEmpty);
      expect(service.connectorSegments(route), isEmpty);
      expect(service.routePoints(route), isEmpty);
      return;
    }

    expect(route.edges, isNotEmpty);

    final resolver = service.resolver!;
    final segments = service.routeSegments(route);
    final connectors = service.connectorSegments(route);
    final points = service.routePoints(route);

    expect(points, isNotEmpty);

    var expectedNetworkSegments = 0;
    var expectedConnectors = 0;

    for (final edge in route.edges) {
      expect(graph.edges.containsKey(edge.id), isTrue, reason: edge.id);

      final geometry = resolver.requireGeometryForEdgeId(edge.id);

      expect(geometry.geometryValid, isTrue);

      expect(geometry.edgeId, edge.geometryReferenceId);

      expect(geometry.sourceNodeId, graph.nodes[edge.sourceNodeId]!.baseNodeId);

      expect(geometry.targetNodeId, graph.nodes[edge.targetNodeId]!.baseNodeId);

      final segment = service.edgeGeometry(edge);

      if (geometry.canRenderNetwork) {
        expectedNetworkSegments++;

        expect(segment, isNotNull);
        expect(segment!.points, geometry.coordinates);
        expect(segment.isNetworkGeometry, isTrue);
        expect(segment.isLegacyGeometry, isFalse);
        expect(segment.hasGeometry, isTrue);
      } else {
        expect(segment, isNull);
      }

      if (geometry.hasSourceConnector) {
        expectedConnectors++;
      }

      if (geometry.hasTargetConnector) {
        expectedConnectors++;
      }
    }

    expect(segments.length, expectedNetworkSegments);

    expect(connectors.length, expectedConnectors);

    for (final segment in segments) {
      expect(segment.isLegacyGeometry, isFalse);
      expect(segment.isConnector, isFalse);
      expect(segment.points.length, greaterThanOrEqualTo(2));
    }

    for (final connector in connectors) {
      expect(connector.isConnector, isTrue);
      expect(connector.fieldVerified, isFalse);

      expect(connector.geometrySource, 'unverified_snap_connector');
    }

    for (final point in points) {
      expect(point.latitude.isFinite, isTrue);
      expect(point.longitude.isFinite, isTrue);

      expect(point.latitude, inInclusiveRange(-7, -6));

      expect(point.longitude, inInclusiveRange(106, 107));
    }

    // Check route edge continuity.
    for (var i = 1; i < route.edges.length; i++) {
      expect(route.edges[i - 1].targetNodeId, route.edges[i].sourceNodeId);
    }

    // Geometry processing must not change graph weights.
    final distance = route.edges.fold<double>(
      0,
      (sum, edge) => sum + edge.distanceKm,
    );

    final time = route.edges.fold<double>(
      0,
      (sum, edge) => sum + edge.costTime,
    );

    final fare = route.edges.fold<int>(
      0,
      (sum, edge) => sum + edge.fareGeneralIdr,
    );

    expect(route.distanceKm, closeTo(distance, 1e-9));
    expect(route.timeMinutes, closeTo(time, 1e-9));
    expect(route.fareGeneralIdr, fare);
  }

  // ========================================================
  // GROUP A - UCS AND GREEDY GEOMETRY
  // 4 OD PAIRS x 3 OBJECTIVES x 2 ALGORITHMS = 24
  // ========================================================

  const pairs = [
    ('REFERENCE', 'N065', 'N043'),
    ('COMPLEX', 'N066', 'N010'),
    ('UNCOVERED', 'N031', 'N026'),
    ('REVERSE', 'N043', 'N065'),
  ];

  for (final pair in pairs) {
    for (final objective in OptimizationObjective.values) {
      test('UCS ${pair.$1} ${objective.name} geometry', () {
        final result = ucs.search(
          originId: pair.$2,
          destinationId: pair.$3,
          objective: objective,
        );

        expect(result.found, pair.$1 != 'UNCOVERED');

        validateGeometry(result);
      });

      test('Greedy ${pair.$1} ${objective.name} geometry', () {
        final result = greedy.search(
          originId: pair.$2,
          destinationId: pair.$3,
          objective: objective,
        );

        expect(result.found, pair.$1 != 'UNCOVERED');

        validateGeometry(result);
      });
    }
  }

  // ========================================================
  // GROUP B - YEN ALTERNATIVE GEOMETRY
  // ========================================================

  late List<RouteResult> alternatives;

  group('Yen alternative geometry', () {
    setUpAll(() {
      alternatives = yen.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
        maxAlternatives: 3,
        maxCandidates: 300,
      );
    });

    test('01 - Three alternatives available', () {
      expect(alternatives.length, 3);
    });

    test('02 - First alternative geometry', () {
      expect(alternatives[0].found, isTrue);
      validateGeometry(alternatives[0]);
    });

    test('03 - Second alternative geometry', () {
      expect(alternatives[1].found, isTrue);
      validateGeometry(alternatives[1]);
    });

    test('04 - Third alternative geometry', () {
      expect(alternatives[2].found, isTrue);
      validateGeometry(alternatives[2]);
    });

    test('05 - Alternative network segments available', () {
      for (final route in alternatives) {
        expect(service.rideSegments(route), isNotEmpty);
      }
    });

    test('06 - Alternative costs are ordered', () {
      for (var i = 1; i < alternatives.length; i++) {
        expect(
          alternatives[i].totalCost,
          greaterThanOrEqualTo(alternatives[i - 1].totalCost - 1e-9),
        );
      }
    });

    test('07 - First alternative matches UCS cost', () {
      final result = ucs.search(
        originId: 'N065',
        destinationId: 'N043',
        objective: OptimizationObjective.time,
      );

      expect(alternatives.first.totalCost, closeTo(result.totalCost, 1e-6));
    });

    test('08 - Alternatives have unique edge paths', () {
      final signatures = alternatives
          .map((route) => route.edges.map((edge) => edge.id).join('|'))
          .toSet();

      expect(signatures.length, alternatives.length);
    });

    test('09 - Alternative connectors stay separate', () {
      for (final route in alternatives) {
        for (final segment in service.routeSegments(route)) {
          expect(segment.isConnector, isFalse);
        }

        for (final connector in service.connectorSegments(route)) {
          expect(connector.isConnector, isTrue);
          expect(connector.fieldVerified, isFalse);
        }
      }
    });

    test('10 - Alternative geometry uses stored references', () {
      for (final route in alternatives) {
        for (final segment in service.routeSegments(route)) {
          final geometry = service.resolver!.requireGeometryForEdgeId(
            segment.edgeId,
          );

          expect(segment.geometryId, geometry.edgeId);
          expect(segment.points, geometry.coordinates);
        }
      }
    });
  });

  // ========================================================
  // GROUP C - ADDITIONAL SAFETY CHECKS
  // ========================================================

  test('01 - No straight-line fallback for network dataset', () {
    final uninitialized = RouteGeometryService(graph);

    expect(
      () => uninitialized.edgeGeometry(graph.edges['TR000616']!),
      throwsStateError,
    );
  });

  test('02 - Geometry processing does not mutate route', () {
    final result = ucs.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    expect(result.found, isTrue);

    final originalIds = result.edges.map((edge) => edge.id).toList();

    final originalCost = result.totalCost;
    final originalDistance = result.distanceKm;
    final originalTime = result.timeMinutes;
    final originalFare = result.fareGeneralIdr;

    validateGeometry(result);

    expect(result.edges.map((edge) => edge.id).toList(), originalIds);

    expect(result.totalCost, originalCost);
    expect(result.distanceKm, originalDistance);
    expect(result.timeMinutes, originalTime);
    expect(result.fareGeneralIdr, originalFare);
  });

  test('03 - Network segment points are immutable', () {
    final segment = service.edgeGeometry(graph.edges['TR000616']!)!;

    expect(() => segment.points.clear(), throwsUnsupportedError);
  });

  test('04 - Repeated geometry lookup is deterministic', () {
    final edge = graph.edges['FIRST_TR000616']!;

    final first = service.edgeGeometry(edge)!;
    final second = service.edgeGeometry(edge)!;

    expect(first.geometryId, second.geometryId);
    expect(first.points, second.points);
    expect(first.distanceKm, second.distanceKm);
  });

  test('05 - Repository remains unchanged after route searches', () {
    expect(graph.nodes.length, 1168);
    expect(graph.edges.length, 4634);

    expect(service.resolver!.uniqueGeometryCount, 4400);

    expect(service.resolver!.sharedReferenceCount, 234);
  });

  test('06 - Reference route graph costs remain unchanged', () {
    final result = ucs.search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    expect(result.found, isTrue);
    expect(result.distanceKm, closeTo(3.101123, 1e-6));
    expect(result.timeMinutes, closeTo(16.766898, 1e-6));
    expect(result.fareGeneralIdr, 5000);

    validateGeometry(result);
  });
}
