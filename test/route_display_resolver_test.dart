import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/algorithm_calculation_trace.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/repositories/dynamic_traffic_repository.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/osrm_routing_service.dart';
import 'package:transit_route_optimizer/transport/services/route_display_resolver.dart';
import 'package:transit_route_optimizer/transport/widgets/algorithm_calculation_panel.dart';
import 'package:transit_route_optimizer/transport/widgets/alternative_routes_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;
  late DynamicTrafficRepository dynamicTraffic;
  late RouteDisplayResolver resolver;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
    dynamicTraffic = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );
    resolver = RouteDisplayResolver(graph);
  });

  test('Dataset v1.2.0 nodes have zero Lampu Lalu Lintas names and match locations.json', () {
    expect(graph.nodes.length, 1168);

    final rawNodes = jsonDecode(
      File('assets/data_v1_2_0/transport_graph_nodes.json').readAsStringSync(),
    ) as List;
    final rawLocations = jsonDecode(
      File('assets/data_v1_2_0/locations.json').readAsStringSync(),
    ) as List;

    final locationNames = <String, String>{
      for (final item in rawLocations)
        (item as Map<String, dynamic>)['id'] as String: item['name'] as String,
    };

    for (final item in rawNodes) {
      final node = item as Map<String, dynamic>;
      final name = node['name'] as String;
      final locationId = node['location_id'] as String?;

      expect(name.contains('Lampu Lalu Lintas'), isFalse);
      if (locationId != null && locationNames.containsKey(locationId)) {
        expect(name, locationNames[locationId]);
      }
    }

    // Check manifest size_bytes matches disk file size.
    final manifest = jsonDecode(
      File('assets/data_v1_2_0/asset_manifest.json').readAsStringSync(),
    ) as List;
    final nodesEntry = manifest.cast<Map<String, dynamic>>().firstWhere(
      (e) => e['filename'] == 'transport_graph_nodes.json',
    );
    final actualSize = File('assets/data_v1_2_0/transport_graph_nodes.json')
        .lengthSync();
    expect(nodesEntry['size_bytes'], actualSize);
  });

  test('Explicit 12 traffic light mappings resolve consistently across resolver and v1.1.0', () async {
    const mapping = {
      'Lampu Lalu Lintas 01': 'Simpang Warung Pojok',
      'Lampu Lalu Lintas 02': 'Simpang Ciceri',
      'Lampu Lalu Lintas 03': 'Simpang Pisang Mas',
      'Lampu Lalu Lintas 04': 'Simpang Alun-Alun',
      'Lampu Lalu Lintas 05': 'Simpang Sumur Pecung',
      'Lampu Lalu Lintas 06': 'Simpang Alun-Alun',
      'Lampu Lalu Lintas 07': 'Simpang Alun-Alun',
      'Lampu Lalu Lintas 08': 'Simpang Pisang Mas',
      'Lampu Lalu Lintas 09': 'Simpang Ciceri',
      'Lampu Lalu Lintas 10': 'Simpang Sumur Pecung',
      'Lampu Lalu Lintas 13': 'Simpang Warung Pojok',
      'Lampu Lalu Lintas 14': 'Simpang Alun-Alun',
    };

    for (final entry in mapping.entries) {
      expect(
        RouteDisplayResolver.normalizeLocationName(entry.key),
        entry.value,
      );
    }

    // Legacy dataset v1.1.0 also exposes normalized node names through GraphRepository.
    final v11 = await GraphRepository.load(
      assetDirectory: 'assets/data_v1_1_0',
    );
    for (final node in v11.nodes.values) {
      expect(node.name.contains('Lampu Lalu Lintas'), isFalse);
    }
  });

  test('RouteDisplayResolver translates raw edge/geometry codes into human-readable names', () {
    expect(
      resolver.segmentNameForGeometryId('TR000616'),
      'Pasar Induk Rau → RS Sari Asih Serang',
    );
    expect(
      resolver.segmentNameForGeometryId('TR000617'),
      'RS Sari Asih Serang → Mall of Serang',
    );

    // Verify no edge resolves to a raw TR/FIRST/CONT code or Lampu Lalu Lintas.
    final rawCodePattern = RegExp(
      r'\b(TR\d{4,}|FIRST_|CONT_|BOARD_|ALIGHT_|WAIT_|EXIT_|BUS_)\w*',
    );
    for (final edge in graph.edges.values) {
      final label = resolver.segmentNameForEdge(edge);
      expect(rawCodePattern.hasMatch(label), isFalse);
      expect(label.contains('Lampu Lalu Lintas'), isFalse);
    }

    // Algorithm result for reference OD remains unchanged.
    final plan = dynamicTraffic.createPlan(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenarioId: 'S00',
    );
    final route = UcsEngine(graph).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      trafficPlan: plan,
    );
    expect(route.found, isTrue);
    expect(route.timeMinutes, closeTo(16.766898, 1e-6));
  });

  testWidgets(
    'Calculation and alternative detail UI contain zero raw edge codes or Lampu Lalu Lintas',
    (tester) async {
      final controller = RouteSearchController(
        assetDirectory: 'assets/data_v1_2_0',
        osrmService: OsrmRoutingService(enabled: false),
      );
      addTearDown(controller.dispose);
      await tester.runAsync(() => controller.initialize());

      // Route passing through Simpang Ciceri / Alun-Alun / Pisang Mas.
      controller.setOrigin('N002');
      controller.setDestination('N006');
      controller.setObjective(OptimizationObjective.time);
      controller.setScenario('S00');
      await tester.runAsync(() => controller.search());
      await tester.runAsync(() => controller.analyzeAlternatives());

      final ucsTrace = CalculationTraceBuilder.build(
        route: controller.ucsResult!,
        repository: controller.repository!,
        trafficPlan: controller.dynamicTrafficPlan,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  AlgorithmCalculationPanel(trace: ucsTrace),
                  AlternativeRoutesPanel(controller: controller),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open calculation detail for step 2.
      final step2 = find.descendant(
        of: find.byKey(const Key('calc_table_ucs')),
        matching: find.text('2'),
      );
      await tester.ensureVisible(step2);
      await tester.tap(step2);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calc_detail_ucs_2')), findsOneWidget);

      // Open first alternative detail.
      final altRow = find
          .descendant(
            of: find.byKey(const Key('yen_alternatives_table')),
            matching: find.textContaining('Trayek '),
          )
          .first;
      await tester.ensureVisible(altRow);
      await tester.tap(altRow);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('alternative_detail_1')), findsOneWidget);

      final allTexts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .join('\n');

      expect(allTexts.contains('Lampu Lalu Lintas'), isFalse);
      expect(
        RegExp(r'\b(TR\d{4,}|FIRST_|CONT_|BOARD_|ALIGHT_|WAIT_|EXIT_|BUS_)\w*')
            .hasMatch(allTexts),
        isFalse,
      );
      expect(
        RegExp(r'\bedge\b', caseSensitive: false).hasMatch(allTexts),
        isFalse,
      );
      expect(allTexts, contains('Segmen perjalanan'));
      expect(allTexts, contains('Urutan segmen perjalanan'));
    },
  );
}
