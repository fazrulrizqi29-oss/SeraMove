import 'dart:math' as math;

import '../algorithms/transport_heuristic.dart';
import '../controllers/route_search_controller.dart';
import '../models/dynamic_traffic_plan.dart';
import '../models/graph_edge.dart';
import '../models/graph_node.dart';
import '../models/route_result.dart';
import '../repositories/graph_repository.dart';
import '../services/route_display_resolver.dart';

/// Formats a numeric value using Indonesian decimal comma notation with
/// a maximum of two decimal places by default for clean UI presentation.
/// Internal algorithm calculations remain unrounded.
String formatIndoNumber(double value, {int decimals = 2}) {
  if (!value.isFinite) {
    return '-';
  }

  final fixed = value.toStringAsFixed(decimals);
  final zeroPattern = decimals > 0 ? '-0.${'0' * decimals}' : '-0';
  final normalized = fixed == zeroPattern ? fixed.substring(1) : fixed;
  return normalized.replaceAll('.', ',');
}

String formatIndoRupiah(num value) {
  final rounded = value.round();
  final isNegative = rounded < 0;
  final digits = rounded.abs().toString();
  final buffer = StringBuffer();

  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[i]);
  }

  return '${isNegative ? '-' : ''}Rp$buffer';
}

String objectiveIndonesianLabel(OptimizationObjective objective) {
  switch (objective) {
    case OptimizationObjective.distance:
      return 'Jarak';
    case OptimizationObjective.time:
      return 'Waktu';
    case OptimizationObjective.fare:
      return 'Tarif';
  }
}

String objectiveUnitLabel(OptimizationObjective objective) {
  switch (objective) {
    case OptimizationObjective.distance:
      return 'km';
    case OptimizationObjective.time:
      return 'menit';
    case OptimizationObjective.fare:
      return 'Rp';
  }
}

String formatObjectiveValue(double value, OptimizationObjective objective) {
  if (objective == OptimizationObjective.fare) {
    return formatIndoRupiah(value);
  }
  return '${formatIndoNumber(value)} ${objectiveUnitLabel(objective)}';
}

class HeuristicCalculationDetail {
  final OptimizationObjective objective;
  final bool isGoalNode;
  final bool isZeroFareState;
  final double nodeLat;
  final double nodeLon;
  final double goalLat;
  final double goalLon;
  final double phi1Rad;
  final double phi2Rad;
  final double deltaPhiRad;
  final double deltaLambdaRad;
  final double aValue;
  final double cValue;
  final double earthRadiusKm;
  final double referenceSpeedKmh;
  final double haversineDistanceKm;
  final int fareGeneralIdr;
  final double value;

  const HeuristicCalculationDetail({
    required this.objective,
    required this.isGoalNode,
    required this.isZeroFareState,
    required this.nodeLat,
    required this.nodeLon,
    required this.goalLat,
    required this.goalLon,
    required this.phi1Rad,
    required this.phi2Rad,
    required this.deltaPhiRad,
    required this.deltaLambdaRad,
    required this.aValue,
    required this.cValue,
    required this.earthRadiusKm,
    required this.referenceSpeedKmh,
    required this.haversineDistanceKm,
    required this.fareGeneralIdr,
    required this.value,
  });

