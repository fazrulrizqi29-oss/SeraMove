import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late GraphRepository legacy;
  late RouteGeometryService service;
  late RouteGeometryService legacyService;
  late RouteResult route;
  late RouteResult legacyRoute;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_1_0');

    legacy = await GraphRepository.load();

    service = await RouteGeometryService.load(graph);

    legacyService = await RouteGeometryService.load(legacy);

    route = UcsEngine(graph).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );

    legacyRoute = UcsEngine(legacy).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
    );
  });

  // ========================================================
  // GROUP A - INITIALIZATION
  // ========================================================

  group('A - Service initialization', () {
    test('01 - Dataset version', () {
      expect(graph.datasetVersion, '1.1.0');
    });

    test('02 - Network geometry enabled', () {
      expect(service.usesNetworkGeometry, isTrue);
    });

    test('03 - Resolver initialized', () {
      expect(service.resolver, isNotNull);
      expect(service.resolver!.mappedEdgeCount, 4634);
    });

    test('04 - Missing resolver rejects network rendering', () {
      final uninitialized = RouteGeometryService(graph);

      expect(
        () => uninitialized.edgeGeometry(graph.edges['TR000616']!),
        throwsStateError,
      );
    });

    test('05 - Repository identity preserved', () {
      expect(
        identical(service.repository, service.resolver!.graphRepository),
        isTrue,
      );
    });
  });

  // ========================================================
  // GROUP B - RIDE GEOMETRY
  // ========================================================

  group('B - Ride geometry', () {
    test('06 - First ride geometry contains 86 points', () {
      final segment = service.edgeGeometry(graph.edges['FIRST_TR000616']!)!;

      expect(segment.points.length, 86);
      expect(segment.isRide, isTrue);
      expect(segment.hasGeometry, isTrue);
    });

    test('07 - Second ride geometry contains 5 points', () {
      final segment = service.edgeGeometry(graph.edges['TR000617']!)!;

      expect(segment.points.length, 5);
      expect(segment.hasGeometry, isTrue);
    });

    test('08 - Ride geometry source is OSM', () {
      final segment = service.edgeGeometry(graph.edges['TR000616']!)!;

      expect(segment.geometrySource, 'OSM_transit_ride_geometry');

      expect(segment.isNetworkGeometry, isTrue);
      expect(segment.isLegacyGeometry, isFalse);
    });

    test('09 - First and continued ride share coordinates', () {
      final first = service.edgeGeometry(graph.edges['FIRST_TR000616']!)!;

      final continued = service.edgeGeometry(graph.edges['TR000616']!)!;

      expect(first.geometryId, continued.geometryId);
      expect(first.points, continued.points);
    });

    test('10 - All ride edges use stored network geometry', () {
      var checked = 0;

      for (final edge in graph.edges.values) {
        if (!edge.isRide) continue;

        final segment = service.edgeGeometry(edge)!;

        final geometry = service.resolver!.requireGeometryForEdgeId(edge.id);

        expect(segment.points, geometry.coordinates);
        expect(segment.isNetworkGeometry, isTrue);
        expect(segment.isConnector, isFalse);
        expect(segment.hasGeometry, isTrue);

        checked++;
      }

      expect(checked, 468);
    });
  });

  // ========================================================
  // GROUP C - WALKING GEOMETRY
  // ========================================================

  group('C - Walking geometry', () {
    test('11 - Access geometry uses OSMnx', () {
      final segment = service.edgeGeometry(graph.edges['TR000993']!)!;

      expect(segment.geometrySource, 'OSMnx_walk');
      expect(segment.isWalking, isTrue);
      expect(segment.isConnector, isFalse);
    });

    test('12 - Egress geometry uses OSMnx', () {
      final segment = service.edgeGeometry(graph.edges['TR000998']!)!;

      expect(segment.geometrySource, 'OSMnx_walk');
      expect(segment.points.length, 18);
    });

    test('13 - Walking network coordinates are preserved', () {
      var checked = 0;

      for (final edge in graph.edges.values) {
        if (!edge.isAccess && !edge.isEgress && !edge.isTransfer) {
          continue;
        }

        final geometry = service.resolver!.requireGeometryForEdgeId(edge.id);

        final segment = service.edgeGeometry(edge);

        if (geometry.canRenderNetwork) {
          expect(segment, isNotNull);
          expect(segment!.points, geometry.coordinates);
          expect(segment.isWalking, isTrue);
        } else {
          expect(segment, isNull);
        }

        checked++;
      }

      expect(checked, 3654);
    });

    test('14 - Walking network distance excludes connectors', () {
      final segment = service.edgeGeometry(graph.edges['TR000993']!)!;

      final geometry = service.resolver!.requireGeometryForEdgeId('TR000993');

      expect(segment.distanceKm, closeTo(geometry.networkDistanceKm, 1e-9));

      expect(geometry.candidateDistanceKm, greaterThan(segment.distanceKm));
    });
  });

  // ========================================================
  // GROUP D - CONNECTORS
  // ========================================================

  group('D - Connector geometry', () {
    test('15 - Access source connector is available', () {
      final segments = service.edgeConnectorSegments(graph.edges['TR000993']!);

      expect(segments.length, 1);
      expect(segments.single.isConnector, isTrue);
    });

    test('16 - Egress target connector is available', () {
      final segments = service.edgeConnectorSegments(graph.edges['TR000998']!);

      expect(segments.length, 1);
      expect(segments.single.isConnector, isTrue);
    });

    test('17 - Connector geometry remains unverified', () {
      final segments = service.connectorSegments(route);

      expect(segments, isNotEmpty);

      for (final segment in segments) {
        expect(segment.fieldVerified, isFalse);
        expect(segment.geometrySource, 'unverified_snap_connector');

        expect(segment.isConnector, isTrue);
        expect(segment.isWalking, isFalse);
        expect(segment.isNetworkGeometry, isFalse);
      }
    });

    test('18 - Ride edges do not create snap connectors', () {
      for (final edge in graph.edges.values) {
        if (!edge.isRide) continue;

        expect(service.edgeConnectorSegments(edge), isEmpty);
      }
    });

    test('19 - Connector points match stored components', () {
      final edge = graph.edges['TR000993']!;

      final geometry = service.resolver!.requireGeometryForEdgeId(edge.id);

      final segments = service.edgeConnectorSegments(edge);

      expect(segments.single.points, geometry.sourceConnector);

      expect(segments.single.distanceKm, greaterThan(0));
    });
  });

  // ========================================================
  // GROUP E - REFERENCE ROUTE
  // ========================================================

  group('E - Reference route geometry', () {
    test('20 - Reference route found', () {
      expect(route.found, isTrue);
      expect(route.routeIds, ['03']);
    });

    test('21 - Reference graph weights preserved', () {
      expect(route.distanceKm, closeTo(3.101123, 1e-6));

      expect(route.timeMinutes, closeTo(16.766898, 1e-6));

      expect(route.fareGeneralIdr, 5000);
      expect(route.transferCount, 0);
    });

    test('22 - Route contains two ride network segments', () {
      final segments = service.rideSegments(route);

      expect(segments.length, 2);

      expect(segments.map((segment) => segment.geometryId).toList(), [
        'TR000616',
        'TR000617',
      ]);
    });

    test('23 - Route contains two walking network segments', () {
      final segments = service.walkingSegments(route);

      expect(segments.length, 2);

      expect(segments.map((segment) => segment.geometryId).toList(), [
        'TR000993',
        'TR000998',
      ]);
    });

    test('24 - Route bounds include network coordinates', () {
      final points = service.routePoints(route);

      expect(points.length, greaterThan(86));

      final origin = service.locationPoint('N065')!;
      final destination = service.locationPoint('N043')!;

      expect(points.first.latitude, closeTo(origin.latitude, 1e-6));

      expect(points.first.longitude, closeTo(origin.longitude, 1e-6));

      expect(points.last.latitude, closeTo(destination.latitude, 1e-6));

      expect(points.last.longitude, closeTo(destination.longitude, 1e-6));

      for (final point in points) {
        expect(point.latitude, inInclusiveRange(-7, -6));
        expect(point.longitude, inInclusiveRange(106, 107));
      }
    });

    test('25 - Activity points do not become route lines', () {
      final boarding = graph.edges['TR000215']!;
      final alighting = graph.edges['TR000220']!;

      expect(service.edgeGeometry(boarding), isNull);
      expect(service.edgeGeometry(alighting), isNull);

      expect(service.routeSegments(route).length, 4);
      expect(service.connectorSegments(route).length, 2);
    });
  });

  // ========================================================
  // GROUP F - TRAFFIC GEOMETRY
  // ========================================================

  group('F - Traffic geometry', () {
    test('26 - Null scenario has no traffic overlay', () {
      expect(service.trafficSegments(null), isEmpty);
    });

    test('27 - Normal scenario has no traffic overlay', () {
      expect(service.trafficSegments(graph.trafficScenarios['S00']), isEmpty);
    });

    test('28 - Congestion geometry is deduplicated', () {
      for (final id in ['S01', 'S02', 'S03', 'S04']) {
        final segments = service.trafficSegments(graph.trafficScenarios[id]);

        expect(segments.length, 2, reason: id);

        expect(segments.map((segment) => segment.geometryId).toSet(), {
          'TR000616',
          'TR000617',
        });
      }
    });

    test('29 - Closure retains two road geometries', () {
      final scenario = graph.trafficScenarios['S05']!;

      final segments = service.trafficSegments(scenario);

      expect(scenario.closed, isTrue);
      expect(scenario.effectiveAffectedEdgeIds.length, 4);
      expect(segments.length, 2);

      expect(segments.map((segment) => segment.geometryId).toSet(), {
        'TR000616',
        'TR000617',
      });
    });

    test('30 - Traffic overlay uses full road coordinates', () {
      final segments = service.trafficSegments(graph.trafficScenarios['S04']);

      final byId = {
        for (final segment in segments) segment.geometryId: segment,
      };

      expect(byId['TR000616']!.points.length, 86);
      expect(byId['TR000617']!.points.length, 5);

      for (final segment in segments) {
        expect(segment.isNetworkGeometry, isTrue);
        expect(segment.isLegacyGeometry, isFalse);
      }
    });
  });

  // ========================================================
  // GROUP G - LEGACY COMPATIBILITY
  // ========================================================

  group('G - Legacy compatibility', () {
    test('31 - Legacy dataset remains version 1.0.0', () {
      expect(legacy.datasetVersion, '1.0.0');
      expect(legacy.edges.length, 4408);
    });

    test('32 - Legacy service does not require resolver', () {
      expect(legacyService.usesNetworkGeometry, isFalse);
      expect(legacyService.resolver, isNull);
    });

    test('33 - Legacy ride retains straight-line geometry', () {
      final segment = legacyService.edgeGeometry(legacy.edges['TR000616']!)!;

      expect(segment.points.length, 2);
      expect(segment.isLegacyGeometry, isTrue);
      expect(segment.isNetworkGeometry, isFalse);
    });

    test('34 - Legacy route has no snap connectors', () {
      expect(legacyRoute.found, isTrue);

      expect(legacyService.connectorSegments(legacyRoute), isEmpty);
    });

    test('35 - Legacy route metrics remain unchanged', () {
      expect(legacyRoute.distanceKm, closeTo(2.749293, 1e-6));

      expect(legacyRoute.timeMinutes, closeTo(11.489446, 1e-6));

      expect(legacyRoute.fareGeneralIdr, 5000);
      expect(legacyRoute.routeIds, ['03']);
    });
  });
}
