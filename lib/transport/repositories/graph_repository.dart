import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/transit_location.dart';
import '../models/graph_node.dart';
import '../models/graph_edge.dart';
import '../models/transport_config.dart';
import '../models/traffic_scenario.dart';
import '../services/route_display_resolver.dart';

class GraphRepository {
  final String assetDirectory;
  final Map<String, TransitLocation> locations;
  final Map<String, GraphNode> nodes;
  final Map<String, GraphEdge> edges;

  final Map<String, List<GraphEdge>> adjacency;
  final Map<String, List<GraphEdge>> incoming;

  final TransportConfig config;
  final Map<String, TrafficScenario> trafficScenarios;
  final Map<String, dynamic> metadata;

  GraphRepository._({
    required this.assetDirectory,
    required this.locations,
    required this.nodes,
    required this.edges,
    required this.adjacency,
    required this.incoming,
    required this.config,
    required this.trafficScenarios,
    required this.metadata,
  });

  static Future<GraphRepository> load({
    AssetBundle? bundle,
    String assetDirectory = 'assets/data',
  }) async {
    final directory = assetDirectory.trim().replaceAll(RegExp(r'/+$'), '');

    if (directory.isEmpty) {
      throw ArgumentError('Asset directory cannot be empty.');
    }
    final assets = bundle ?? rootBundle;

    Future<dynamic> readJson(String filename) async {
      final raw = await assets.loadString('$directory/$filename');

      return jsonDecode(raw);
    }

    final loaded = await Future.wait<dynamic>([
      readJson('locations.json'),
      readJson('transport_graph_nodes.json'),
      readJson('transport_graph_edges.json'),
      readJson('transport_config.json'),
      readJson('traffic_scenarios.json'),
      readJson('dataset_metadata.json'),
    ]);

    final locationData = loaded[0] as List;
    final nodeData = loaded[1] as List;
    final edgeData = loaded[2] as List;
    final configData = loaded[3] as Map<String, dynamic>;
    final scenarioData = loaded[4] as List;
    final metadataData = loaded[5] as Map<String, dynamic>;

    final config = TransportConfig.fromJson(configData);

    if (config.graphType != 'directed') {
      throw StateError('Dataset harus berupa directed graph.');
    }

    final locations = <String, TransitLocation>{};
    final nodes = <String, GraphNode>{};
    final edges = <String, GraphEdge>{};

    final adjacency = <String, List<GraphEdge>>{};
    final incoming = <String, List<GraphEdge>>{};

    final scenarios = <String, TrafficScenario>{};

    // Load locations.
    for (final item in locationData) {
      final location = TransitLocation.fromJson(
        item is Map<String, dynamic>
            ? item
            : Map<String, dynamic>.from(item as Map),
      );

      if (locations.containsKey(location.id)) {
        throw StateError('Duplicate location ID: ${location.id}');
      }

      locations[location.id] = location;
    }

    // Load graph nodes using locations.json as the primary name source.
    for (final item in nodeData) {
      final parsed = GraphNode.fromJson(
        item is Map<String, dynamic>
            ? item
            : Map<String, dynamic>.from(item as Map),
      );
      final location = parsed.locationId != null
          ? locations[parsed.locationId]
          : null;
      final resolvedName = location != null
          ? RouteDisplayResolver.normalizeLocationName(location.name)
          : RouteDisplayResolver.normalizeLocationName(parsed.name);

      final node = resolvedName == parsed.name
          ? parsed
          : GraphNode(
              id: parsed.id,
              nodeType: parsed.nodeType,
              locationId: parsed.locationId,
              name: resolvedName,
              latitude: parsed.latitude,
              longitude: parsed.longitude,
              routeId: parsed.routeId,
              direction: parsed.direction,
              originalNodeId: parsed.originalNodeId,
              journeyState: parsed.journeyState,
            );

      if (nodes.containsKey(node.id)) {
        throw StateError('Duplicate node ID: ${node.id}');
      }

      nodes[node.id] = node;

      adjacency[node.id] = <GraphEdge>[];
      incoming[node.id] = <GraphEdge>[];
    }

    // Load graph edges.
    final directedPairs = <String>{};

    for (final item in edgeData) {
      final edge = GraphEdge.fromJson(
        item is Map<String, dynamic>
            ? item
            : Map<String, dynamic>.from(item as Map),
      );

      if (edges.containsKey(edge.id)) {
        throw StateError('Duplicate edge ID: ${edge.id}');
      }

      if (!nodes.containsKey(edge.sourceNodeId) ||
          !nodes.containsKey(edge.targetNodeId)) {
        throw StateError('Invalid node reference: ${edge.id}');
      }

      final pair = '${edge.sourceNodeId}|${edge.targetNodeId}';

      if (!directedPairs.add(pair)) {
        throw StateError('Duplicate directed edge: $pair');
      }

      final weights = <double>[
        edge.distanceKm,
        edge.normalTimeMinutes,
        edge.costDistance,
        edge.costTime,
        edge.costFare,
        edge.fareGeneralIdr.toDouble(),
        edge.fareStudentIdr.toDouble(),
        edge.boardingCount.toDouble(),
        edge.congestionFactor,
      ];

      if (weights.any((value) => !value.isFinite || value < 0)) {
        throw StateError('Invalid edge weight: ${edge.id}');
      }

      edges[edge.id] = edge;

      adjacency[edge.sourceNodeId]!.add(edge);
      incoming[edge.targetNodeId]!.add(edge);
    }

    // Load traffic scenarios.
    for (final item in scenarioData) {
      final scenario = TrafficScenario.fromJson(
        item is Map<String, dynamic>
            ? item
            : Map<String, dynamic>.from(item as Map),
      );

      if (scenarios.containsKey(scenario.id)) {
        throw StateError('Duplicate scenario ID: ${scenario.id}');
      }

      if (!scenario.factor.isFinite || scenario.factor < 1) {
        throw StateError('Invalid traffic factor: ${scenario.id}');
      }

      for (final edgeId in scenario.affectedEdgeIds) {
        final edge = edges[edgeId];

        if (edge == null || !edge.isRide) {
          throw StateError('Invalid traffic edge: $edgeId');
        }
      }

      scenarios[scenario.id] = scenario;
    }

    // Validate origin and destination nodes.
    for (final location in locations.values) {
      final origin = nodes[location.originNodeId];
      final destination = nodes[location.destinationNodeId];

      if (origin == null ||
          !origin.isOrigin ||
          origin.locationId != location.id) {
        throw StateError('Invalid origin node: ${location.id}');
      }

      if (destination == null ||
          !destination.isDestination ||
          destination.locationId != location.id) {
        throw StateError('Invalid destination node: ${location.id}');
      }

      final covered =
          adjacency[origin.id]!.isNotEmpty &&
          incoming[destination.id]!.isNotEmpty;

      if (covered != location.transportCovered) {
        throw StateError('Coverage mismatch: ${location.id}');
      }
    }

    final coveredCount = locations.values
        .where((location) => location.transportCovered)
        .length;

    // Validate metadata.
    if (metadataData['dataset_version'] != config.datasetVersion ||
        metadataData['total_locations'] != locations.length ||
        metadataData['graph_nodes'] != nodes.length ||
        metadataData['graph_edges'] != edges.length ||
        metadataData['covered_locations'] != coveredCount) {
      throw StateError('Dataset metadata mismatch.');
    }

    return GraphRepository._(
      assetDirectory: directory,
      locations: Map.unmodifiable(locations),
      nodes: Map.unmodifiable(nodes),
      edges: Map.unmodifiable(edges),
      adjacency: Map.unmodifiable(
        adjacency.map(
          (key, value) => MapEntry(key, List<GraphEdge>.unmodifiable(value)),
        ),
      ),
      incoming: Map.unmodifiable(
        incoming.map(
          (key, value) => MapEntry(key, List<GraphEdge>.unmodifiable(value)),
        ),
      ),
      config: config,
      trafficScenarios: Map.unmodifiable(scenarios),
      metadata: Map.unmodifiable(metadataData),
    );
  }