  List<String> formulaLines() {
    if (isGoalNode) {
      return [
        'Simpul saat ini adalah simpul tujuan.',
        'h(n) = ${formatObjectiveValue(0, objective)}',
      ];
    }

    if (objective == OptimizationObjective.fare) {
      if (isZeroFareState) {
        return [
          'Penumpang sedang berada di atas kendaraan atau turun kendaraan.',
          'Tidak dikenakan biaya naik baru untuk menuju tujuan dari state ini.',
          'h(n) = Rp0',
        ];
      }
      return [
        'Penumpang belum berada di atas kendaraan sehingga minimal perlu 1 kali naik.',
        'h(n) = tarif umum per naik = ${formatIndoRupiah(fareGeneralIdr)}',
      ];
    }

    final lines = <String>[
      'φ₁ = ${formatIndoNumber(nodeLat, decimals: 6)}° = ${formatIndoNumber(phi1Rad, decimals: 6)} rad',
      'φ₂ = ${formatIndoNumber(goalLat, decimals: 6)}° = ${formatIndoNumber(phi2Rad, decimals: 6)} rad',
      'Δφ = φ₂ − φ₁ = ${formatIndoNumber(deltaPhiRad, decimals: 6)} rad',
      'Δλ = λ₂ − λ₁ = ${formatIndoNumber(deltaLambdaRad, decimals: 6)} rad',
      'a = sin²(Δφ/2) + cos(φ₁) × cos(φ₂) × sin²(Δλ/2) = ${formatIndoNumber(aValue, decimals: 8)}',
      'c = 2 × atan2(√a, √(1−a)) = ${formatIndoNumber(cValue, decimals: 8)} rad',
      'R = ${formatIndoNumber(earthRadiusKm, decimals: 4)} km',
      'h_jarak = R × c = ${formatIndoNumber(earthRadiusKm, decimals: 4)} × ${formatIndoNumber(cValue, decimals: 8)} = ${formatIndoNumber(haversineDistanceKm)} km',
    ];

    if (objective == OptimizationObjective.time) {
      final speed = formatIndoNumber(referenceSpeedKmh, decimals: 1);
      lines.add(
        'h(n) = (h_jarak / v_ref) × 60 = (${formatIndoNumber(haversineDistanceKm)} / $speed) × 60 = ${formatIndoNumber(value)} menit',
      );
    } else {
      lines.add('h(n) = ${formatIndoNumber(value)} km');
    }

    return lines;
  }
}

class CalculationStep {
  final int number;
  final String nodeId;
  final String nodeName;
  final String nodeType;
  final String? edgeId;
  final String? edgeType;
  final String? routeId;
  final String? direction;
  final String activityLabel;
  final String? secondaryActivityLabel;
  final String? segmentLabel;
  final double parentCost;
  final double edgeCost;
  final double gValue;
  final double? hValue;
  final double fValue;
  final double distanceKm;
  final double timeMinutes;
  final int fareGeneralIdr;
  final int fareStudentIdr;
  final double congestionFactor;
  final bool hasNoDistanceImpact;
  final bool isBoardingOrAlighting;
  final String gFormulaText;
  final HeuristicCalculationDetail? heuristicDetail;

  const CalculationStep({
    required this.number,
    required this.nodeId,
    required this.nodeName,
    required this.nodeType,
    required this.edgeId,
    required this.edgeType,
    required this.routeId,
    required this.direction,
    required this.activityLabel,
    this.secondaryActivityLabel,
    this.segmentLabel,
    required this.parentCost,
    required this.edgeCost,
    required this.gValue,
    required this.hValue,
    required this.fValue,
    required this.distanceKm,
    required this.timeMinutes,
    required this.fareGeneralIdr,
    required this.fareStudentIdr,
    required this.congestionFactor,
    required this.hasNoDistanceImpact,
    required this.isBoardingOrAlighting,
    required this.gFormulaText,
    required this.heuristicDetail,
  });

  bool get isStart => number == 1;

  bool get isGoal => activityLabel == 'Tujuan tercapai';
}

class AlgorithmCalculationTrace {
  final String algorithm;
  final String algorithmFullName;
  final bool isGreedy;
  final OptimizationObjective objective;
  final PassengerType passengerType;
  final String? scenarioName;
  final List<CalculationStep> steps;
  final double totalDistanceKm;
  final double totalTimeMinutes;
  final int totalFareGeneralIdr;
  final int totalFareStudentIdr;
  final double totalCost;
  final int transferCount;
  final int expandedNodes;
  final double executionTimeMs;

  AlgorithmCalculationTrace({
    required this.algorithm,
    required this.algorithmFullName,
    required this.isGreedy,
    required this.objective,
    required this.passengerType,
    required this.scenarioName,
    required List<CalculationStep> steps,
    required this.totalDistanceKm,
    required this.totalTimeMinutes,
    required this.totalFareGeneralIdr,
    required this.totalFareStudentIdr,
    required this.totalCost,
    required this.transferCount,
    required this.expandedNodes,
    required this.executionTimeMs,
  }) : steps = List.unmodifiable(steps);

  int get finalPathNodeCount => steps.length;

  String get objectiveLabel => objectiveIndonesianLabel(objective);

  String get unitLabel => objectiveUnitLabel(objective);

  String get priorityFormulaLabel => isGreedy ? 'F(n) = h(n)' : 'F(n) = g(n)';

