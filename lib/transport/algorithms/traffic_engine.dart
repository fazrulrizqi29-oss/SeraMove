import '../models/dynamic_traffic_plan.dart';
import '../models/graph_edge.dart';
import '../models/traffic_scenario.dart';
import '../repositories/graph_repository.dart';

class TrafficEngine {
  final GraphRepository repository;

  const TrafficEngine(this.repository);

  GraphEdge _copyWithTraffic(
    GraphEdge edge, {
    required double congestionFactor,
    required double costTime,
  }) {
    return GraphEdge(
      id: edge.id,
      sourceNodeId: edge.sourceNodeId,
      targetNodeId: edge.targetNodeId,
      edgeType: edge.edgeType,
      routeId: edge.routeId,
      direction: edge.direction,
      distanceKm: edge.distanceKm,
      normalTimeMinutes: edge.normalTimeMinutes,
      fareGeneralIdr: edge.fareGeneralIdr,
      fareStudentIdr: edge.fareStudentIdr,
      boardingCount: edge.boardingCount,
      congestionFactor: congestionFactor,
      sourceEdgeId: edge.sourceEdgeId,
      originalEdgeId: edge.originalEdgeId,
      geometryEdgeId: edge.geometryEdgeId,
      originalSourceNodeId: edge.originalSourceNodeId,
      originalTargetNodeId: edge.originalTargetNodeId,
      stateTransition: edge.stateTransition,
      validationStatus: edge.validationStatus,
      costDistance: edge.costDistance,
      costTime: costTime,
      costFare: edge.costFare,
    );
  }

  GraphEdge? adjustEdge(
    GraphEdge edge, {
    TrafficScenario? scenario,
    DynamicTrafficPlan? trafficPlan,
  }) {
    if (trafficPlan != null) {
      if (trafficPlan.isNormal) {
        return edge;
      }

      if (!edge.isRide || !trafficPlan.affectsEdge(edge.id)) {
        return edge;
      }

      if (trafficPlan.closesEdge(edge.id)) {
        return null;
      }

      final effectiveFactor = trafficPlan.factorForEdge(edge.id);

      if (effectiveFactor == 1.0) {
        return edge;
      }

      return _copyWithTraffic(
        edge,
        congestionFactor: effectiveFactor,
        costTime: trafficPlan.adjustedTime(edge),
      );
    }

    if (scenario == null ||
        !scenario.effectiveAffectedEdgeIds.contains(edge.id) ||
        !edge.isRide) {
      return edge;
    }

    if (scenario.closed) {
      return null;
    }

    if (scenario.factor == 1.0) {
      return edge;
    }

    return _copyWithTraffic(
      edge,
      congestionFactor: scenario.factor,
      costTime: edge.normalTimeMinutes * scenario.factor,
    );
  }

  Iterable<GraphEdge> outgoingEdges(
    String nodeId, {
    TrafficScenario? scenario,
    DynamicTrafficPlan? trafficPlan,
  }) sync* {
    for (final edge in repository.outgoingEdges(nodeId)) {
      final adjusted = adjustEdge(
        edge,
        scenario: scenario,
        trafficPlan: trafficPlan,
      );

      if (adjusted != null) {
        yield adjusted;
      }
    }
  }
}
