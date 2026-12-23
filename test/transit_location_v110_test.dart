import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/models/transit_location.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<TransitLocation> legacyLocations;
  late List<TransitLocation> newLocations;

  Future<List<TransitLocation>> loadLocations(String directory) async {
    final raw = await rootBundle.loadString('$directory/locations.json');

    final data = jsonDecode(raw) as List;

    return data.map((item) {
      return TransitLocation.fromJson(Map<String, dynamic>.from(item as Map));
    }).toList();
  }

  setUpAll(() async {
    legacyLocations = await loadLocations('assets/data');

    newLocations = await loadLocations('assets/data_v1_1_0');
  });

  test('01 - Legacy dataset retains 72 locations', () {
    expect(legacyLocations.length, 72);
  });

  test('02 - Legacy dataset retains 56 covered locations', () {
    expect(legacyLocations.where((item) => item.transportCovered).length, 56);
  });

  test('03 - Legacy origin and destination fallback', () {
    final location = TransitLocation.fromJson({
      'id': 'TEST01',
      'name': 'Test Location',
      'latitude': -6.1,
      'longitude': 106.1,
      'transport_covered': true,
    });

    expect(location.originNodeId, 'ORIGIN_TEST01');
    expect(location.destinationNodeId, 'DEST_TEST01');
    expect(location.hasExplicitNodeReferences, isFalse);
  });

  test('04 - Dataset v1.1.0 contains 72 locations', () {
    expect(newLocations.length, 72);
  });

  test('05 - Dataset v1.1.0 contains 55 covered locations', () {
    expect(newLocations.where((item) => item.transportCovered).length, 55);
  });

  test('06 - Dataset v1.1.0 contains 17 uncovered locations', () {
    expect(newLocations.where((item) => !item.transportCovered).length, 17);
  });

  test('07 - All v1.1.0 locations have explicit OD references', () {
    expect(
      newLocations.every((item) => item.hasExplicitNodeReferences),
      isTrue,
    );
  });

  test('08 - Explicit references take precedence over fallback', () {
    final location = TransitLocation.fromJson({
      'id': 'TEST02',
      'name': 'Test Location',
      'latitude': -6.1,
      'longitude': 106.1,
      'transport_covered': true,
      'origin_node_id': 'CUSTOM_ORIGIN',
      'destination_node_id': 'CUSTOM_DESTINATION',
    });

    expect(location.originNodeId, 'CUSTOM_ORIGIN');
    expect(location.destinationNodeId, 'CUSTOM_DESTINATION');
    expect(location.hasExplicitNodeReferences, isTrue);
  });

  test('09 - Location IDs remain unique', () {
    expect(newLocations.map((item) => item.id).toSet().length, 72);
  });

  test('10 - Location coordinates remain valid', () {
    for (final location in newLocations) {
      expect(location.latitude.isFinite, isTrue);
      expect(location.longitude.isFinite, isTrue);

      expect(location.latitude, inInclusiveRange(-90.0, 90.0));

      expect(location.longitude, inInclusiveRange(-180.0, 180.0));
    }
  });

  test('11 - Reference origin Pasar Induk Rau', () {
    final location = newLocations.firstWhere((item) => item.id == 'N065');

    expect(location.transportCovered, isTrue);
    expect(location.originNodeId, 'ORIGIN_N065');
  });

  test('12 - Reference destination Mall of Serang', () {
    final location = newLocations.firstWhere((item) => item.id == 'N043');

    expect(location.transportCovered, isTrue);
    expect(location.destinationNodeId, 'DEST_N043');
  });

  test('13 - Polda Banten is uncovered in v1.1.0', () {
    final location = newLocations.firstWhere((item) => item.id == 'N026');

    expect(location.transportCovered, isFalse);
  });

  test('14 - Additional JSON metadata is retained', () {
    final location = TransitLocation.fromJson({
      'id': 'TEST03',
      'name': 'Metadata Test',
      'latitude': -6.1,
      'longitude': 106.1,
      'transport_covered': true,
      'custom_metadata': 'preserved',
    });

    expect(location.additionalMetadata['custom_metadata'], 'preserved');
  });

  test('15 - Additional metadata map cannot be modified', () {
    final location = newLocations.first;

    expect(
      () => location.additionalMetadata['id'] = 'CHANGED',
      throwsUnsupportedError,
    );
  });
}