  String get ruleSummary => isGreedy
      ? 'g(n) = g(parent) + c(parent,n) | F(n) = h(n) (Greedy memilih h(n) terkecil, bukan g(n) + h(n))'
      : 'g(n) = g(parent) + c(parent,n) | F(n) = g(n) (UCS memilih g(n) terkecil dan tidak menggunakan heuristic)';
}

class CalculationTraceBuilder {
  const CalculationTraceBuilder._();

  static String _resolveNodeName(
    GraphNode? node,
    RouteDisplayResolver resolver,
  ) {
    return resolver.locationNameForNode(node);
  }

  static String _edgeActivityLabel(
    GraphEdge edge,
    RouteDisplayResolver resolver,
  ) {
    return resolver.segmentActivityLabel(edge);
  }

  static String _formatGFormula({
    required double parentCost,
    required double edgeCost,
    required double gValue,
    required OptimizationObjective objective,
    required bool isBoardingOrAlighting,
    required bool hasNoDistanceImpact,
  }) {
    if (objective == OptimizationObjective.fare) {
      return '${formatIndoRupiah(parentCost)} + ${formatIndoRupiah(edgeCost)} = ${formatIndoRupiah(gValue)}';
    }

    if (objective == OptimizationObjective.distance &&
        (isBoardingOrAlighting || hasNoDistanceImpact)) {
      return 'Tidak menambah jarak (${formatIndoNumber(gValue)} km)';
    }

    final unit = objectiveUnitLabel(objective);
    return '${formatIndoNumber(parentCost)} + ${formatIndoNumber(edgeCost)} = ${formatIndoNumber(gValue)} $unit';
  }

  static HeuristicCalculationDetail _buildHeuristicDetail({
    required GraphRepository repository,
    required TransportHeuristic heuristic,
    required String nodeId,
    required String goalId,
    required OptimizationObjective objective,
  }) {
    final node = repository.getNode(nodeId)!;
    final goal = repository.getNode(goalId)!;
    final isGoal = nodeId == goalId;
    final isZeroFareState = node.isOnboard || node.isAlighting;

    double radians(double deg) => deg * math.pi / 180;
    final phi1 = radians(node.latitude);
    final phi2 = radians(goal.latitude);
    final dPhi = phi2 - phi1;
    final dLam = radians(goal.longitude - node.longitude);
    final sinLat = math.sin(dPhi / 2);
    final sinLon = math.sin(dLam / 2);
    final a =
        (sinLat * sinLat + math.cos(phi1) * math.cos(phi2) * sinLon * sinLon)
            .clamp(0.0, 1.0)
            .toDouble();
    final c =
        2 * math.atan2(math.sqrt(a), math.sqrt((1.0 - a).clamp(0.0, 1.0)));
    final haversineKm = TransportHeuristic.earthRadiusKm * c;

    // Always use the exact production heuristic value.
    final exactH = heuristic.estimate(nodeId, goalId, objective);

    return HeuristicCalculationDetail(
      objective: objective,
      isGoalNode: isGoal,
      isZeroFareState: isZeroFareState,
      nodeLat: node.latitude,
      nodeLon: node.longitude,
      goalLat: goal.latitude,
      goalLon: goal.longitude,
      phi1Rad: phi1,
      phi2Rad: phi2,
      deltaPhiRad: dPhi,
      deltaLambdaRad: dLam,
      aValue: a,
      cValue: c,
      earthRadiusKm: TransportHeuristic.earthRadiusKm,
      referenceSpeedKmh: TransportHeuristic.referenceSpeedKmh,
      haversineDistanceKm: haversineKm,
      fareGeneralIdr: repository.config.fareGeneralIdr,
      value: exactH,
    );
  }

