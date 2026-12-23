import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const fixtureDirectory = 'test/fixtures/python_reference_v120';

const dynamicCount = 35640;
const regressionCount = 35640;
const tolerance = 1e-6;

List<Map<String, dynamic>> readFixture(String filename) {
  final file = File('$fixtureDirectory/$filename');

  if (!file.existsSync()) {
    throw FileSystemException('Fixture not found', file.path);
  }

  var content = file.readAsStringSync(encoding: utf8);

  if (content.startsWith('\uFEFF')) {
    content = content.substring(1);
  }

  final decoded = jsonDecode(content);

  if (decoded is! List) {
    throw FormatException('Fixture root must be a JSON array');
  }

  return decoded.map((row) {
    if (row is! Map) {
      throw FormatException('Fixture row must be an object');
    }

    return Map<String, dynamic>.from(row);
  }).toList();
}

bool parseBoolean(dynamic value) {
  final normalized = value.toString().trim().toLowerCase();

  if (normalized == 'true') return true;
  if (normalized == 'false') return false;

  throw FormatException('Invalid boolean: $value');
}

bool? parseOptionalBoolean(dynamic value) {
  if (value == null || value.toString().trim().isEmpty) {
    return null;
  }

  return parseBoolean(value);
}

double? parseOptionalNumber(dynamic value) {
  if (value == null || value.toString().trim().isEmpty) {
    return null;
  }

  final parsed = double.tryParse(value.toString());

  if (parsed == null || !parsed.isFinite) {
    throw FormatException('Invalid number: $value');
  }

  return parsed;
}

void validateCommonFields(
  Map<String, dynamic> row,
  List<String> fields,
) {
  for (final field in fields) {
    if (!row.containsKey(field)) {
      throw FormatException('Missing field: $field');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Map<String, dynamic>> dynamicRows;
  late List<Map<String, dynamic>> regressionRows;

  setUpAll(() {
    dynamicRows = readFixture(
      'dynamic_traffic_time_results_v120.json',
    );

    regressionRows = readFixture(
      'distance_fare_regression_results_v120.json',
    );
  });

  group('SeraMove v1.2.0 Fixture Integrity', () {
    test('Dynamic traffic contains 35,640 records', () {
      expect(dynamicRows.length, dynamicCount);
    });

    test('Distance and fare contain 35,640 records', () {
      expect(regressionRows.length, regressionCount);
    });

    test('Dynamic traffic has correct scenario distribution', () {
      final counts = <String, int>{};

      for (final row in dynamicRows) {
        final scenario = row['scenario'].toString();
        counts[scenario] = (counts[scenario] ?? 0) + 1;
      }

      expect(counts.length, 6);

      for (final scenario in [
        'NORMAL',
        'LIGHT',
        'MEDIUM',
        'HEAVY',
        'SEVERE',
        'CLOSURE',
      ]) {
        expect(counts[scenario], 5940);
      }
    });

    test('Dynamic traffic algorithms are balanced', () {
      final counts = <String, int>{};

      for (final row in dynamicRows) {
        final algorithm = row['algorithm'].toString();
        counts[algorithm] = (counts[algorithm] ?? 0) + 1;
      }

      expect(counts['UCS'], 17820);
      expect(counts['Greedy'], 17820);
    });

    test('Regression objective distribution is correct', () {
      final counts = <String, int>{};

      for (final row in regressionRows) {
        final objective = row['objective'].toString();
        counts[objective] = (counts[objective] ?? 0) + 1;
      }

      expect(counts['distance'], 17820);
      expect(counts['fare'], 17820);
    });

    test('Regression scenario distribution is correct', () {
      final counts = <String, int>{};

      for (final row in regressionRows) {
        final scenario = row['scenario'].toString();
        counts[scenario] = (counts[scenario] ?? 0) + 1;
      }

      expect(counts['NORMAL'], 11880);
      expect(counts['HEAVY'], 11880);
      expect(counts['CLOSURE'], 11880);
    });

    test('All dynamic records have valid required fields', () {
      const required = [
        'origin_id',
        'destination_id',
        'scenario',
        'algorithm',
        'objective',
        'found',
        'valid_journey',
        'closure_violation',
        'distance_km',
        'time_minutes',
        'fare_general',
        'fare_student',
        'routes',
      ];

      for (final row in dynamicRows) {
        validateCommonFields(row, required);

        expect(row['origin_id'].toString().isNotEmpty, true);
        expect(row['destination_id'].toString().isNotEmpty, true);

        parseBoolean(row['found']);
        parseOptionalBoolean(row['valid_journey']);
        parseBoolean(row['closure_violation']);

        final found = parseBoolean(row['found']);

        for (final field in [
          'distance_km',
          'time_minutes',
          'fare_general',
          'fare_student',
          'transfers',
          'normal_time',
          'runtime_ms',
        ]) {
          final value = parseOptionalNumber(row[field]);

          if (field == 'runtime_ms') {
            expect(value, isNotNull);
          } else if (found) {
            expect(
              value,
              isNotNull,
              reason: 'Missing $field for found journey: '
                  '${row['origin_id']} -> ${row['destination_id']}',
            );
          }
        }
      }
    });

    test('All regression records have valid required fields', () {
      const required = [
        'origin_id',
        'destination_id',
        'objective',
        'scenario',
        'algorithm',
        'found',
        'valid_journey',
        'closure_violation',
        'cost',
        'baseline_cost',
        'distance_km',
        'time_minutes',
        'fare_general',
        'fare_student',
      ];

      for (final row in regressionRows) {
        validateCommonFields(row, required);

        parseBoolean(row['found']);
        parseOptionalBoolean(row['valid_journey']);
        parseBoolean(row['closure_violation']);

        for (final field in [
          'cost',
          'baseline_cost',
          'distance_km',
          'time_minutes',
          'fare_general',
          'fare_student',
        ]) {
          parseOptionalNumber(row[field]);
        }
      }
    });

    test('Dynamic reference keys are unique', () {
      final keys = <String>{};

      for (final row in dynamicRows) {
        final key = [
          row['origin_id'],
          row['destination_id'],
          row['scenario'],
          row['algorithm'],
          row['objective'],
        ].join('|');

        expect(keys.add(key), true, reason: 'Duplicate: $key');
      }
    });

    test('Regression reference keys are unique', () {
      final keys = <String>{};

      for (final row in regressionRows) {
        final key = [
          row['origin_id'],
          row['destination_id'],
          row['scenario'],
          row['algorithm'],
          row['objective'],
        ].join('|');

        expect(keys.add(key), true, reason: 'Duplicate: $key');
      }
    });

    test('All found records have valid journeys', () {
      for (final row in [
        ...dynamicRows,
        ...regressionRows,
      ]) {
        final found = parseBoolean(row['found']);
        final valid = parseOptionalBoolean(row['valid_journey']);

        if (found) {
          expect(valid, true);
        }
      }
    });
  });
}


