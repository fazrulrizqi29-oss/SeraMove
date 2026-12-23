import '../models/dynamic_traffic_plan.dart';
import '../models/graph_edge.dart';
import '../models/traffic_scenario.dart';
import 'traffic_engine.dart';
import '../models/route_result.dart';
import '../repositories/graph_repository.dart';
import 'min_priority_queue.dart';

class UcsEngine {
  final GraphRepository repository;

  const UcsEngine(this.repository);

  RouteResult search({
    required String originId,
    required String destinationId,
    OptimizationObjective objective = OptimizationObjective.distance,
    TrafficScenario? scenario,
    DynamicTrafficPlan? trafficPlan,
  }) {
    final stopwatch = Stopwatch()..start();

    var expandedNodes = 0;

    RouteResult failure(String reason) {
      stopwatch.stop();

      return RouteResult(
        algorithm: 'UCS',
        objective: objective,
        originId: originId,
        destinationId: destinationId,
        found: false,
        path: const [],
        edges: const [],
        totalCost: double.infinity,
        expandedNodes: expandedNodes,
        executionTimeMs: stopwatch.elapsedMicroseconds / 1000,
        failureReason: reason,
      );
    }

    final origin = repository.getLocation(originId);
    final destination = repository.getLocation(destinationId);

    if (origin == null || destination == null) {
      return failure('LOCATION_NOT_FOUND');
    }

    if (originId == destinationId) {
      return failure('SAME_ORIGIN_DESTINATION');
    }

    if (!origin.transportCovered || !destination.transportCovered) {
      return failure('LOCATION_NOT_COVERED');
    }

    final start = origin.originNodeId;
    final goal = destination.destinationNodeId;

    final traffic = TrafficEngine(repository);
    final frontier = MinPriorityQueue<String>();

    final bestCost = <String, double>{start: 0};

    final previousEdge = <String, GraphEdge>{};
    final settled = <String>{};

    frontier.add(start, 0);

    while (frontier.isNotEmpty) {
      final entry = frontier.removeMin();

      final current = entry.value;
      final currentCost = entry.priority;

      if (currentCost > (bestCost[current] ?? double.infinity)) {
        continue;
      }

      if (!settled.add(current)) {
        continue;
      }

      expandedNodes++;

      if (current == goal) {
        final reversedEdges = <GraphEdge>[];

        var cursor = goal;

        while (cursor != start) {
          final edge = previousEdge[cursor];

          if (edge == null) {
            return failure('PATH_RECONSTRUCTION_FAILED');
          }

          reversedEdges.add(edge);
          cursor = edge.sourceNodeId;
        }

        final pathEdges = reversedEdges.reversed.toList();

        final path = <String>[
          start,
          ...pathEdges.map((edge) => edge.targetNodeId),
        ];

        stopwatch.stop();

        return RouteResult(
          algorithm: 'UCS',
          objective: objective,
          originId: originId,
          destinationId: destinationId,
          found: true,
          path: path,
          edges: pathEdges,
          totalCost: currentCost,
          expandedNodes: expandedNodes,
          executionTimeMs: stopwatch.elapsedMicroseconds / 1000,
        );
      }

      for (final edge in traffic.outgoingEdges(
        current,
        scenario: scenario,
        trafficPlan: trafficPlan,
      )) {
        final next = edge.targetNodeId;

        if (settled.contains(next)) {
          continue;
        }

        final newCost = currentCost + edge.cost(objective);

        final oldCost = bestCost[next] ?? double.infinity;

        if (newCost < oldCost) {
          bestCost[next] = newCost;
          previousEdge[next] = edge;

          frontier.add(next, newCost);
        }
      }
    }

    return failure('ROUTE_NOT_FOUND');
  }
}
