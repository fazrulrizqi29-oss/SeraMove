import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/yen_engine.dart';
import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/widgets/alternative_routes_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RouteSearchController controller;

  setUp(() async {
    controller = RouteSearchController(assetDirectory: 'assets/data_v1_2_0');
    await controller.initialize();
  });

  tearDown(() {
    controller.dispose();
  });

  void selectReferenceOd() {
    controller.setOrigin('N065');
    controller.setDestination('N043');
  }

  test(
    '01 - Primary search runs UCS and Greedy without auto-running Yen',
    () async {
      selectReferenceOd();

      await controller.search();

      expect(controller.error, isNull);
      expect(controller.ucsResult, isNotNull);
      expect(controller.ucsResult!.found, isTrue);
      expect(controller.greedyResult, isNotNull);
      expect(controller.greedyResult!.found, isTrue);
      expect(controller.alternatives, isEmpty);
      expect(controller.paretoResult, isNull);
      expect(controller.hasAlternativesAnalysis, isFalse);
      expect(controller.yenAnalysisRunCount, 0);
    },
  );

  test(
    '02 - Yen runs separately on demand and produces distinct valid routes',
    () async {
      selectReferenceOd();

      await controller.search();
      final ucsBefore = controller.ucsResult;
      final greedyBefore = controller.greedyResult;

      await controller.analyzeAlternatives();

      expect(controller.yenAnalysisRunCount, 1);
      expect(controller.hasAlternativesAnalysis, isTrue);
      expect(controller.alternatives, isNotEmpty);

      // Primary UCS and Greedy results are untouched.
      expect(identical(controller.ucsResult, ucsBefore), isTrue);
      expect(identical(controller.greedyResult, greedyBefore), isTrue);

      final signatures = <String>{};
      for (final route in controller.alternatives) {
        expect(controller.isAlternativeValid(route), isTrue);
        expect(YenEngine.validJourney(route.edges), isTrue);
        expect(signatures.add(YenEngine.routeSignature(route.edges)), isTrue);
      }

      // Sorted by objective cost ascending.
      for (var i = 1; i < controller.alternatives.length; i++) {
        expect(
          controller.alternatives[i].totalCost,
          greaterThanOrEqualTo(controller.alternatives[i - 1].totalCost - 1e-9),
        );
      }

      expect(
        controller.alternatives.first.totalCost,
        closeTo(controller.ucsResult!.totalCost, 1e-6),
      );
    },
  );

  test(
    '03 - Yen analysis caches identical requests and respects configurable K',
    () async {
      selectReferenceOd();

      await controller.analyzeAlternatives(maxAlternatives: 3);
      expect(controller.yenAnalysisRunCount, 1);
      final firstRun = controller.alternatives;

      // Repeated call with same parameters uses cache.
      await controller.analyzeAlternatives(maxAlternatives: 3);
      expect(controller.yenAnalysisRunCount, 1);
      expect(identical(controller.alternatives, firstRun), isTrue);

      // Changing K invalidates alternatives cache and re-runs Yen.
      controller.setMaxAlternatives(5);
      expect(controller.hasAlternativesAnalysis, isFalse);
      expect(controller.alternatives, isEmpty);

      await controller.analyzeAlternatives();
      expect(controller.yenAnalysisRunCount, 2);
      expect(controller.maxAlternatives, 5);
      expect(controller.alternatives.length, lessThanOrEqualTo(5));
    },
  );

  test('04 - Alternatives follow objective and Dynamic Traffic Plan', () async {
    selectReferenceOd();
    controller.setObjective(OptimizationObjective.distance);
    controller.setScenario('S03');

    await controller.search();
    expect(controller.yenAnalysisRunCount, 0);

    await controller.analyzeAlternatives();
    expect(controller.alternatives, isNotEmpty);
    for (final route in controller.alternatives) {
      expect(route.objective, OptimizationObjective.distance);
      expect(route.totalCost, closeTo(route.distanceKm, 1e-6));
    }

    // Switch to time objective + heavy dynamic traffic.
    controller.setObjective(OptimizationObjective.time);
    expect(controller.alternatives, isEmpty);
    expect(controller.hasAlternativesAnalysis, isFalse);

    await controller.search();
    final plan = controller.dynamicTrafficPlan!;
    await controller.analyzeAlternatives();

    expect(controller.alternatives, isNotEmpty);
    for (final route in controller.alternatives) {
      expect(route.objective, OptimizationObjective.time);
      final recomputed = route.edges.fold<double>(
        0,
        (sum, edge) => sum + plan.adjustedTime(edge),
      );
      expect(route.totalCost, closeTo(recomputed, 1e-6));
      expect(route.timeMinutes, closeTo(recomputed, 1e-6));
    }
  });

  test('05 - Alternatives never violate Dynamic Traffic closure', () async {
    // Use an OD pair that remains reachable under S05 closure in v1.2.0.
    controller.setOrigin('N002');
    controller.setDestination('N003');
    controller.setScenario('S05');

    await controller.search();
    final plan = controller.dynamicTrafficPlan!;
    expect(plan.isClosure, isTrue);

    await controller.analyzeAlternatives();
    for (final route in controller.alternatives) {
      expect(controller.isAlternativeValid(route), isTrue);
      expect(controller.alternativeViolatesClosure(route), isFalse);
      for (final edge in route.edges) {
        expect(plan.closesEdge(edge.id), isFalse);
      }
    }
  });

  test('06 - Changing origin, destination, objective, or scenario cancels stale analysis', () async {
    selectReferenceOd();

    // Start analysis and immediately change destination before completion.
    final pending = controller.analyzeAlternatives();
    expect(controller.isAnalyzingAlternatives, isTrue);

    controller.setDestination('N003');
    await pending;

    expect(controller.isAnalyzingAlternatives, isFalse);
    expect(controller.hasAlternativesAnalysis, isFalse);
    expect(controller.alternatives, isEmpty);
    expect(controller.previewedAlternative, isNull);

    // Run valid analysis then clear on scenario change.
    await controller.analyzeAlternatives();
    expect(controller.hasAlternativesAnalysis, isTrue);

    controller.setScenario('S03');
    expect(controller.hasAlternativesAnalysis, isFalse);
    expect(controller.alternatives, isEmpty);
  });

  test(
    '07 - Selecting alternative for map preview does not alter primary results',
    () async {
      selectReferenceOd();

      await controller.search();
      final ucs = controller.ucsResult!;
      final greedy = controller.greedyResult!;

      await controller.analyzeAlternatives();
      final chosen = controller.alternatives.length > 1
          ? controller.alternatives[1]
          : controller.alternatives.first;

      controller.selectAlternativeForPreview(chosen);
      expect(identical(controller.previewedAlternative, chosen), isTrue);
      expect(identical(controller.ucsResult, ucs), isTrue);
      expect(identical(controller.greedyResult, greedy), isTrue);

      controller.clearAlternativePreview();
      expect(controller.previewedAlternative, isNull);
    },
  );

  testWidgets(
    '08 - AlternativeRoutesPanel renders table, details, and preview action',
    (tester) async {
      selectReferenceOd();
      await tester.runAsync(() => controller.search());

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AlternativeRoutesPanel(controller: controller),
            ),
          ),
        ),
      );

      expect(
        find.text("Analisis Alternatif Rute — Yen's K-Shortest Paths"),
        findsOneWidget,
      );
      expect(find.byKey(const Key('yen_alternatives_table')), findsNothing);
      expect(controller.yenAnalysisRunCount, 0);

      await tester.tap(find.byKey(const Key('analyze_alternatives_button')));
      await tester.pumpAndSettle();

      expect(controller.yenAnalysisRunCount, 1);
      expect(find.byKey(const Key('yen_alternatives_table')), findsOneWidget);

      for (final column in [
        'No.',
        'Alternatif Rute',
        'Jarak',
        'Waktu',
        'Tarif',
        'Transfer',
        'Total Cost',
      ]) {
        expect(find.text(column), findsOneWidget);
      }

      // Preview button activates map preview without touching UCS/Greedy.
      final ucsBefore = controller.ucsResult;
      final previewFinder = find.byKey(const Key('map_preview_icon_1'));
      await tester.ensureVisible(previewFinder);
      await tester.pumpAndSettle();
      await tester.tap(previewFinder);
      await tester.pumpAndSettle();

      expect(
        identical(
          controller.previewedAlternative,
          controller.alternatives.first,
        ),
        isTrue,
      );
      expect(identical(controller.ucsResult, ucsBefore), isTrue);
      expect(find.byKey(const Key('alternative_detail_1')), findsOneWidget);
    },
  );
}
