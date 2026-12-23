import 'package:transit_route_optimizer/transport/models/dynamic_traffic_plan.dart';
import 'package:transit_route_optimizer/transport/models/dynamic_traffic_map_segment.dart';

import 'graph_geometry_resolver.dart';

import 'package:latlong2/latlong.dart';

import '../models/graph_edge.dart';
import '../models/route_result.dart';
import '../models/traffic_scenario.dart';
import '../repositories/graph_repository.dart';

class RouteGeometrySegment {
  final String edgeId;
  final String edgeType;
  final String? routeId;
  final List<LatLng> points;
  final double distanceKm;

  final String? geometryId;
  final String geometrySource;
  final bool isConnector;
  final bool fieldVerified;

  RouteGeometrySegment({
    required this.edgeId,
    required this.edgeType,
    required this.routeId,
    required List<LatLng> points,
    required this.distanceKm,
    this.geometryId,
    this.geometrySource = 'legacy_straight_line',
    this.isConnector = false,
    this.fieldVerified = false,
  }) : points = List.unmodifiable(points);

  bool get isRide => edgeType == 'ride';

  bool get isWalking =>
      !isConnector &&
      (edgeType == 'access' || edgeType == 'egress' || edgeType == 'transfer');

  bool get isNetworkGeometry => geometryId != null && !isConnector;

  bool get isLegacyGeometry => geometrySource == 'legacy_straight_line';

  bool get hasGeometry {
    if (points.length < 2) {
      return false;
    }

    return points
        .skip(1)
        .any(
          (point) =>
              point.latitude != points.first.latitude ||
              point.longitude != points.first.longitude,
        );
  }
}

class RouteGeometryService {
  List<DynamicTrafficMapSegment> dynamicTrafficSegments(
    DynamicTrafficPlan? plan,
  ) {
    if (plan == null || plan.isNormal) {
      return const [];
    }

    final activeResolver = resolver;

    if (activeResolver == null) {
      throw StateError('Dynamic traffic requires network geometry.');
    }

    final selectedIds = plan.selectedGeometryIds.toSet();
    final seen = <String>{};
    final segments = <DynamicTrafficMapSegment>[];

    for (final affected in plan.affectedGeometries) {
      if (!seen.add(affected.geometryId)) {
        continue;
      }

      final geometry = activeResolver.geometryRepository.requireGeometry(
        affected.geometryId,
      );

      if (!geometry.isRide ||
          !geometry.isLineString ||
          !geometry.canRenderNetwork) {
        throw StateError('Invalid traffic geometry: ${affected.geometryId}');
      }

      final factor = plan.isClosure
          ? null
          : 1.0 + affected.affectedRatio * (plan.scenario.factor - 1.0);

      segments.add(
        DynamicTrafficMapSegment(
          geometryId: affected.geometryId,
          routeId: affected.routeId,
          direction: affected.direction,
          points: geometry.coordinates,
          affectedRatio: affected.affectedRatio,
          effectiveFactor: factor,
          closed: plan.isClosure,
          isSelectedSeed: selectedIds.contains(affected.geometryId),
        ),
      );
    }

    return List.unmodifiable(segments);
  }

  final GraphRepository repository;

  final GraphGeometryResolver? resolver;

  const RouteGeometryService(this.repository, {this.resolver});

  static Future<RouteGeometryService> load(GraphRepository repository) async {
    if (!repository.supportsGeometry) {
      return RouteGeometryService(repository);
    }

    final resolver = await GraphGeometryResolver.load(
      graphRepository: repository,
    );

    return RouteGeometryService(repository, resolver: resolver);
  }

  bool get usesNetworkGeometry =>
      repository.supportsGeometry && resolver != null;

  GraphGeometryResolver _requireResolver() {
    final current = resolver;

    if (current == null) {
      throw StateError('Network geometry resolver has not been initialized');
    }

    if (!identical(current.graphRepository, repository)) {
      throw StateError('Graph repository and geometry resolver mismatch');
    }

    return current;
  }

  LatLng? nodePoint(String nodeId) {
    final node = repository.getNode(nodeId);

    if (node == null) {
      return null;
    }

    return LatLng(node.latitude, node.longitude);
  }

  LatLng? locationPoint(String locationId) {
    final location = repository.getLocation(locationId);

    if (location == null) {
      return null;
    }

    return LatLng(location.latitude, location.longitude);
  }

  RouteGeometrySegment? edgeGeometry(GraphEdge edge) {
    if (repository.supportsGeometry) {
      final geometry = _requireResolver().requireGeometryForEdgeId(edge.id);

      final original = repository.edges[edge.id]!;

      if (original.sourceNodeId != edge.sourceNodeId ||
          original.targetNodeId != edge.targetNodeId ||
          original.edgeType != edge.edgeType) {
        throw StateError('Graph edge identity mismatch: ${edge.id}');
      }

      if (!geometry.canRenderNetwork) {
        return null;
      }

      return RouteGeometrySegment(
        edgeId: edge.id,
        edgeType: edge.edgeType,
        routeId: edge.routeId,
        points: geometry.coordinates,
        distanceKm: geometry.networkDistanceKm,
        geometryId: geometry.edgeId,
        geometrySource: geometry.geometrySource,
        fieldVerified: geometry.fieldVerified,
      );
    }

    final source = nodePoint(edge.sourceNodeId);
    final target = nodePoint(edge.targetNodeId);

    if (source == null || target == null) {
      return null;
    }

    return RouteGeometrySegment(
      edgeId: edge.id,
      edgeType: edge.edgeType,
      routeId: edge.routeId,
      points: [source, target],
      distanceKm: edge.distanceKm,
    );
  }

