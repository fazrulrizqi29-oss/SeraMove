import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:transit_route_optimizer/algorithms/history_store.dart';
import 'package:transit_route_optimizer/algorithms/route_engine.dart';
import 'package:transit_route_optimizer/widgets/calculation_table_panel.dart';
import 'package:transit_route_optimizer/widgets/transit_map_view.dart';

const ids = ['RAU', 'ALN', 'MCD', 'KKL', 'MOS', 'RSB', 'RSK', 'PAS', 'STY'];

// Bobot referensi dalam meter.
const expectedWeights = <String, int>{
  'RAU-ALN': 3000,
  'RAU-RSK': 2200,
  'RAU-STY': 2200,
  'ALN-RSK': 900,
  'ALN-KKL': 1200,
  'KKL-RSK': 700,
  'KKL-PAS': 700,
  'RSK-RSB': 850,
  'RSK-MCD': 1300,
  'RSB-PAS': 850,
  'RSB-MCD': 1000,
  'MCD-STY': 550,
  'MCD-MOS': 2700,
  'STY-MOS': 2200,
};

int? edgeWeight(String a, String b) {
  return expectedWeights['$a-$b'] ?? expectedWeights['$b-$a'];
}

// Perhitungan independen untuk memvalidasi hasil UCS.
// Floyd-Warshall menggunakan bobot meter.
List<List<int>> referenceDistances() {
  const infinity = 1000000000;
  final n = ids.length;

  final d = List.generate(
    n,
    (i) => List.generate(
      n,
      (j) => i == j ? 0 : edgeWeight(ids[i], ids[j]) ?? infinity,
    ),
  );

  for (var k = 0; k < n; k++) {
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        final alternative = d[i][k] + d[k][j];

        if (alternative < d[i][j]) {
          d[i][j] = alternative;
        }
      }
    }
  }

  return d;
}

// Rumus Haversine independen.
double haversine(GraphNode a, GraphNode b) {
  const radius = 6371.0;

  double radians(double value) => value * math.pi / 180;

  final dLat = radians(b.latitude - a.latitude);
  final dLon = radians(b.longitude - a.longitude);

  final x =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(radians(a.latitude)) *
          math.cos(radians(b.latitude)) *
          math.pow(math.sin(dLon / 2), 2);

  return 2 * radius * math.asin(math.sqrt(x.clamp(0.0, 1.0)));
}

void validatePath(RouteResult result, String start, String goal) {
  expect(result.found, isTrue);
  expect(result.path.first.id, start);
  expect(result.path.last.id, goal);

  final pathIds = result.path.map((n) => n.id).toList();

  expect(pathIds.toSet().length, pathIds.length);

  var totalMeters = 0;

  for (var i = 0; i < pathIds.length - 1; i++) {
    final weight = edgeWeight(pathIds[i], pathIds[i + 1]);

    expect(weight, isNotNull);
    totalMeters += weight!;
  }

  expect(result.totalDistance, closeTo(totalMeters / 1000, 0.000001));

  expect(result.searchOrder.first, start);
  expect(result.searchOrder.last, goal);
  expect(result.visitedCount, result.searchOrder.length);
  expect(result.steps.length, result.searchOrder.length);
}

// Memeriksa prioritas pemilihan node setiap iterasi.
void validatePriority(RouteResult result, String destination, bool isUcs) {
  final goal = RouteEngine.findNodeById(destination);

  for (var i = 0; i < result.steps.length; i++) {
    final step = result.steps[i];

    expect(step.currentNodeId, result.searchOrder[i]);

    final current = RouteEngine.findNodeById(step.currentNodeId);

    final expectedPriority = isUcs
        ? step.currentCost
        : haversine(current, goal);

    expect(step.priorityValue, closeTo(expectedPriority, 0.000001));

    // Periksa rumus setiap baris tabel.
    for (final row in step.tableRows) {
      final node = RouteEngine.findNodeById(row.nodeId);

      expect(row.hCost, closeTo(haversine(node, goal), 0.000001));

      expect(row.fCost, closeTo(isUcs ? row.gCost : row.hCost, 0.000001));
    }

    if (i == 0) {
      expect(step.currentCost, closeTo(0, 0.000001));
      continue;
    }

    final previous = result.steps[i - 1];

    final candidates = previous.tableRows
        .where((row) => previous.frontierIds.contains(row.nodeId))
        .toList();

    expect(candidates, isNotEmpty);

    final selected = candidates.firstWhere(
      (row) => row.nodeId == step.currentNodeId,
    );

    double score(NodeCalculationRow row) {
      return isUcs
          ? row.gCost
          : haversine(RouteEngine.findNodeById(row.nodeId), goal);
    }

    final best = candidates.map(score).reduce((a, b) => a < b ? a : b);

    expect(score(selected), closeTo(best, 0.000001));
  }
}

