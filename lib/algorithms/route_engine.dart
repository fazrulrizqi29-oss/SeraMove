import 'dart:math';

enum SearchAlgorithm { ucs, greedy }

class GraphNode {
  final String id;
  final String name;
  final String description;
  final double latitude;
  final double longitude;

  const GraphNode({
    required this.id,
    required this.name,
    required this.description,
    required this.latitude,
    required this.longitude,
  });
}

class GraphEdge {
  final String from;
  final String to;
  final double distance;

  const GraphEdge({
    required this.from,
    required this.to,
    required this.distance,
  });
}

enum NodeStepStatus { frontier, processing, visited }

class NodeCalculationRow {
  final String nodeId;
  final String nodeName;
  final double gCost;
  final double hCost;
  final double fCost;
  final NodeStepStatus status;

  const NodeCalculationRow({
    required this.nodeId,
    required this.nodeName,
    required this.gCost,
    required this.hCost,
    required this.fCost,
    required this.status,
  });

  String get statusLabel {
    switch (status) {
      case NodeStepStatus.frontier:
        return 'Frontier';
      case NodeStepStatus.processing:
        return 'Sedang Diproses';
      case NodeStepStatus.visited:
        return 'Visited';
    }
  }
}

class SearchStep {
  final String currentNodeId;
  final List<String> visitedIds;
  final List<String> frontierIds;
  final List<GraphEdge> currentEdges;
  final List<GraphEdge> exploredEdges;
  final List<NodeCalculationRow> tableRows;
  final double currentCost;
  final double heuristicValue;
  final double priorityValue;

  const SearchStep({
    required this.currentNodeId,
    required this.visitedIds,
    required this.frontierIds,
    this.currentEdges = const [],
    required this.exploredEdges,
    this.tableRows = const [],
    required this.currentCost,
    required this.heuristicValue,
    this.priorityValue = 0,
  });
}

class RouteResult {
  final String algorithm;
  final List<GraphNode> path;
  final double totalDistance;
  final int visitedCount;
  final List<String> searchOrder;
  final List<SearchStep> steps;
  final int executionTimeMicros;

  const RouteResult({
    required this.algorithm,
    required this.path,
    required this.totalDistance,
    required this.visitedCount,
    required this.searchOrder,
    this.steps = const [],
    this.executionTimeMicros = 0,
  });

    int? get travelTimeMinutes {
    if (path.isEmpty) return null;

    const travelTimes = <String, int>{
      'RAU-ALN': 11,
      'RAU-RSK': 8,
      'RAU-STY': 9,
      'ALN-RSK': 3,
      'ALN-KKL': 3,
      'KKL-RSK': 3,
      'KKL-PAS': 3,
      'RSK-RSB': 4,
      'RSK-MCD': 5,
      'RSB-PAS': 3,
      'RSB-MCD': 4,
      'MCD-STY': 3,
      'MCD-MOS': 7,
      'STY-MOS': 6,
    };

    int totalMinutes = 0;

    for (int i = 0; i < path.length - 1; i++) {
      final from = path[i].id;
      final to = path[i + 1].id;

      final duration =
          travelTimes['$from-$to'] ??
          travelTimes['$to-$from'];

      if (duration == null) return null;

      totalMinutes += duration;
    }

    return totalMinutes;
  }

  String get travelTimeLabel {
    final minutes = travelTimeMinutes;

    if (minutes == null) {
      return 'Tidak tersedia';
    }

    return '$minutes menit';
  }

  bool get found => path.isNotEmpty;
}

class RouteEngine {
  static const String weightDisclaimer =
      'Bobot jarak (km) menggunakan data jarak jalan Google Maps yang diberikan pengguna.';

