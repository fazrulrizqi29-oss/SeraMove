import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:transit_route_optimizer/transport/repositories/geometry_repository.dart';

class MemoryGeometryBundle extends CachingAssetBundle {
  final String content;

  MemoryGeometryBundle(this.content);

  @override
  Future<ByteData> load(String key) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    return ByteData.sublistView(bytes);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GeometryRepository repository;
  late Map<String, dynamic> sample;

  setUpAll(() async {
    repository = await GeometryRepository.load();

    final raw = await rootBundle.loadString(repository.assetPath);

    sample = Map<String, dynamic>.from((jsonDecode(raw) as List).first as Map);
  });

  test('01 - Load geometry asset', () {
    expect(repository.count, 4400);
    expect(repository.isEmpty, isFalse);
  });

  test('02 - Default asset path', () {
    expect(
      repository.assetPath,
      'assets/data_v1_1_0/transport_edge_geometries.json',
    );
  });

  test('03 - Geometry lookup', () {
    final geometry = repository.getGeometry('TR000616');

    expect(geometry, isNotNull);
    expect(geometry!.coordinates.length, 86);
  });

  test('04 - Missing geometry lookup returns null', () {
    expect(repository.getGeometry('UNKNOWN'), isNull);
  });

  test('05 - Required geometry lookup', () {
    final geometry = repository.requireGeometry('TR000616');

    expect(geometry.edgeId, 'TR000616');
  });

  test('06 - Required missing geometry throws error', () {
    expect(() => repository.requireGeometry('UNKNOWN'), throwsStateError);
  });

  test('07 - Geometry existence check', () {
    expect(repository.containsGeometry('TR000616'), isTrue);
    expect(repository.containsGeometry('UNKNOWN'), isFalse);
  });

  test('08 - LineString distribution', () {
    expect(repository.lineGeometries.length, 3085);
  });

  test('09 - Point distribution', () {
    expect(repository.pointGeometries.length, 1315);
  });

  test('10 - Ride geometry distribution', () {
    expect(repository.rideGeometries.length, 234);
  });

  test('11 - Walking geometry distribution', () {
    expect(repository.walkingGeometries.length, 3654);
  });

  test('12 - Activity geometry distribution', () {
    expect(repository.activityGeometries.length, 512);
  });

  test('13 - Coordinate count', () {
    expect(repository.totalCoordinateCount, 36530);
  });

  test('14 - Significant connector distribution', () {
    expect(repository.significantConnectors.length, 444);
  });

  test('15 - Long connector distribution', () {
    expect(repository.longConnectors.length, 158);
  });

  test('16 - Warning records retained', () {
    expect(
      repository.warningGeometries.any(
        (geometry) => geometry.edgeId == 'TR000993',
      ),
      isTrue,
    );

    expect(
      repository.warningGeometries.any(
        (geometry) => geometry.edgeId == 'TR000998',
      ),
      isTrue,
    );
  });

  test('17 - Field verification status retained', () {
    expect(repository.all.every((geometry) => !geometry.fieldVerified), isTrue);
  });

  test('18 - Geometry source distribution', () {
    final distribution = repository.geometrySourceDistribution;

    expect(distribution['OSMnx_walk'], 2886);
    expect(distribution['OSM_transit_ride_geometry'], 234);

    expect(distribution.values.fold<int>(0, (sum, value) => sum + value), 4400);
  });

  test('19 - Route and direction filtering', () {
    final records = repository.geometriesByRoute('03', direction: 'inbound');

    expect(records, isNotEmpty);

    expect(
      records.every(
        (geometry) =>
            geometry.routeId == '03' && geometry.direction == 'inbound',
      ),
      isTrue,
    );

    expect(records.any((geometry) => geometry.edgeId == 'TR000616'), isTrue);
  });

  test('20 - Ordered geometry batch lookup', () {
    const ids = [
      'TR000993',
      'TR000215',
      'TR000616',
      'TR000617',
      'TR000220',
      'TR000998',
    ];

    final records = repository.getGeometries(ids);

    expect(records.map((geometry) => geometry.edgeId).toList(), ids);
  });

