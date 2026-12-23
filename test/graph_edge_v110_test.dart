import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/graph_node.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<GraphEdge> legacyEdges;
  late List<GraphEdge> newEdges;
  late Map<String, GraphEdge> edgeLookup;
  late Map<String, GraphNode> nodeLookup;
  late Set<String> geometryIds;

  Future<List<Map<String, dynamic>>> loadRecords(
    String directory,
    String filename,
  ) async {
    final raw = await rootBundle.loadString('$directory/$filename');

    final data = jsonDecode(raw) as List;

    return data.map((item) {
      return Map<String, dynamic>.from(item as Map);
    }).toList();
  }

  setUpAll(() async {
    final legacyData = await loadRecords(
      'assets/data',
      'transport_graph_edges.json',
    );

    final edgeData = await loadRecords(
      'assets/data_v1_1_0',
      'transport_graph_edges.json',
    );

    final nodeData = await loadRecords(
      'assets/data_v1_1_0',
      'transport_graph_nodes.json',
    );

    final geometryData = await loadRecords(
      'assets/data_v1_1_0',
      'transport_edge_geometries.json',
    );

    legacyEdges = legacyData.map(GraphEdge.fromJson).toList();

    newEdges = edgeData.map(GraphEdge.fromJson).toList();

    edgeLookup = {for (final edge in newEdges) edge.id: edge};

    nodeLookup = {
      for (final item in nodeData)
        item['graph_node_id'] as String: GraphNode.fromJson(item),
    };

    geometryIds = {for (final item in geometryData) item['edge_id'] as String};
  });

  test('01 - Legacy graph retains 4408 edges', () {
    expect(legacyEdges.length, 4408);
  });

  test('02 - Legacy edge fallback remains compatible', () {
    for (final edge in legacyEdges) {
      expect(edge.hasStateTransition, isFalse);
      expect(edge.baseEdgeId, edge.id);
      expect(edge.geometryReferenceId, edge.id);
      expect(edge.isFirstRide, isFalse);
    }
  });

  test('03 - State-expanded graph contains 4634 edges', () {
    expect(newEdges.length, 4634);
  });

  test('04 - All expanded edge IDs are unique', () {
    expect(edgeLookup.length, 4634);
  });

  test('05 - All source and target nodes exist', () {
    for (final edge in newEdges) {
      expect(
        nodeLookup.containsKey(edge.sourceNodeId),
        isTrue,
        reason: edge.id,
      );

      expect(
        nodeLookup.containsKey(edge.targetNodeId),
        isTrue,
        reason: edge.id,
      );
    }
  });

  test('06 - Geometry dataset contains 4400 unique IDs', () {
    expect(geometryIds.length, 4400);
  });

  test('07 - All expanded edges reference valid geometries', () {
    for (final edge in newEdges) {
      expect(edge.hasGeometryReference, isTrue);

      expect(
        geometryIds.contains(edge.geometryReferenceId),
        isTrue,
        reason: edge.id,
      );
    }
  });

  test('08 - Original edge references are preserved', () {
    for (final edge in newEdges) {
      expect(edge.originalEdgeId, isNotNull);
      expect(edge.originalEdgeId, isNotEmpty);

      expect(edge.baseEdgeId, edge.geometryReferenceId);
    }

    expect(newEdges.map((edge) => edge.baseEdgeId).toSet().length, 4400);
  });

  test('09 - Original source and target references are valid', () {
    for (final edge in newEdges) {
      final source = nodeLookup[edge.sourceNodeId]!;
      final target = nodeLookup[edge.targetNodeId]!;

      expect(edge.originalSourceNodeId, source.baseNodeId, reason: edge.id);

      expect(edge.originalTargetNodeId, target.baseNodeId, reason: edge.id);
    }
  });

  test('10 - Every edge has a recognized state transition', () {
    const allowed = {
      'UNCHANGED',
      'BOARD_NEW',
      'FIRST_RIDE',
      'CONTINUE_RIDE',
      'ALIGHT_AFTER_RIDE',
    };

    for (final edge in newEdges) {
      expect(edge.hasStateTransition, isTrue);

      expect(allowed.contains(edge.stateTransition), isTrue, reason: edge.id);
    }
  });

  test('11 - BOARD_NEW contains 256 boarding edges', () {
    final boarding = newEdges.where((edge) => edge.isBoardNew);

    expect(boarding.length, 256);

    for (final edge in boarding) {
      expect(nodeLookup[edge.sourceNodeId]!.isWaiting, isTrue);

      expect(nodeLookup[edge.targetNodeId]!.isNewlyBoarded, isTrue);

      expect(edge.boardingCount, 1);
    }
  });

  test('12 - FIRST_RIDE contains 234 ride edges', () {
    final firstRide = newEdges.where((edge) => edge.isFirstRide);

    expect(firstRide.length, 234);

    for (final edge in firstRide) {
      expect(nodeLookup[edge.sourceNodeId]!.isNewlyBoarded, isTrue);

      expect(nodeLookup[edge.targetNodeId]!.isRidden, isTrue);

      expect(edge.boardingCount, 0);
      expect(edge.id, 'FIRST_${edge.baseEdgeId}');
    }
  });

  test('13 - CONTINUE_RIDE contains 234 ride edges', () {
    final continued = newEdges.where((edge) => edge.isContinueRide);

    expect(continued.length, 234);

    for (final edge in continued) {
      expect(nodeLookup[edge.sourceNodeId]!.isRidden, isTrue);
      expect(nodeLookup[edge.targetNodeId]!.isRidden, isTrue);
    }
  });

  test('14 - ALIGHT_AFTER_RIDE contains 256 alighting edges', () {
    final alighting = newEdges.where((edge) => edge.isAlightAfterRide);

    expect(alighting.length, 256);

    for (final edge in alighting) {
      expect(nodeLookup[edge.sourceNodeId]!.isRidden, isTrue);
      expect(nodeLookup[edge.targetNodeId]!.isAlighting, isTrue);
    }
  });

  test('15 - No direct alighting from newly boarded nodes', () {
    for (final edge in newEdges) {
      if (nodeLookup[edge.sourceNodeId]!.isNewlyBoarded) {
        expect(edge.isAlighting, isFalse);
        expect(edge.isFirstRide, isTrue);
      }
    }
  });

  test('16 - FIRST_RIDE and original ride share geometry', () {
    for (final edge in newEdges.where((e) => e.isFirstRide)) {
      final original = edgeLookup[edge.baseEdgeId];

      expect(original, isNotNull);
      expect(original!.isContinueRide, isTrue);

      expect(edge.geometryReferenceId, original.geometryReferenceId);

      expect(edge.routeId, original.routeId);
      expect(edge.direction, original.direction);
    }
  });

  test('17 - FIRST_RIDE preserves original ride weights', () {
    for (final edge in newEdges.where((e) => e.isFirstRide)) {
      final original = edgeLookup[edge.baseEdgeId]!;

      expect(edge.distanceKm, closeTo(original.distanceKm, 1e-9));

      expect(edge.normalTimeMinutes, closeTo(original.normalTimeMinutes, 1e-9));

      expect(edge.costDistance, original.costDistance);
      expect(edge.costTime, original.costTime);
      expect(edge.costFare, original.costFare);

      expect(edge.fareGeneralIdr, original.fareGeneralIdr);
      expect(edge.fareStudentIdr, original.fareStudentIdr);
    }
  });

  test('18 - All optimization weights are finite and nonnegative', () {
    var checked = 0;

    for (final edge in newEdges) {
      for (final objective in OptimizationObjective.values) {
        final weight = edge.cost(objective);

        expect(weight.isFinite, isTrue);
        expect(weight, greaterThanOrEqualTo(0));

        checked++;
      }
    }

    expect(checked, 13902);
  });

  test('19 - Reference route 03 has valid FIRST_RIDE transition', () {
    final first = edgeLookup['FIRST_TR000616']!;
    final original = edgeLookup['TR000616']!;

    expect(first.isFirstRide, isTrue);
    expect(original.isContinueRide, isTrue);

    expect(first.routeId, '03');

    expect(first.sourceNodeId, 'NEW_BUS_03_inbound_S004');

    expect(first.targetNodeId, 'BUS_03_inbound_S005');

    expect(first.geometryReferenceId, 'TR000616');
  });

  test('20 - Reference journey retains expected v1.1.0 costs', () {
    final path = [
      'TR000993',
      'TR000215',
      'FIRST_TR000616',
      'TR000617',
      'TR000220',
      'TR000998',
    ].map((id) => edgeLookup[id]!).toList();

    for (var i = 0; i < path.length - 1; i++) {
      expect(path[i].targetNodeId, path[i + 1].sourceNodeId);
    }

    final distance = path.fold<double>(
      0,
      (sum, edge) => sum + edge.costDistance,
    );

    final time = path.fold<double>(0, (sum, edge) => sum + edge.costTime);

    final fare = path.fold<double>(0, (sum, edge) => sum + edge.costFare);

    expect(distance, closeTo(3.101123, 1e-6));
    expect(time, closeTo(16.766898, 1e-6));
    expect(fare, 5000);
  });
}
