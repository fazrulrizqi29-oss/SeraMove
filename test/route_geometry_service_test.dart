import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/algorithms/ucs_engine.dart';
import 'package:transit_route_optimizer/transport/algorithms/greedy_engine.dart';
import 'package:transit_route_optimizer/transport/models/graph_edge.dart';
import 'package:transit_route_optimizer/transport/models/route_result.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';
import 'package:transit_route_optimizer/transport/services/route_geometry_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository repository;
  late RouteGeometryService geometry;

  setUpAll(() async {
    repository = await GraphRepository.load();
    geometry = RouteGeometryService(repository);
  });

  RouteResult normalRoute() {
    return UcsEngine(repository).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenario: repository.getScenario('S00'),
    );
  }

  RouteResult heavyRoute() {
    return UcsEngine(repository).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenario: repository.getScenario('S03'),
    );
  }

  test('01 - Origin coordinates', () {
    final point = geometry.locationPoint('N065');

    expect(point, isNotNull);

    final location = repository.getLocation('N065')!;

    expect(point!.latitude, location.latitude);
    expect(point.longitude, location.longitude);
  });

  test('02 - Destination coordinates', () {
    final point = geometry.locationPoint('N043');

    expect(point, isNotNull);

    final location = repository.getLocation('N043')!;

    expect(point!.latitude, location.latitude);
    expect(point.longitude, location.longitude);
  });

  test('03 - Unknown location returns null', () {
    expect(geometry.locationPoint('INVALID'), isNull);
  });

  test('04 - Unknown graph node returns null', () {
    expect(geometry.nodePoint('INVALID'), isNull);
  });

  test('05 - Graph coordinates are valid', () {
    for (final node in repository.nodes.values) {
      final point = geometry.nodePoint(node.id)!;

      expect(point.latitude.isFinite, isTrue);
      expect(point.longitude.isFinite, isTrue);

      expect(point.latitude, inInclusiveRange(-90, 90));
      expect(point.longitude, inInclusiveRange(-180, 180));
    }
  });

  test('06 - Traffic edge geometry', () {
    final edge = repository.getEdge('TR000616')!;

    final segment = geometry.edgeGeometry(edge)!;

    expect(segment.edgeId, 'TR000616');
    expect(segment.routeId, '03');
    expect(segment.isRide, isTrue);
    expect(segment.points.length, 2);
    expect(segment.hasGeometry, isTrue);

    expect(
      segment.points.first.latitude,
      closeTo(-6.109688174833267, 0.00000001),
    );

    expect(
      segment.points.last.longitude,
      closeTo(106.18215385061858, 0.00000001),
    );
  });

  test('07 - Normal UCS route points', () {
    final route = normalRoute();

    expect(route.found, isTrue);

    final points = geometry.routePoints(route);

    expect(points.length, greaterThanOrEqualTo(2));

    final origin = geometry.locationPoint('N065')!;
    final destination = geometry.locationPoint('N043')!;

    expect(points.first.latitude, origin.latitude);
    expect(points.first.longitude, origin.longitude);

    expect(points.last.latitude, destination.latitude);
    expect(points.last.longitude, destination.longitude);
  });

  test('08 - Normal ride segments', () {
    final segments = geometry.rideSegments(normalRoute());

    expect(segments.length, 2);

    expect(segments.map((segment) => segment.edgeId).toList(), [
      'TR000616',
      'TR000617',
    ]);
  });

  test('09 - Walking segment classification', () {
    final segments = geometry.walkingSegments(normalRoute());

    expect(segments, isNotEmpty);

    expect(segments.every((segment) => segment.isWalking), isTrue);
  });

  test('10 - Normal route has no transfer marker', () {
    final route = normalRoute();

    expect(route.transferCount, 0);

    expect(geometry.transferPoints(route), isEmpty);
  });

  test('11 - Heavy traffic transfer marker', () {
    final route = heavyRoute();

    expect(route.routeIds, ['04', '02']);
    expect(route.transferCount, 1);

    expect(geometry.transferPoints(route).length, 1);
  });

  test('12 - Normal scenario has no traffic overlay', () {
    expect(geometry.trafficSegments(repository.getScenario('S00')), isEmpty);
  });

  test('13 - Heavy scenario has two traffic segments', () {
    final segments = geometry.trafficSegments(repository.getScenario('S03'));

    expect(segments.length, 2);

    expect(segments.map((segment) => segment.edgeId).toSet(), {
      'TR000616',
      'TR000617',
    });
  });

  test('14 - Closed segments remain visible as overlay', () {
    final scenario = repository.getScenario('S05')!;

    final route = UcsEngine(repository).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenario: scenario,
    );

    final overlay = geometry.trafficSegments(scenario);

    expect(route.found, isTrue);
    expect(overlay.length, 2);

    expect(
      route.edges.any((edge) => scenario.affectedEdgeIds.contains(edge.id)),
      isFalse,
    );
  });

  test('15 - Geometry does not modify algorithm results', () {
    final route = GreedyEngine(repository).search(
      originId: 'N065',
      destinationId: 'N043',
      objective: OptimizationObjective.time,
      scenario: repository.getScenario('S03'),
    );

    final originalCost = route.totalCost;
    final originalDistance = route.distanceKm;
    final originalTime = route.timeMinutes;

    geometry.routePoints(route);
    geometry.routeSegments(route);
    geometry.transferPoints(route);

    expect(route.totalCost, originalCost);
    expect(route.distanceKm, originalDistance);
    expect(route.timeMinutes, originalTime);

    expect(repository.nodes.length, 912);
    expect(repository.edges.length, 4408);
  });
}
