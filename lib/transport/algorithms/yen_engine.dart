import '../models/dynamic_traffic_plan.dart';
import '../models/graph_edge.dart';
import '../models/route_result.dart';
import '../models/traffic_scenario.dart';
import '../repositories/graph_repository.dart';

import 'min_priority_queue.dart';
import 'traffic_engine.dart';

class _Candidate {
  final List<String> nodes;
  final List<GraphEdge> edges;
  final double cost;

  const _Candidate(this.nodes, this.edges, this.cost);

  String get key => nodes.join('|');
}

class YenEngine {
  final GraphRepository repository;

  const YenEngine(this.repository);

  double _cost(List<GraphEdge> edges, OptimizationObjective objective) {
    return edges.fold<double>(0, (sum, edge) => sum + edge.cost(objective));
  }

  Map<String, List<GraphEdge>> _buildAdjacency({
    TrafficScenario? scenario,
    DynamicTrafficPlan? trafficPlan,
  }) {
    final baseAdjacency = repository.adjacency;
    final hasDynamic = trafficPlan != null && !trafficPlan.isNormal;
    final hasStatic =
        trafficPlan == null &&
        scenario != null &&
        (scenario.closed || scenario.factor != 1.0);

    if (!hasDynamic && !hasStatic) {
      return baseAdjacency;
    }

    final traffic = TrafficEngine(repository);
    final overlay = <String, List<GraphEdge>>{};

    for (final entry in baseAdjacency.entries) {
      final original = entry.value;
      List<GraphEdge>? modified;

      for (var i = 0; i < original.length; i++) {
        final edge = original[i];
        final adjusted = traffic.adjustEdge(
          edge,
          scenario: scenario,
          trafficPlan: trafficPlan,
        );

        if (adjusted == null || !identical(adjusted, edge)) {
          modified ??= original.sublist(0, i);
        }

        if (modified != null && adjusted != null) {
          modified.add(adjusted);
        }
      }

      if (modified != null) {
        overlay[entry.key] = modified;
      }
    }

    if (overlay.isEmpty) {
      return baseAdjacency;
    }

    return {...baseAdjacency, ...overlay};
  }

  _Candidate? _shortestPath({
    required Map<String, List<GraphEdge>> adjacency,
    required String start,
    required String goal,
    required OptimizationObjective objective,
    Set<String> blockedNodes = const {},
    Set<String> blockedEdges = const {},
    void Function(int expanded)? onExpanded,
  }) {
    if (blockedNodes.contains(start) || blockedNodes.contains(goal)) {
      return null;
    }

    final queue = MinPriorityQueue<String>();
    final costs = <String, double>{start: 0};
    final previous = <String, GraphEdge>{};
    final settled = <String>{};
    var expanded = 0;

    queue.add(start, 0);

    while (queue.isNotEmpty) {
      final entry = queue.removeMin();
      final current = entry.value;

      if (entry.priority > (costs[current] ?? double.infinity)) {
        continue;
      }

      if (!settled.add(current)) {
        continue;
      }

      expanded++;

      if (current == goal) {
        onExpanded?.call(expanded);
        final reversed = <GraphEdge>[];
        var cursor = goal;

        while (cursor != start) {
          final edge = previous[cursor];

          if (edge == null) {
            return null;
          }

          reversed.add(edge);
          cursor = edge.sourceNodeId;
        }

        final edges = reversed.reversed.toList();

        return _Candidate(
          [start, ...edges.map((edge) => edge.targetNodeId)],
          edges,
          entry.priority,
        );
      }

      final outgoing = adjacency[current];
      if (outgoing == null) {
        continue;
      }

      final baseCost = entry.priority;
      for (var i = 0; i < outgoing.length; i++) {
        final edge = outgoing[i];
        final next = edge.targetNodeId;

        if (blockedEdges.contains(edge.id) ||
            blockedNodes.contains(next) ||
            settled.contains(next)) {
          continue;
        }

        final nextCost = baseCost + edge.cost(objective);

        if (nextCost < (costs[next] ?? double.infinity)) {
          costs[next] = nextCost;
          previous[next] = edge;

          queue.add(next, nextCost);
        }
      }
    }

    onExpanded?.call(expanded);
    return null;
  }

  bool _samePrefixRange(List<String> nodes, List<String> other, int length) {
    if (nodes.length < length || other.length < length) {
      return false;
    }

    for (var i = 0; i < length; i++) {
      if (nodes[i] != other[i]) {
        return false;
      }
    }

    return true;
  }

  static String routeSignature(List<GraphEdge> edges) {
    return edges
        .where((edge) => edge.isBoarding)
        .map((edge) => '${edge.routeId}:${edge.direction}')
        .join('|');
  }

