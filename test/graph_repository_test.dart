import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository repository;

  setUpAll(() async {
    repository = await GraphRepository.load();

    debugPrint('\n=== SERAMOVE DATASET SUMMARY ===');

    repository.summary.forEach((key, value) {
      debugPrint('$key: $value');
    });
  });

  test('01 - Dataset version and configuration', () {
    expect(repository.config.datasetVersion, '1.0.0');
    expect(repository.config.graphType, 'directed');
    expect(repository.config.walkingSpeedKmh, 4.0);
    expect(repository.config.walkingDistanceFactor, 1.3);
    expect(repository.config.boardingTimeMinutes, 3.0);
    expect(repository.config.alightingTimeMinutes, 0.5);
    expect(repository.config.fareGeneralIdr, 5000);
    expect(repository.config.fareStudentIdr, 3500);
  });

  test('02 - Total locations', () {
    expect(repository.locations.length, 72);
  });

  test('03 - Transport coverage', () {
    expect(repository.coveredLocations.length, 56);
    expect(repository.uncoveredLocations.length, 16);
  });

  test('04 - Total graph nodes', () {
    expect(repository.nodes.length, 912);
  });

  test('05 - Total graph edges', () {
    expect(repository.edges.length, 4408);
  });

  test('06 - Route IDs preserve leading zeros', () {
    expect(repository.routeIds, {
      '01',
      '02',
      '03',
      '04',
      '05',
      '06',
      '07',
      '08',
      '09',
      '10',
      '11',
    });
  });

  test('07 - Node type distribution', () {
    expect(repository.nodeTypeDistribution, {
      'origin': 72,
      'destination': 72,
      'waiting': 256,
      'onboard': 256,
      'alighting': 256,
    });
  });

  test('08 - Edge type distribution', () {
    expect(repository.edgeTypeDistribution, {
      'boarding': 256,
      'alighting': 256,
      'ride': 234,
      'access': 290,
      'egress': 290,
      'transfer': 3082,
    });
  });

  test('09 - Valid edge references', () {
    for (final edge in repository.edges.values) {
      expect(repository.getNode(edge.sourceNodeId), isNotNull, reason: edge.id);

      expect(repository.getNode(edge.targetNodeId), isNotNull, reason: edge.id);
    }
  });

  test('10 - Non-negative finite edge costs', () {
    for (final edge in repository.edges.values) {
      for (final objective in OptimizationObjective.values) {
        final cost = edge.cost(objective);

        expect(cost.isFinite, isTrue);
        expect(cost, greaterThanOrEqualTo(0));
      }
    }
  });

  test('11 - Directed adjacency integrity', () {
    var total = 0;

    for (final nodeId in repository.nodes.keys) {
      final outgoing = repository.outgoingEdges(nodeId);

      for (final edge in outgoing) {
        expect(edge.sourceNodeId, nodeId);

        expect(repository.incomingEdges(edge.targetNodeId), contains(edge));

        total++;
      }
    }

    expect(total, 4408);
  });

  test('12 - Origin and destination mapping', () {
    for (final location in repository.locations.values) {
      final origin = repository.getNode(location.originNodeId);

      final destination = repository.getNode(location.destinationNodeId);

      expect(origin, isNotNull);
      expect(destination, isNotNull);
      expect(origin!.isOrigin, isTrue);
      expect(destination!.isDestination, isTrue);
      expect(origin.locationId, location.id);
      expect(destination.locationId, location.id);
    }
  });

  test('13 - Traffic scenarios', () {
    expect(repository.trafficScenarios.length, 6);

    final normal = repository.getScenario('S00')!;
    final heavy = repository.getScenario('S03')!;
    final severe = repository.getScenario('S04')!;
    final closure = repository.getScenario('S05')!;

    expect(normal.factor, 1.0);
    expect(normal.closed, isFalse);

    expect(heavy.factor, 2.0);
    expect(severe.factor, 3.0);
    expect(closure.closed, isTrue);

    for (final scenario in repository.trafficScenarios.values) {
      expect(scenario.affectedEdgeIds, ['TR000616', 'TR000617']);

      for (final id in scenario.affectedEdgeIds) {
        expect(repository.getEdge(id)!.isRide, isTrue);
      }
    }
  });

  test('14 - Reference OD pair', () {
    final origin = repository.getLocation('N065');
    final destination = repository.getLocation('N043');

    expect(origin, isNotNull);
    expect(destination, isNotNull);
    expect(origin!.transportCovered, isTrue);
    expect(destination!.transportCovered, isTrue);

    expect(origin.originNodeId, 'ORIGIN_N065');
    expect(destination.destinationNodeId, 'DEST_N043');

    debugPrint('\nReference OD pair:');
    debugPrint('${origin.name} -> ${destination.name}');
  });

  test('15 - All covered OD pairs are reachable', () {
    final locations = repository.coveredLocations;

    var reachablePairs = 0;
    var totalPairs = 0;

    for (final origin in locations) {
      final visited = <String>{origin.originNodeId};

      final queue = Queue<String>()..add(origin.originNodeId);

      while (queue.isNotEmpty) {
        final current = queue.removeFirst();

        for (final edge in repository.outgoingEdges(current)) {
          if (visited.add(edge.targetNodeId)) {
            queue.add(edge.targetNodeId);
          }
        }
      }

      for (final destination in locations) {
        if (origin.id == destination.id) {
          continue;
        }

        totalPairs++;

        if (visited.contains(destination.destinationNodeId)) {
          reachablePairs++;
        }
      }
    }

    debugPrint('\n=== GRAPH REACHABILITY ===');
    debugPrint('Total OD pairs: $totalPairs');
    debugPrint('Reachable pairs: $reachablePairs');

    expect(totalPairs, 3080);
    expect(reachablePairs, 3080);
  });

  test('16 - Boarding fare and time consistency', () {
    for (final edge in repository.edges.values) {
      if (edge.isBoarding) {
        expect(edge.fareGeneralIdr, 5000);
        expect(edge.fareStudentIdr, 3500);
        expect(edge.boardingCount, 1);
        expect(edge.normalTimeMinutes, 3.0);
      } else {
        expect(edge.fareGeneralIdr, 0);
        expect(edge.fareStudentIdr, 0);
        expect(edge.boardingCount, 0);
      }
    }
  });
}
