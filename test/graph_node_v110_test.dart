import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/models/graph_node.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<GraphNode> legacyNodes;
  late List<GraphNode> newNodes;
  late Map<String, GraphNode> nodeLookup;

  Future<List<GraphNode>> loadNodes(String directory) async {
    final raw = await rootBundle.loadString(
      '$directory/transport_graph_nodes.json',
    );

    final data = jsonDecode(raw) as List;

    return data.map((item) {
      return GraphNode.fromJson(Map<String, dynamic>.from(item as Map));
    }).toList();
  }

  setUpAll(() async {
    legacyNodes = await loadNodes('assets/data');

    newNodes = await loadNodes('assets/data_v1_1_0');

    nodeLookup = {for (final node in newNodes) node.id: node};
  });

  test('01 - Legacy dataset contains 912 nodes', () {
    expect(legacyNodes.length, 912);
  });

  test('02 - Legacy onboard classification remains valid', () {
    expect(legacyNodes.where((node) => node.isOnboard).length, 256);
  });

  test('03 - Legacy node fallback remains compatible', () {
    final node = GraphNode.fromJson({
      'graph_node_id': 'LEGACY_TEST',
      'node_type': 'onboard',
      'latitude': -6.1,
      'longitude': 106.1,
    });

    expect(node.isOnboard, isTrue);
    expect(node.hasJourneyState, isFalse);
    expect(node.isNewlyBoarded, isFalse);
    expect(node.isRidden, isFalse);
    expect(node.baseNodeId, 'LEGACY_TEST');
  });

  test('04 - State-expanded dataset contains 1168 nodes', () {
    expect(newNodes.length, 1168);
  });

  test('05 - All graph node IDs are unique', () {
    expect(nodeLookup.length, 1168);
  });

  test('06 - Origin and destination counts are preserved', () {
    expect(newNodes.where((node) => node.isOrigin).length, 72);

    expect(newNodes.where((node) => node.isDestination).length, 72);
  });

  test('07 - Waiting and alighting counts are preserved', () {
    expect(newNodes.where((node) => node.isWaiting).length, 256);

    expect(newNodes.where((node) => node.isAlighting).length, 256);
  });

  test('08 - Onboard nodes are expanded to 512', () {
    expect(newNodes.where((node) => node.isOnboard).length, 512);
  });

  test('09 - Newly boarded nodes total 256', () {
    expect(newNodes.where((node) => node.isNewlyBoarded).length, 256);
  });

  test('10 - Ridden nodes total 256', () {
    expect(newNodes.where((node) => node.isRidden).length, 256);
  });

  test('11 - Unchanged nodes total 656', () {
    expect(newNodes.where((node) => node.isUnchanged).length, 656);
  });

  test('12 - All state nodes retain original references', () {
    for (final node in newNodes) {
      expect(node.hasJourneyState, isTrue);
      expect(node.hasOriginalNodeReference, isTrue);
      expect(nodeLookup.containsKey(node.baseNodeId), isTrue);

      expect([
        'NEWLY_BOARDED',
        'RIDDEN',
        'UNCHANGED',
      ], contains(node.journeyState));

      if (!node.isNewlyBoarded) {
        expect(node.baseNodeId, node.id);
      }
    }
  });

  test('13 - Newly boarded nodes match original ridden nodes', () {
    final boardedNodes = newNodes.where((node) => node.isNewlyBoarded);

    for (final node in boardedNodes) {
      final original = nodeLookup[node.baseNodeId];

      expect(original, isNotNull);
      expect(original!.isRidden, isTrue);
      expect(node.id, isNot(original.id));

      expect(node.latitude, closeTo(original.latitude, 1e-9));
      expect(node.longitude, closeTo(original.longitude, 1e-9));

      expect(node.routeId, original.routeId);
      expect(node.direction, original.direction);
      expect(node.locationId, original.locationId);
    }
  });

  test('14 - All graph coordinates are valid', () {
    for (final node in newNodes) {
      expect(node.latitude.isFinite, isTrue);
      expect(node.longitude.isFinite, isTrue);

      expect(node.latitude, inInclusiveRange(-90.0, 90.0));

      expect(node.longitude, inInclusiveRange(-180.0, 180.0));
    }
  });

  test('15 - Reference route 03 retains distinct journey states', () {
    final original = nodeLookup['BUS_03_inbound_S004'];

    final newlyBoarded = nodeLookup['NEW_BUS_03_inbound_S004'];

    expect(original, isNotNull);
    expect(newlyBoarded, isNotNull);

    expect(original!.isRidden, isTrue);
    expect(newlyBoarded!.isNewlyBoarded, isTrue);

    expect(original.routeId, '03');
    expect(newlyBoarded.routeId, '03');

    expect(newlyBoarded.baseNodeId, original.id);

    expect(nodeLookup['ORIGIN_N065']!.isOrigin, isTrue);

    expect(nodeLookup['DEST_N043']!.isDestination, isTrue);
  });
}