void main() {
  final reference = referenceDistances();

  test('Data 9 lokasi dan 14 bobot Google Maps', () {
    expect(RouteEngine.nodes.length, 9);
    expect(RouteEngine.edges.length, 14);

    expect(RouteEngine.nodes.map((n) => n.id).toSet(), ids.toSet());

    final uniqueEdges = <String>{};

    for (final edge in RouteEngine.edges) {
      final expected = edgeWeight(edge.from, edge.to);

      expect(expected, isNotNull);

      expect(edge.distance, closeTo(expected! / 1000, 0.000001));

      final pair = [edge.from, edge.to]..sort();

      expect(uniqueEdges.add(pair.join('-')), isTrue);
    }
  });

  test('Presisi jarak dua angka desimal', () {
    expect(formatDistanceKm(0.85), '0.85 km');
    expect(formatDistanceKm(0.55), '0.55 km');
    expect(formatDistanceKm(2.75), '2.75 km');
    expect(formatDistanceKm(3.6), '3.60 km');
    expect(formatDistanceKm(3.0), '3.00 km');
  });

  group('Validasi 72 pasangan UCS dan Greedy', () {
    for (var i = 0; i < ids.length; i++) {
      for (var j = 0; j < ids.length; j++) {
        if (i == j) continue;

        final start = ids[i];
        final goal = ids[j];
        final minimumKm = reference[i][j] / 1000;

        test('$start menuju $goal', () {
          final ucs = RouteEngine.runUcs(start, goal);
          final greedy = RouteEngine.runGreedy(start, goal);

          validatePath(ucs, start, goal);
          validatePath(greedy, start, goal);

          validatePriority(ucs, goal, true);
          validatePriority(greedy, goal, false);

          // UCS wajib menghasilkan jarak minimum.
          expect(ucs.totalDistance, closeTo(minimumKm, 0.000001));

          // Greedy boleh sama atau lebih panjang.
          expect(
            greedy.totalDistance + 0.000001,
            greaterThanOrEqualTo(minimumKm),
          );
        });
      }
    }
  });

  test('Contoh UCS Alun-Alun menuju McDonalds', () {
    final result = RouteEngine.runUcs('ALN', 'MCD');

    expect(result.totalDistance, closeTo(2.20, 0.000001));

    expect(result.path.map((n) => n.id).toList(), ['ALN', 'RSK', 'MCD']);
  });

  testWidgets('Tabel menampilkan bobot 0.85 tanpa pembulatan', (tester) async {
    final ucs = RouteEngine.runUcs('RSK', 'RSB');
    final greedy = RouteEngine.runGreedy('RSK', 'RSB');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CalculationTablePanel(
            mode: 'UCS',
            hasStarted: true,
            ucsRoute: ucs,
            ucsStep: ucs.steps.last,
            ucsDone: true,
            greedyRoute: greedy,
            greedyStep: greedy.steps.last,
            greedyDone: true,
          ),
        ),
      ),
    );

    expect(find.text('0.85'), findsWidgets);
    expect(find.textContaining('Total: 0.85 km'), findsOneWidget);
  });

  test('Riwayat rute baru dapat disimpan', () async {
    SharedPreferences.setMockInitialValues({});

    await HistoryStore.save(
      origin: 'Alun-Alun Kota Serang',
      destination: "McDonald's Serang",
      algorithm: 'UCS',
      distance: 2.75,
    );

    final items = await HistoryStore.getAll();

    expect(items.length, 1);
    expect(items.first['origin'], 'Alun-Alun Kota Serang');

    await HistoryStore.clear();
    expect(await HistoryStore.getAll(), isEmpty);
  });
}