  List<RouteGeometrySegment> edgeConnectorSegments(GraphEdge edge) {
    if (!repository.supportsGeometry) {
      return const [];
    }

    final geometry = _requireResolver().requireGeometryForEdgeId(edge.id);

    final original = repository.edges[edge.id]!;

    if (original.sourceNodeId != edge.sourceNodeId ||
        original.targetNodeId != edge.targetNodeId ||
        original.edgeType != edge.edgeType) {
      throw StateError('Connector edge identity mismatch: ${edge.id}');
    }

    final segments = <RouteGeometrySegment>[];
    const distance = Distance();

    void addConnector(List<LatLng> points) {
      if (points.length < 2) return;

      var meters = 0.0;

      for (var i = 1; i < points.length; i++) {
        meters += distance.as(LengthUnit.Meter, points[i - 1], points[i]);
      }

      final segment = RouteGeometrySegment(
        edgeId: edge.id,
        edgeType: edge.edgeType,
        routeId: edge.routeId,
        points: points,
        distanceKm: meters / 1000,
        geometryId: geometry.edgeId,
        geometrySource: 'unverified_snap_connector',
        isConnector: true,
        fieldVerified: false,
      );

      if (segment.hasGeometry) {
        segments.add(segment);
      }
    }

    if (geometry.hasSourceConnector) {
      addConnector(geometry.sourceConnector);
    }

    if (geometry.hasTargetConnector) {
      addConnector(geometry.targetConnector);
    }

    return List.unmodifiable(segments);
  }

  List<RouteGeometrySegment> connectorSegments(RouteResult route) {
    if (!route.found) return const [];

    return List.unmodifiable(route.edges.expand(edgeConnectorSegments));
  }

  List<RouteGeometrySegment> routeSegments(RouteResult route) {
    if (!route.found) {
      return const [];
    }

    final segments = <RouteGeometrySegment>[];

    for (final edge in route.edges) {
      final segment = edgeGeometry(edge);

      if (segment != null && segment.hasGeometry) {
        segments.add(segment);
      }
    }

    return List.unmodifiable(segments);
  }

  List<RouteGeometrySegment> rideSegments(RouteResult route) {
    return List.unmodifiable(
      routeSegments(route).where((segment) => segment.isRide),
    );
  }

  List<RouteGeometrySegment> walkingSegments(RouteResult route) {
    return List.unmodifiable(
      routeSegments(route).where((segment) => segment.isWalking),
    );
  }

  List<LatLng> routePoints(RouteResult route) {
    if (repository.supportsGeometry) {
      if (!route.found) return const [];

      final current = _requireResolver();
      final points = <LatLng>[];

      void append(Iterable<LatLng> values) {
        for (final point in values) {
          if (points.isEmpty ||
              points.last.latitude != point.latitude ||
              points.last.longitude != point.longitude) {
            points.add(point);
          }
        }
      }

      for (final edge in route.edges) {
        final geometry = current.requireGeometryForEdgeId(edge.id);

        append(geometry.sourceConnector);
        append(geometry.coordinates);
        append(geometry.targetConnector);
      }

      return List.unmodifiable(points);
    }

    if (!route.found) {
      return const [];
    }

    final points = <LatLng>[];

    for (final nodeId in route.path) {
      final point = nodePoint(nodeId);

      if (point == null) {
        continue;
      }

      if (points.isEmpty ||
          points.last.latitude != point.latitude ||
          points.last.longitude != point.longitude) {
        points.add(point);
      }
    }

    return List.unmodifiable(points);
  }

  List<({LatLng point, String nodeId})> transferPointItems(RouteResult route) {
    if (!route.found) {
      return const [];
    }

    final items = <({LatLng point, String nodeId})>[];
    var boardingCount = 0;

    for (final edge in route.edges) {
      if (!edge.isBoarding) {
        continue;
      }

      boardingCount++;

      if (boardingCount > 1) {
        final point = nodePoint(edge.sourceNodeId);

        if (point != null) {
          items.add((point: point, nodeId: edge.sourceNodeId));
        }
      }
    }

    return List.unmodifiable(items);
  }

  List<LatLng> transferPoints(RouteResult route) {
    return List.unmodifiable(
      transferPointItems(route).map((item) => item.point),
    );
  }

  List<RouteGeometrySegment> trafficSegments(TrafficScenario? scenario) {
    if (scenario == null) {
      return const [];
    }

    if (!scenario.closed && scenario.factor == 1.0) {
      return const [];
    }

    final segments = <RouteGeometrySegment>[];

    final seenGeometryIds = <String>{};

    final affectedIds = repository.supportsGeometry
        ? scenario.effectiveAffectedEdgeIds
        : scenario.affectedEdgeIds;

    for (final edgeId in affectedIds) {
      final edge = repository.getEdge(edgeId);

      if (edge == null || !edge.isRide) {
        continue;
      }

      if (repository.supportsGeometry) {
        final geometry = _requireResolver().requireGeometryForEdgeId(edge.id);

        if (!seenGeometryIds.add(geometry.edgeId)) {
          continue;
        }
      }

      final segment = edgeGeometry(edge);

      if (segment != null && segment.hasGeometry) {
        segments.add(segment);
      }
    }

    return List.unmodifiable(segments);
  }
}
