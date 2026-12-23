import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/controllers/route_search_controller.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RouteSearchController controller;

  setUp(() async {
    controller = RouteSearchController();

    await controller.initialize();
  });

  tearDown(() {
    controller.dispose();
  });

  void selectReferenceLocations() {
    controller.setOrigin('N065');

    controller.setDestination('N043');
  }

  test('01 - Dataset initialization', () {
    expect(controller.isReady, isTrue);
    expect(controller.isLoading, isFalse);
    expect(controller.error, isNull);

    expect(controller.repository!.locations.length, 72);
  });

  test('02 - Location coverage', () {
    expect(controller.locations.length, 56);

    expect(controller.uncoveredLocations.length, 16);

    expect(
      controller.locations.every((location) => location.transportCovered),
      isTrue,
    );
  });

  test('03 - Traffic scenarios', () {
    expect(controller.scenarios.length, 6);

    expect(controller.scenarioId, 'S00');
  });

  test('04 - Empty input is rejected', () async {
    expect(controller.canSearch, isFalse);

    await controller.search();

    expect(controller.error, 'INVALID_SEARCH_INPUT');
  });

  test('05 - Same origin and destination', () {
    controller.setOrigin('N065');

    controller.setDestination('N065');

    expect(controller.canSearch, isFalse);
  });

  test('06 - Uncovered location rejected', () {
    final location = controller.uncoveredLocations.first;

    expect(() => controller.setOrigin(location.id), throwsArgumentError);
  });

  test('07 - Valid location selection', () {
    selectReferenceLocations();

    expect(controller.canSearch, isTrue);

    expect(controller.originId, 'N065');

    expect(controller.destinationId, 'N043');
  });

  test('08 - Swap origin and destination', () {
    selectReferenceLocations();

    controller.swapLocations();

    expect(controller.originId, 'N043');

    expect(controller.destinationId, 'N065');
  });

  test('09 - UCS search mode', () async {
    selectReferenceLocations();

    controller.setMode(SearchMode.ucs);

    await controller.search(includeAlternatives: false);

    expect(controller.ucsResult!.found, isTrue);

    expect(controller.greedyResult, isNull);

    expect(controller.ucsResult!.timeMinutes, closeTo(11.4894, 0.0001));

    expect(controller.error, isNull);
  });

  test('10 - Greedy search mode', () async {
    selectReferenceLocations();

    controller.setMode(SearchMode.greedy);

    await controller.search(includeAlternatives: false);

    expect(controller.greedyResult!.found, isTrue);

    expect(controller.ucsResult, isNull);
  });

  test('11 - Compare mode', () async {
    selectReferenceLocations();

    controller.setMode(SearchMode.compare);

    await controller.search(includeAlternatives: false);

    expect(controller.ucsResult!.found, isTrue);

    expect(controller.greedyResult!.found, isTrue);

    expect(controller.isSearching, isFalse);
  });

  test('12 - Distance objective', () async {
    selectReferenceLocations();

    controller.setObjective(OptimizationObjective.distance);

    await controller.search(includeAlternatives: false);

    expect(controller.ucsResult!.totalCost, closeTo(2.7493, 0.0001));
  });

  test('13 - Fare objective', () async {
    selectReferenceLocations();

    controller.setObjective(OptimizationObjective.fare);

    await controller.search(includeAlternatives: false);

    expect(controller.ucsResult!.totalCost, 5000);
  });

  test('14 - Passenger fare display', () async {
    selectReferenceLocations();

    await controller.search(includeAlternatives: false);

    final route = controller.ucsResult!;

    expect(controller.displayedFare(route), 5000);

    controller.setPassengerType(PassengerType.student);

    expect(controller.displayedFare(route), 3500);

    expect(controller.ucsResult, isNotNull);
  });

  test('15 - Normal alternative recommendations', () async {
    selectReferenceLocations();

    await controller.search();

    expect(controller.alternatives, isEmpty);
    expect(controller.yenAnalysisRunCount, 0);

    await controller.analyzeAlternatives();

    expect(controller.alternatives.length, 3);

    expect(controller.recommendedRoutes.length, 1);

    expect(controller.backupRoutes.length, 2);

    expect(controller.recommendedRoutes.first.routeIds, ['03']);
  });

  test('16 - Heavy traffic rerouting', () async {
    selectReferenceLocations();

    controller.setScenario('S03');

    await controller.search();

    expect(controller.ucsResult!.routeIds, ['04', '02']);

    expect(controller.greedyResult!.routeIds, ['03']);

    expect(controller.alternatives, isEmpty);

    await controller.analyzeAlternatives();

    expect(controller.recommendedRoutes.length, 2);

    expect(controller.backupRoutes.length, 1);
  });

  test('17 - Closed traffic segment', () async {
    selectReferenceLocations();

    controller.setScenario('S05');

    await controller.search();

    await controller.analyzeAlternatives();

    final closedIds = controller.selectedScenario!.affectedEdgeIds;

    for (final route in controller.alternatives) {
      expect(route.edges.any((edge) => closedIds.contains(edge.id)), isFalse);
    }
  });

  test('18 - Changing input clears old results', () async {
    selectReferenceLocations();

    await controller.search(includeAlternatives: false);

    expect(controller.ucsResult, isNotNull);

    controller.setScenario('S03');

    expect(controller.ucsResult, isNull);

    expect(controller.greedyResult, isNull);

    expect(controller.alternatives, isEmpty);
  });

  test('19 - Controller reset', () async {
    selectReferenceLocations();

    controller.setScenario('S03');

    await controller.search(includeAlternatives: false);

    controller.reset();

    expect(controller.originId, isNull);

    expect(controller.destinationId, isNull);

    expect(controller.ucsResult, isNull);

    expect(controller.greedyResult, isNull);

    expect(controller.scenarioId, 'S00');

    expect(controller.isReady, isTrue);

    expect(controller.canSearch, isFalse);
  });

  test('20 - Listener notification', () {
    var notifications = 0;

    controller.addListener(() {
      notifications++;
    });

    controller.setOrigin('N065');

    controller.setDestination('N043');

    expect(notifications, greaterThanOrEqualTo(2));
  });
}