  static const List<GraphNode> nodes = [
    GraphNode(
      id: 'RAU',
      name: "Pasar Induk Rau",
      description: "Pasar Induk Rau, Kota Serang",
      latitude: -6.109831133735144,
      longitude: 106.16783012072042,
    ),
    GraphNode(
      id: 'ALN',
      name: "Alun-Alun Kota Serang",
      description: "Alun-Alun Kota Serang, Kota Serang",
      latitude: -6.117121180734502,
      longitude: 106.15241378594565,
    ),
    GraphNode(
      id: 'MCD',
      name: "McDonald's Serang",
      description: "McDonald's Serang, Kota Serang",
      latitude: -6.119991878554242,
      longitude: 106.17158932883537,
    ),
    GraphNode(
      id: 'KKL',
      name: "Kampung Kecil Serang",
      description: "Kampung Kecil Serang, Kota Serang",
      latitude: -6.122542020708274,
      longitude: 106.15695581534149,
    ),
    GraphNode(
      id: 'MOS',
      name: "Mall of Serang",
      description: "Mall of Serang, Kota Serang",
      latitude: -6.118888384341605,
      longitude: 106.18252130184764,
    ),
    GraphNode(
      id: 'RSB',
      name: "Rumah Sakit Budi Asih",
      description: "Rumah Sakit Budi Asih, Kota Serang",
      latitude: -6.121774014602059,
      longitude: 106.16554648040274,
    ),
    GraphNode(
      id: 'RSK',
      name: "RS Kencana Serang",
      description: "RS Kencana Serang, Kota Serang",
      latitude: -6.117874406756677,
      longitude: 106.15987855895789,
    ),
    GraphNode(
      id: 'PAS',
      name: "Pengadilan Agama Serang",
      description: "Pengadilan Agama Serang, Kota Serang",
      latitude: -6.12598918106976,
      longitude: 106.16096519759185,
    ),
    GraphNode(
      id: 'STY',
      name: "Stadion Maulana Yusuf",
      description: "Stadion Maulana Yusuf, Kota Serang",
      latitude: -6.118349406993687,
      longitude: 106.17496928521899,
    ),
  ];

  // Estimasi jarak jalan dari OSRM.
  // Bobot jarak jalan (km) berdasarkan data Google Maps.
  static const List<GraphEdge> edges = [
    GraphEdge(from: 'RAU', to: 'ALN', distance: 3.00),
    GraphEdge(from: 'RAU', to: 'RSK', distance: 2.20),
    GraphEdge(from: 'RAU', to: 'STY', distance: 2.20),
    GraphEdge(from: 'ALN', to: 'RSK', distance: 0.90),
    GraphEdge(from: 'ALN', to: 'KKL', distance: 1.20),
    GraphEdge(from: 'KKL', to: 'RSK', distance: 0.70),
    GraphEdge(from: 'KKL', to: 'PAS', distance: 0.70),
    GraphEdge(from: 'RSK', to: 'RSB', distance: 0.85),
    GraphEdge(from: 'RSK', to: 'MCD', distance: 1.30),
    GraphEdge(from: 'RSB', to: 'PAS', distance: 0.85),
    GraphEdge(from: 'RSB', to: 'MCD', distance: 1.00),
    GraphEdge(from: 'MCD', to: 'STY', distance: 0.55),
    GraphEdge(from: 'MCD', to: 'MOS', distance: 2.70),
    GraphEdge(from: 'STY', to: 'MOS', distance: 2.20),
  ];

  static GraphNode? findNode(String nameOrId) {
    final q = nameOrId.trim().toLowerCase();
    for (final node in nodes) {
      if (node.name.toLowerCase() == q ||
          node.id.toLowerCase() == q ||
          '${node.id} â€” ${node.name}'.toLowerCase() == q) {
        return node;
      }
    }
    return null;
  }

  static GraphNode findNodeById(String id) {
    return nodes.firstWhere((node) => node.id == id);
  }

  static Map<String, List<GraphEdge>> _buildGraph() {
    final graph = <String, List<GraphEdge>>{};

    for (final node in nodes) {
      graph[node.id] = [];
    }

    for (final edge in edges) {
      graph[edge.from]!.add(edge);
      graph[edge.to]!.add(
        GraphEdge(from: edge.to, to: edge.from, distance: edge.distance),
      );
    }

    return graph;
  }