  static AlgorithmCalculationTrace build({
    required RouteResult route,
    required GraphRepository repository,
    PassengerType passengerType = PassengerType.general,
    DynamicTrafficPlan? trafficPlan,
    String? scenarioName,
  }) {
    final isGreedy = route.algorithm.toLowerCase() == 'greedy';
    final heuristic = TransportHeuristic(repository);
    final resolver = RouteDisplayResolver(repository);
    final objective = route.objective;

    final steps = <CalculationStep>[];

    if (route.found && route.path.isNotEmpty) {
      final goalId = route.path.last;
      final startId = route.path.first;
      final startNode = repository.getNode(startId);

      final startDetail = isGreedy
          ? _buildHeuristicDetail(
              repository: repository,
              heuristic: heuristic,
              nodeId: startId,
              goalId: goalId,
              objective: objective,
            )
          : null;

      final startH = startDetail?.value;
      final startF = isGreedy ? startH! : 0.0;

      steps.add(
        CalculationStep(
          number: 1,
          nodeId: startId,
          nodeName: _resolveNodeName(startNode, resolver),
          nodeType: startNode?.nodeType ?? 'origin',
          edgeId: null,
          edgeType: null,
          routeId: null,
          direction: null,
          activityLabel: 'Titik awal',
          segmentLabel: null,
          parentCost: 0,
          edgeCost: 0,
          gValue: 0,
          hValue: startH,
          fValue: startF,
          distanceKm: 0,
          timeMinutes: 0,
          fareGeneralIdr: 0,
          fareStudentIdr: 0,
          congestionFactor: 1.0,
          hasNoDistanceImpact: false,
          isBoardingOrAlighting: false,
          gFormulaText: objective == OptimizationObjective.fare ? 'Rp0' : '0',
          heuristicDetail: startDetail,
        ),
      );

      var cumulativeG = 0.0;
      for (var i = 0; i < route.edges.length; i++) {
        final edge = route.edges[i];
        final targetId = edge.targetNodeId;
        final targetNode = repository.getNode(targetId);
        final isLast = i == route.edges.length - 1;

        final edgeCost = edge.cost(objective);
        final parentG = cumulativeG;
        cumulativeG += edgeCost;

        final isBoardingOrAlighting = edge.isBoarding || edge.isAlighting;
        final hasNoDistanceImpact =
            objective == OptimizationObjective.distance && edgeCost == 0.0;

        final edgeActivity = _edgeActivityLabel(edge, resolver);
        final segmentLabel = resolver.segmentNameForEdge(edge);
        final hDetail = isGreedy
            ? _buildHeuristicDetail(
                repository: repository,
                heuristic: heuristic,
                nodeId: targetId,
                goalId: goalId,
                objective: objective,
              )
            : null;
        final hValue = hDetail?.value;
        final fValue = isGreedy ? hValue! : cumulativeG;

        steps.add(
          CalculationStep(
            number: i + 2,
            nodeId: targetId,
            nodeName: _resolveNodeName(targetNode, resolver),
            nodeType: targetNode?.nodeType ?? '',
            edgeId: edge.id,
            edgeType: edge.edgeType,
            routeId: edge.routeId,
            direction: edge.direction,
            activityLabel: isLast ? 'Tujuan tercapai' : edgeActivity,
            secondaryActivityLabel: isLast ? edgeActivity : null,
            segmentLabel: segmentLabel,
            parentCost: parentG,
            edgeCost: edgeCost,
            gValue: cumulativeG,
            hValue: hValue,
            fValue: fValue,
            distanceKm: edge.distanceKm,
            timeMinutes: edge.costTime,
            fareGeneralIdr: edge.fareGeneralIdr,
            fareStudentIdr: edge.fareStudentIdr,
            congestionFactor: edge.congestionFactor,
            hasNoDistanceImpact: hasNoDistanceImpact,
            isBoardingOrAlighting: isBoardingOrAlighting,
            gFormulaText: _formatGFormula(
              parentCost: parentG,
              edgeCost: edgeCost,
              gValue: cumulativeG,
              objective: objective,
              isBoardingOrAlighting: isBoardingOrAlighting,
              hasNoDistanceImpact: hasNoDistanceImpact,
            ),
            heuristicDetail: hDetail,
          ),
        );
      }
    }

    return AlgorithmCalculationTrace(
      algorithm: isGreedy ? 'Greedy' : 'UCS',
      algorithmFullName: isGreedy
          ? 'Greedy Best-First Search'
          : 'Uniform Cost Search',
      isGreedy: isGreedy,
      objective: objective,
      passengerType: passengerType,
      scenarioName: trafficPlan?.scenario.name ?? scenarioName,
      steps: steps,
      totalDistanceKm: route.distanceKm,
      totalTimeMinutes: route.timeMinutes,
      totalFareGeneralIdr: route.fareGeneralIdr,
      totalFareStudentIdr: route.fareStudentIdr,
      totalCost: route.totalCost,
      transferCount: route.transferCount,
      expandedNodes: route.expandedNodes,
      executionTimeMs: route.executionTimeMs,
    );
  }
}