  static bool validJourney(List<GraphEdge> edges) {
    var riding = false;
    var rideCount = 0;
    var totalRideCount = 0;

    for (final edge in edges) {
      if (edge.isBoarding) {
        if (riding) {
          return false;
        }

        riding = true;
        rideCount = 0;
      } else if (edge.isRide) {
        if (!riding) {
          return false;
        }

        rideCount++;
        totalRideCount++;
      } else if (edge.isAlighting) {
        if (!riding || rideCount == 0) {
          return false;
        }

        riding = false;
      } else if (riding) {
        return false;
      }
    }

    return !riding && totalRideCount > 0;
  }

  List<RouteResult> search({
    required String originId,
    required String destinationId,
    OptimizationObjective objective = OptimizationObjective.time,
    TrafficScenario? scenario,
    DynamicTrafficPlan? trafficPlan,
    int maxAlternatives = 3,
    int maxCandidates = 300,
  }) {
    final origin = repository.getLocation(originId);
    final destination = repository.getLocation(destinationId);

    if (origin == null ||
        destination == null ||
        originId == destinationId ||
        !origin.transportCovered ||
        !destination.transportCovered ||
        maxAlternatives <= 0 ||
        maxCandidates <= 0) {
      return const [];
    }

    final stopwatch = Stopwatch()..start();

    final start = origin.originNodeId;
    final goal = destination.destinationNodeId;
    final adjacency = _buildAdjacency(
      scenario: scenario,
      trafficPlan: trafficPlan,
    );

    var totalExpandedNodes = 0;

    final first = _shortestPath(
      adjacency: adjacency,
      start: start,
      goal: goal,
      objective: objective,
      onExpanded: (expanded) => totalExpandedNodes += expanded,
    );

    if (first == null) {
      return const [];
    }

    final accepted = <_Candidate>[];
    final results = <RouteResult>[];

    final candidateQueue = MinPriorityQueue<_Candidate>();

    final knownPaths = <String>{first.key};
    final signatures = <String>{};
    final blockedNodes = <String>{};
    final blockedEdges = <String>{};

    var current = first;

    for (var checked = 0; checked < maxCandidates; checked++) {
      accepted.add(current);

      final signature = routeSignature(current.edges);

      if (validJourney(current.edges) && signatures.add(signature)) {
        results.add(
          RouteResult(
            algorithm: 'Yen',
            objective: objective,
            originId: originId,
            destinationId: destinationId,
            found: true,
            path: current.nodes,
            edges: current.edges,
            totalCost: current.cost,
            expandedNodes: totalExpandedNodes,
            executionTimeMs: stopwatch.elapsedMicroseconds / 1000,
          ),
        );

        if (results.length >= maxAlternatives) {
          break;
        }
      }

      blockedNodes.clear();
      final currentNodes = current.nodes;
      final currentEdges = current.edges;

      for (var i = 0; i < currentNodes.length - 1; i++) {
        final prefixLen = i + 1;
        blockedEdges.clear();

        for (var p = 0; p < accepted.length; p++) {
          final path = accepted[p];
          if (path.edges.length > i &&
              _samePrefixRange(path.nodes, currentNodes, prefixLen)) {
            blockedEdges.add(path.edges[i].id);
          }
        }

        final spur = _shortestPath(
          adjacency: adjacency,
          start: currentNodes[i],
          goal: goal,
          objective: objective,
          blockedNodes: blockedNodes,
          blockedEdges: blockedEdges,
          onExpanded: (expanded) => totalExpandedNodes += expanded,
        );

        if (spur != null) {
          final spurRoot = currentNodes[i];
          var hasCycle = false;
          for (var j = 1; j < spur.nodes.length; j++) {
            final spurNode = spur.nodes[j];
            if (spurNode == spurRoot || blockedNodes.contains(spurNode)) {
              hasCycle = true;
              break;
            }
          }

          if (!hasCycle) {
            final combinedNodes = <String>[
              ...currentNodes.take(prefixLen),
              ...spur.nodes.skip(1),
            ];
            final combinedEdges = <GraphEdge>[
              ...currentEdges.take(i),
              ...spur.edges,
            ];

            final candidate = _Candidate(
              combinedNodes,
              combinedEdges,
              _cost(combinedEdges, objective),
            );

            if (knownPaths.add(candidate.key)) {
              candidateQueue.add(candidate, candidate.cost);
            }
          }
        }

        blockedNodes.add(currentNodes[i]);
      }

      if (candidateQueue.isEmpty) {
        break;
      }

      current = candidateQueue.removeMin().value;
    }

    stopwatch.stop();

    return List.unmodifiable(results);
  }
}
