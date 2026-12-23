import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:transit_route_optimizer/screens/seramove_screen.dart';
import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/services/osrm_routing_service.dart';
import 'package:transit_route_optimizer/transport/widgets/transport_map_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Additive traffic delay mapping matches S00..S05 specification', () {
    expect(RouteSearchController.trafficDelayMinutesForScenario('S00'), 0);
    expect(RouteSearchController.trafficDelayMinutesForScenario('S01'), 5);
    expect(RouteSearchController.trafficDelayMinutesForScenario('S02'), 10);
    expect(RouteSearchController.trafficDelayMinutesForScenario('S03'), 15);
    expect(RouteSearchController.trafficDelayMinutesForScenario('S04'), 20);
    expect(RouteSearchController.trafficDelayMinutesForScenario('S05'), 0);
  });

  test('Controller displayedTimeMinutes and OSRM fallback apply fixed +5/+10/+15/+20 delay', () async {
    final controller = RouteSearchController(
      assetDirectory: 'assets/data_v1_2_0',
      osrmService: OsrmRoutingService(enabled: false),
    );
    addTearDown(controller.dispose);
    await controller.initialize();

    controller.setOrigin('N065');
    controller.setDestination('N043');
    controller.setObjective(OptimizationObjective.time);
    controller.setScenario('S00');
    await controller.search();
    final normalTime = controller.ucsResult!.timeMinutes;
    expect(normalTime, closeTo(16.766898, 1e-5));

    for (final entry in const {
      'S01': 5,
      'S02': 10,
      'S03': 15,
      'S04': 20,
    }.entries) {
      controller.setScenario(entry.key);
      await controller.search();
      expect(controller.selectedTrafficDelayMinutes, entry.value);
      expect(controller.hasTrafficWeightIncrease, isTrue);
      expect(
        controller.displayedTimeMinutes(controller.ucsResult!),
        closeTo(normalTime + entry.value, 1e-4),
      );
      expect(
        controller.displayedObjectiveCost(controller.ucsResult!),
        closeTo(normalTime + entry.value, 1e-4),
      );
      final est = controller.ucsOsrmEstimate!;
      expect(est.trafficDelayMinutes, entry.value.toDouble());
      expect(
        est.timeMinutes,
        closeTo(
          est.walkingTimeMinutes + est.angkotTimeMinutes + entry.value,
          1e-6,
        ),
      );
      expect(
        est.distanceKm,
        closeTo(est.walkingDistanceKm + est.angkotDistanceKm, 1e-6),
      );
    }

    // Layer toggles notify & update state cleanly.
    controller.setShowUcsLayer(false);
    expect(controller.showUcsLayer, isFalse);
    controller.setShowUcsLayer(true);
    expect(controller.showUcsLayer, isTrue);
  });

  testWidgets(
    'SeraMoveScreen places map visualization legend in left sidebar and shows traffic weight badge',
    (tester) async {
      const pathProviderChannel = MethodChannel(
        'plugins.flutter.io/path_provider',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, (call) async {
            return Directory.systemTemp.path;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathProviderChannel, null);
      });

      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SeraMoveScreen())),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 800));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final state = tester.state(find.byType(SeraMoveScreen)) as dynamic;
      final controller = state.controller as RouteSearchController;
      controller.setOrigin('N065');
      controller.setDestination('N043');
      controller.setObjective(OptimizationObjective.time);
      controller.setScenario('S03');
      await tester.runAsync(() => controller.search());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);

      final sidebarCard = find.byKey(const Key('sidebar_map_legend_card'));
      expect(sidebarCard, findsOneWidget);
      final sidebarRect = tester.getRect(sidebarCard);
      final mapRect = tester.getRect(find.byType(TransportMapView));

      // Legend card MUST sit inside the left sidebar (to the left of the map).
      expect(
        sidebarRect.right,
        lessThanOrEqualTo(mapRect.left),
        reason:
            'Legend card $sidebarRect must be in left sidebar left of $mapRect',
      );
      expect(
        find.descendant(
          of: sidebarCard,
          matching: find.text('Peta perjalanan'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: sidebarCard,
          matching: find.text('Dataset 1.2.0 | OSMnx Network'),
        ),
        findsOneWidget,
      );
      for (final chipLabel in const [
        'UCS',
        'Greedy',
        'Jalan kaki',
        'Konektor',
        'Kemacetan',
      ]) {
        expect(
          find.descendant(of: sidebarCard, matching: find.text(chipLabel)),
          findsOneWidget,
        );
      }

      // Search results MUST display traffic weight-increase badge for S03 (+15 menit).
      expect(find.byKey(const Key('traffic_weight_badge_ucs')), findsOneWidget);
      expect(
        find.byKey(const Key('traffic_weight_badge_greedy')),
        findsOneWidget,
      );
      expect(find.textContaining('+15 menit'), findsWidgets);
    },
  );
}