  /// Geographic straight-line Haversine distance in kilometers.
  static double _heuristic(GraphNode a, GraphNode b) {
    const earthRadiusKm = 6371.0;
    final dLat = _degToRad(b.latitude - a.latitude);
    final dLon = _degToRad(b.longitude - a.longitude);
    final lat1 = _degToRad(a.latitude);
    final lat2 = _degToRad(b.latitude);

    final h =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2);
    return 2 * earthRadiusKm * atan2(sqrt(h), sqrt(1 - h));
  }

  static double _degToRad(double deg) => deg * pi / 180.0;

  static RouteResult search({
    required String origin,
    required String destination,
    required SearchAlgorithm algorithm,
  }) {
    final stopwatch = Stopwatch()..start();
    final start = findNode(origin);
    final goal = findNode(destination);
    final algorithmName = algorithm == SearchAlgorithm.ucs ? 'UCS' : 'Greedy';

    if (start == null || goal == null || start.id == goal.id) {
      stopwatch.stop();
      return RouteResult(
        algorithm: algorithmName,
        path: [],
        totalDistance: 0,
        visitedCount: 0,
        searchOrder: [],
        executionTimeMicros: stopwatch.elapsedMicroseconds,
      );
    }

    final graph = _buildGraph();
    final costs = <String, double>{start.id: 0};
    final parents = <String, String>{};
    final visited = <String>{};
    final searchOrder = <String>[];
    final discoveredOrder = <String>[start.id];
    final frontier = <String>[start.id];
    final exploredEdges = <GraphEdge>[];
    final steps = <SearchStep>[];

    while (frontier.isNotEmpty) {
      frontier.sort((a, b) {
        double score(String id) {
          if (algorithm == SearchAlgorithm.ucs) {
            return costs[id] ?? double.infinity;
          }

          return _heuristic(findNodeById(id), goal);
        }

        final cmp = score(a).compareTo(score(b));
        if (cmp != 0) return cmp;
        return a.compareTo(b);
      });

      final currentId = frontier.removeAt(0);

      if (visited.contains(currentId)) continue;

      visited.add(currentId);
      searchOrder.add(currentId);

      final stepEdges = <GraphEdge>[];
      if (currentId != goal.id) {
        for (final edge in graph[currentId]!) {
          if (visited.contains(edge.to)) continue;

          stepEdges.add(edge);
          exploredEdges.add(edge);
          final newCost = costs[currentId]! + edge.distance;
          final oldCost = costs[edge.to] ?? double.infinity;

          if (newCost < oldCost) {
            costs[edge.to] = newCost;
            parents[edge.to] = currentId;

            if (!discoveredOrder.contains(edge.to)) {
              discoveredOrder.add(edge.to);
            }
            if (!frontier.contains(edge.to)) {
              frontier.add(edge.to);
            }
          }
        }
      }

      final currentCost = costs[currentId] ?? 0;
      final currentHeuristic = _heuristic(findNodeById(currentId), goal);
      final currentPriority = algorithm == SearchAlgorithm.ucs
          ? currentCost
          : currentHeuristic;

      final tableRows = discoveredOrder.map((id) {
        final node = findNodeById(id);
        final g = costs[id] ?? 0;
        final h = _heuristic(node, goal);
        final f = algorithm == SearchAlgorithm.ucs ? g : h;
        final NodeStepStatus status;
        if (id == currentId) {
          status = NodeStepStatus.processing;
        } else if (visited.contains(id)) {
          status = NodeStepStatus.visited;
        } else {
          status = NodeStepStatus.frontier;
        }
        return NodeCalculationRow(
          nodeId: id,
          nodeName: node.name,
          gCost: g,
          hCost: h,
          fCost: f,
          status: status,
        );
      }).toList();

      steps.add(
        SearchStep(
          currentNodeId: currentId,
          visitedIds: List<String>.unmodifiable(searchOrder),
          frontierIds: List<String>.unmodifiable(frontier),
          currentEdges: List<GraphEdge>.unmodifiable(stepEdges),
          exploredEdges: List<GraphEdge>.unmodifiable(exploredEdges),
          tableRows: List<NodeCalculationRow>.unmodifiable(tableRows),
          currentCost: currentCost,
          heuristicValue: currentHeuristic,
          priorityValue: currentPriority,
        ),
      );

      if (currentId == goal.id) break;
    }

    if (!visited.contains(goal.id)) {
      stopwatch.stop();
      return RouteResult(
        algorithm: algorithmName,
        path: [],
        totalDistance: 0,
        visitedCount: visited.length,
        searchOrder: searchOrder,
        steps: steps,
        executionTimeMicros: stopwatch.elapsedMicroseconds,
      );
    }

    final pathIds = <String>[goal.id];
    var current = goal.id;

    while (current != start.id) {
      final parent = parents[current];
      if (parent == null) break;
      pathIds.insert(0, parent);
      current = parent;
    }

    final path = pathIds.map(findNodeById).toList();
    stopwatch.stop();

    return RouteResult(
      algorithm: algorithmName,
      path: path,
      totalDistance: costs[goal.id] ?? 0,
      visitedCount: visited.length,
      searchOrder: searchOrder,
      steps: steps,
      executionTimeMicros: stopwatch.elapsedMicroseconds,
    );
  }

  static RouteResult runUcs(String origin, String destination) {
    return search(
      origin: origin,
      destination: destination,
      algorithm: SearchAlgorithm.ucs,
    );
  }

  static RouteResult runGreedy(String origin, String destination) {
    return search(
      origin: origin,
      destination: destination,
      algorithm: SearchAlgorithm.greedy,
    );
  }
}
