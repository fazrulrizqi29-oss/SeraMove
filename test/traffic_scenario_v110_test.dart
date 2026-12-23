import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/models/traffic_scenario.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, TrafficScenario> legacyScenarios;
  late Map<String, TrafficScenario> newScenarios;
  late Map<String, GraphEdge> edgeLookup;

  Future<List<Map<String, dynamic>>> loadRecords(
    String directory,
    String filename,
  ) async {
    final raw = await rootBundle.loadString('$directory/$filename');

    return (jsonDecode(raw) as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<Map<String, TrafficScenario>> loadScenarios(String directory) async {
    final records = await loadRecords(directory, 'traffic_scenarios.json');

    final scenarios = records.map(TrafficScenario.fromJson);

    return {for (final scenario in scenarios) scenario.id: scenario};
  }

  setUpAll(() async {
    legacyScenarios = await loadScenarios('assets/data');

    newScenarios = await loadScenarios('assets/data_v1_1_0');

    final records = await loadRecords(
      'assets/data_v1_1_0',
      'transport_graph_edges.json',
    );

    final edges = records.map(GraphEdge.fromJson);

    edgeLookup = {for (final edge in edges) edge.id: edge};
  });

  const expectedOriginalEdges = {'TR000616', 'TR000617'};

  const expectedStateEdges = {
    'TR000616',
    'TR000617',
    'FIRST_TR000616',
    'FIRST_TR000617',
  };

  test('01 - Legacy dataset retains six scenarios', () {
    expect(legacyScenarios.length, 6);
  });

  test('02 - Legacy scenario fallback remains compatible', () {
    for (final scenario in legacyScenarios.values) {
      expect(scenario.isStateExpanded, isFalse);

      expect(
        scenario.effectiveAffectedEdgeIds,
        scenario.affectedEdgeIds.toSet(),
      );
    }
  });

  test('03 - Dataset v1.1.0 retains six scenarios', () {
    expect(newScenarios.length, 6);
  });

  test('04 - All expected scenario IDs are present', () {
    expect(newScenarios.keys.toSet(), {
      'S00',
      'S01',
      'S02',
      'S03',
      'S04',
      'S05',
    });
  });

  test('05 - All new scenarios use state-expanded graph', () {
    for (final scenario in newScenarios.values) {
      expect(scenario.isStateExpanded, isTrue);
    }
  });

  test('06 - Normal scenario does not alter travel time', () {
    final scenario = newScenarios['S00']!;

    expect(scenario.factor, 1.0);
    expect(scenario.closed, isFalse);
  });

  test('07 - Traffic factors are preserved', () {
    const expected = {'S01': 1.3, 'S02': 1.5, 'S03': 2.0, 'S04': 3.0};

    for (final entry in expected.entries) {
      final scenario = newScenarios[entry.key]!;

      expect(scenario.factor, closeTo(entry.value, 1e-9));
      expect(scenario.closed, isFalse);
    }
  });

  test('08 - Closure scenario is correctly classified', () {
    expect(newScenarios['S05']!.closed, isTrue);
  });

  test('09 - Original affected edge IDs are preserved', () {
    for (final id in ['S01', 'S02', 'S03', 'S04', 'S05']) {
      final scenario = newScenarios[id]!;

      expect(scenario.affectedOriginalEdgeIds.toSet(), expectedOriginalEdges);
    }
  });

  test('10 - Four expanded edges are affected', () {
    for (final id in ['S01', 'S02', 'S03', 'S04', 'S05']) {
      final scenario = newScenarios[id]!;

      expect(scenario.affectedStateEdgeIds.toSet(), expectedStateEdges);

      expect(scenario.hasStateEdgeMapping, isTrue);
    }
  });

  test('11 - Existing affectedEdgeIds matches state mapping', () {
    for (final scenario in newScenarios.values) {
      expect(
        scenario.affectedEdgeIds.toSet(),
        scenario.effectiveAffectedEdgeIds,
      );
    }
  });

  test('12 - All affected edges exist in expanded graph', () {
    for (final scenario in newScenarios.values) {
      for (final id in scenario.effectiveAffectedEdgeIds) {
        expect(edgeLookup.containsKey(id), isTrue);
      }
    }
  });

  test('13 - Only ride edges are affected', () {
    for (final scenario in newScenarios.values) {
      for (final id in scenario.effectiveAffectedEdgeIds) {
        expect(edgeLookup[id]!.isRide, isTrue);
      }
    }
  });

  test('14 - FIRST_RIDE and CONTINUE_RIDE are both affected', () {
    final scenario = newScenarios['S04']!;

    for (final originalId in expectedOriginalEdges) {
      final original = edgeLookup[originalId]!;
      final first = edgeLookup['FIRST_$originalId']!;

      expect(original.isContinueRide, isTrue);
      expect(first.isFirstRide, isTrue);

      expect(scenario.affectsStateEdge(original.id), isTrue);
      expect(scenario.affectsStateEdge(first.id), isTrue);

      expect(scenario.affectsOriginalEdge(originalId), isTrue);

      expect(first.geometryReferenceId, original.geometryReferenceId);
    }
  });

  test('15 - Unrelated edges remain unaffected', () {
    final scenario = newScenarios['S04']!;

    expect(scenario.affectsStateEdge('TR000993'), isFalse);
    expect(scenario.affectsStateEdge('TR000998'), isFalse);
    expect(scenario.affectsStateEdge('UNKNOWN_EDGE'), isFalse);
  });

  test('16 - Existing affectsEdge method supports expanded IDs', () {
    final scenario = newScenarios['S04']!;

    for (final id in expectedStateEdges) {
      expect(scenario.affectsEdge(id), isTrue);
    }

    expect(scenario.affectsEdge('UNKNOWN_EDGE'), isFalse);
  });

  test('17 - Closure mapping covers both journey states', () {
    final scenario = newScenarios['S05']!;

    expect(scenario.closed, isTrue);

    expect(scenario.effectiveAffectedEdgeIds, expectedStateEdges);

    expect(edgeLookup.length - scenario.effectiveAffectedEdgeIds.length, 4630);
  });

  test('18 - Traffic mappings contain no duplicate IDs', () {
    for (final scenario in newScenarios.values) {
      expect(
        scenario.affectedStateEdgeIds.length,
        scenario.affectedStateEdgeIds.toSet().length,
      );

      expect(
        scenario.affectedOriginalEdgeIds.length,
        scenario.affectedOriginalEdgeIds.toSet().length,
      );
    }
  });

  test('19 - Parsed state edge mapping is immutable', () {
    final scenario = newScenarios['S04']!;

    expect(
      () => scenario.affectedStateEdgeIds.add('UNKNOWN_EDGE'),
      throwsUnsupportedError,
    );
  });

  test('20 - Effective edge mapping is immutable', () {
    final scenario = newScenarios['S04']!;

    expect(
      () => scenario.effectiveAffectedEdgeIds.add('UNKNOWN_EDGE'),
      throwsUnsupportedError,
    );
  });
}