  test('21 - Repository map is immutable', () {
    expect(() => repository.geometries.clear(), throwsUnsupportedError);
  });

  test('22 - Filtered lists are immutable', () {
    expect(() => repository.rideGeometries.clear(), throwsUnsupportedError);
  });

  test('23 - Summary consistency', () {
    final summary = repository.summary;

    expect(summary['geometry_count'], 4400);
    expect(summary['coordinate_count'], 36530);
    expect(summary['linestring_count'], 3085);
    expect(summary['point_count'], 1315);
    expect(summary['ride_count'], 234);
    expect(summary['walking_count'], 3654);
    expect(summary['activity_count'], 512);
    expect(summary['field_verified_count'], 0);
  });

  test('24 - Reject duplicate geometry IDs', () async {
    final bundle = MemoryGeometryBundle(jsonEncode([sample, sample]));

    await expectLater(
      GeometryRepository.load(bundle: bundle),
      throwsFormatException,
    );
  });

  test('25 - Reject invalid geometry record', () async {
    final invalid = Map<String, dynamic>.from(sample);

    invalid['geometry_valid'] = false;

    final bundle = MemoryGeometryBundle(jsonEncode([invalid]));

    await expectLater(
      GeometryRepository.load(bundle: bundle),
      throwsFormatException,
    );
  });

  test('26 - Reject non-array JSON', () async {
    final bundle = MemoryGeometryBundle(jsonEncode({'geometry': sample}));

    await expectLater(
      GeometryRepository.load(bundle: bundle),
      throwsFormatException,
    );
  });

  test('27 - Reject empty geometry array', () async {
    final bundle = MemoryGeometryBundle('[]');

    await expectLater(
      GeometryRepository.load(bundle: bundle),
      throwsFormatException,
    );
  });

  test('28 - Normalize trailing directory slash', () async {
    final bundle = MemoryGeometryBundle(jsonEncode([sample]));

    final result = await GeometryRepository.load(
      bundle: bundle,
      assetDirectory: 'assets/data_v1_1_0/',
    );

    expect(result.assetDirectory, 'assets/data_v1_1_0');
    expect(result.count, 1);
  });

  test('29 - Reject empty asset directory', () async {
    await expectLater(
      GeometryRepository.load(assetDirectory: ' '),
      throwsArgumentError,
    );
  });

  test('30 - Reject invalid asset filename', () async {
    await expectLater(
      GeometryRepository.load(assetFilename: '../geometry.json'),
      throwsArgumentError,
    );
  });

  test('31 - Reject empty geometry ID', () async {
    final invalid = Map<String, dynamic>.from(sample);

    invalid['edge_id'] = '';

    final bundle = MemoryGeometryBundle(jsonEncode([invalid]));

    await expectLater(
      GeometryRepository.load(bundle: bundle),
      throwsFormatException,
    );
  });

  test('32 - Repeated lookup reuses geometry object', () {
    final first = repository.requireGeometry('TR000616');
    final second = repository.requireGeometry('TR000616');

    expect(identical(first, second), isTrue);
  });

  test('33 - Independent repository instances', () async {
    final bundle = MemoryGeometryBundle(jsonEncode([sample]));

    final other = await GeometryRepository.load(bundle: bundle);

    expect(other.count, 1);
    expect(repository.count, 4400);

    expect(identical(other.geometries, repository.geometries), isFalse);
  });

  test('34 - Drawable network excludes all Point geometries', () {
    expect(repository.drawableGeometries, isNotEmpty);

    expect(
      repository.drawableGeometries.every(
        (geometry) => geometry.isLineString && geometry.canRenderNetwork,
      ),
      isTrue,
    );
  });

  test('35 - Print geometry repository summary', () {
    // ignore: avoid_print
    print(const JsonEncoder.withIndent('  ').convert(repository.summary));
  });
}
