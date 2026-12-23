import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/models/location_group.dart';
import 'package:transit_route_optimizer/transport/repositories/graph_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GraphRepository graph;

  setUpAll(() async {
    graph = await GraphRepository.load(assetDirectory: 'assets/data_v1_2_0');
  });

  test('dataset contains five intersection groups', () {
    final groups = LocationGroup.build(
      graph.locations.values,
      coveredOnly: false,
    ).where((group) => group.isIntersection).toList();

    expect(groups.length, 5);

    expect(
      groups.fold<int>(0, (total, group) => total + group.accessPointCount),
      12,
    );
  });

  test('intersection IDs and members are preserved', () {
    final expected = {
      'INT001': {'N001', 'N015'},
      'INT002': {'N002', 'N011'},
      'INT003': {'N004', 'N010'},
      'INT004': {'N005', 'N008', 'N009', 'N016'},
      'INT005': {'N006', 'N012'},
    };

    final groups = LocationGroup.build(
      graph.locations.values,
      coveredOnly: false,
    ).where((group) => group.isIntersection);

    for (final group in groups) {
      final groupId = group.locations.first.locationGroupId;

      expect(group.locations.map((l) => l.id).toSet(), expected[groupId]);
    }
  });

  test('covered picker retains all covered location IDs', () {
    final groups = LocationGroup.build(graph.locations.values);

    final ids = groups
        .expand((group) => group.locations)
        .map((location) => location.id)
        .toList();

    final expected = graph.locations.values
        .where((location) => location.transportCovered)
        .map((location) => location.id)
        .toSet();

    expect(ids.length, 55);
    expect(ids.toSet(), expected);
    expect(ids.length, ids.toSet().length);
  });

  test('uncovered locations cannot enter default picker', () {
    final groups = LocationGroup.build(graph.locations.values);

    for (final group in groups) {
      for (final location in group.locations) {
        expect(location.transportCovered, isTrue);
      }
    }

    expect(groups.any((group) => group.key == 'group:INT001'), isFalse);
  });

  test('uncovered group remains available for information', () {
    final groups = LocationGroup.build(
      graph.locations.values.where((location) => !location.transportCovered),
      coveredOnly: false,
    );

    final warungPojok = groups.firstWhere(
      (group) => group.key == 'group:INT001',
    );

    expect(warungPojok.accessPointCount, 2);
    expect(warungPojok.name, 'Simpang Warung Pojok');
  });

  test('search by intersection name is case insensitive', () {
    final groups = LocationGroup.build(
      graph.locations.values,
      query: 'SIMPANG CICERI',
    );

    final ciceri = groups.firstWhere((group) => group.key == 'group:INT002');

    expect(ciceri.locations.map((location) => location.id).toSet(), {
      'N002',
      'N011',
    });
  });

  test('search by group ID retains its members', () {
    final groups = LocationGroup.build(
      graph.locations.values,
      query: 'INT004',
      coveredOnly: false,
    );

    expect(groups.length, 1);
    expect(groups.single.accessPointCount, 4);
  });

  test('search by exact location ID retains identity', () {
    final groups = LocationGroup.build(
      graph.locations.values,
      query: 'N005',
      coveredOnly: false,
    );

    expect(groups.length, 1);
    expect(groups.single.locations.single.id, 'N005');
  });

  test('search supports original location names', () {
    final location = graph.locations['N005']!;

    expect(location.originalName, isNotNull);

    final groups = LocationGroup.build(
      graph.locations.values,
      query: location.originalName!,
      coveredOnly: false,
    );

    expect(
      groups
          .expand((group) => group.locations)
          .any((item) => item.id == location.id),
      isTrue,
    );
  });

  test('excluded access point does not exclude entire group', () {
    final groups = LocationGroup.build(
      graph.locations.values,
      query: 'INT004',
      excludedId: 'N005',
      coveredOnly: false,
    );

    expect(groups.single.locations.map((location) => location.id).toSet(), {
      'N008',
      'N009',
      'N016',
    });
  });

  test('selected access points have distinct display labels', () {
    final locations = [
      graph.locations['N005']!,
      graph.locations['N008']!,
      graph.locations['N009']!,
      graph.locations['N016']!,
    ];

    expect(locations.map((location) => location.displayName).toSet().length, 4);

    for (final location in locations) {
      expect(location.displayName, contains(location.id));
      expect(location.displayName, contains('Simpang Alun-Alun'));
    }
  });

  test('grouping preserves original objects and graph references', () {
    final groups = LocationGroup.build(
      graph.locations.values,
      coveredOnly: false,
    );

    for (final group in groups) {
      for (final location in group.locations) {
        final original = graph.locations[location.id]!;

        expect(identical(location, original), isTrue);
        expect(location.originNodeId, original.originNodeId);
        expect(location.destinationNodeId, original.destinationNodeId);
        expect(location.latitude, original.latitude);
        expect(location.longitude, original.longitude);
      }
    }
  });

  test('unknown search returns no groups', () {
    expect(
      LocationGroup.build(
        graph.locations.values,
        query: 'unknown_location_123456',
      ),
      isEmpty,
    );
  });

  test('legacy dataset remains compatible', () async {
    final legacy = await GraphRepository.load(
      assetDirectory: 'assets/data_v1_1_0',
    );

    final groups = LocationGroup.build(legacy.locations.values);

    expect(
      groups.fold<int>(0, (total, group) => total + group.accessPointCount),
      legacy.coveredLocations.length,
    );

    for (final location in legacy.locations.values) {
      expect(location.displayName, location.name);
      expect(location.isGrouped, isFalse);
    }
  });
}