  List<TransitLocation> get coveredLocations => List.unmodifiable(
    locations.values.where((location) => location.transportCovered),
  );

  List<TransitLocation> get uncoveredLocations => List.unmodifiable(
    locations.values.where((location) => !location.transportCovered),
  );

  Set<String> get routeIds => Set.unmodifiable(
    edges.values
        .map((edge) => edge.routeId)
        .whereType<String>()
        .where((id) => id.isNotEmpty),
  );

  List<GraphEdge> outgoingEdges(String nodeId) {
    return adjacency[nodeId] ?? const <GraphEdge>[];
  }

  List<GraphEdge> incomingEdges(String nodeId) {
    return incoming[nodeId] ?? const <GraphEdge>[];
  }

  TransitLocation? getLocation(String id) {
    return locations[id];
  }

  GraphNode? getNode(String id) {
    return nodes[id];
  }

  GraphEdge? getEdge(String id) {
    return edges[id];
  }

  TrafficScenario? getScenario(String id) {
    return trafficScenarios[id];
  }

  Map<String, int> get nodeTypeDistribution {
    final result = <String, int>{};

    for (final node in nodes.values) {
      result.update(node.nodeType, (value) => value + 1, ifAbsent: () => 1);
    }

    return result;
  }

  Map<String, int> get edgeTypeDistribution {
    final result = <String, int>{};

    for (final edge in edges.values) {
      result.update(edge.edgeType, (value) => value + 1, ifAbsent: () => 1);
    }

    return result;
  }

  Map<String, dynamic> get summary => {
    'dataset_version': config.datasetVersion,
    'graph_type': config.graphType,
    'locations': locations.length,
    'covered_locations': coveredLocations.length,
    'uncovered_locations': uncoveredLocations.length,
    'graph_nodes': nodes.length,
    'graph_edges': edges.length,
    'routes': routeIds.length,
    'traffic_scenarios': trafficScenarios.length,
    'node_types': nodeTypeDistribution,
    'edge_types': edgeTypeDistribution,
  };

  String get datasetVersion => config.datasetVersion;

  bool get isStateExpanded => config.isStateExpanded;

  bool get supportsGeometry => config.geometryEnabled;
}
