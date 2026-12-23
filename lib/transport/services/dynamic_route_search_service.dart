import '../algorithms/greedy_engine.dart';
import '../algorithms/traffic_engine.dart';
import '../algorithms/ucs_engine.dart';
import '../algorithms/yen_engine.dart';
import '../models/dynamic_traffic_plan.dart';
import '../models/graph_edge.dart';
import '../models/rerouting_evaluation.dart';
import '../models/route_result.dart';
import '../repositories/dynamic_traffic_repository.dart';
import '../repositories/graph_repository.dart';

class DynamicSearchOutcome {
  final DynamicTrafficPlan plan;
  final ReroutingEvaluation? ucs;
  final ReroutingEvaluation? greedy;
  final List<RouteResult> alternatives;

  DynamicSearchOutcome({
    required this.plan,
    required this.ucs,
    required this.greedy,
    required List<RouteResult> alternatives,
  }) : alternatives = List.unmodifiable(alternatives);
}

class DynamicRouteSearchService {
  final GraphRepository graphRepository;
  final DynamicTrafficRepository trafficRepository;

  const DynamicRouteSearchService({
    required this.graphRepository,
    required this.trafficRepository,
  });

  static Future<DynamicRouteSearchService> load(GraphRepository graph) async {
    final trafficRepository = await DynamicTrafficRepository.load(
      graphRepository: graph,
    );

    return DynamicRouteSearchService(
      graphRepository: graph,
      trafficRepository: trafficRepository,
    );
  }

  ({double? timeWithoutRerouting, bool blocked}) _evaluateNormalPath(
    RouteResult normalResult,
    DynamicTrafficPlan plan,
  ) {
    if (!normalResult.found) {
      return (timeWithoutRerouting: null, blocked: false);
    }

    final traffic = TrafficEngine(graphRepository);
    var totalTime = 0.0;

    for (final edge in normalResult.edges) {
      final adjusted = traffic.adjustEdge(edge, trafficPlan: plan);

      if (adjusted == null) {
        return (timeWithoutRerouting: null, blocked: true);
      }

      totalTime += adjusted.costTime;
    }

    return (timeWithoutRerouting: totalTime, blocked: false);
  }

  ReroutingEvaluation _buildEvaluation({
    required RouteResult normalResult,
    required RouteResult actualResult,
    required DynamicTrafficPlan plan,
  }) {
    final evaluation = _evaluateNormalPath(normalResult, plan);

    return ReroutingEvaluation(
      normalResult: normalResult,
      actualResult: actualResult,
      timeWithoutRerouting: evaluation.timeWithoutRerouting,
      normalPathBlocked: evaluation.blocked,
    );
  }

  DynamicSearchOutcome search({
    required String originId,
    required String destinationId,
    OptimizationObjective objective = OptimizationObjective.time,
    String scenarioId = 'S00',
    bool runUcs = true,
    bool runGreedy = true,
    bool includeAlternatives = true,
  }) {
    final plan = trafficRepository.createPlan(
      originId: originId,
      destinationId: destinationId,
      objective: objective,
      scenarioId: scenarioId,
    );

    final normalPlan = trafficRepository.createPlan(
      originId: originId,
      destinationId: destinationId,
      objective: objective,
      scenarioId: 'S00',
    );

    ReroutingEvaluation? ucsEvaluation;
    ReroutingEvaluation? greedyEvaluation;

    if (runUcs) {
      final ucsEngine = UcsEngine(graphRepository);

      final ucsNormal = ucsEngine.search(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        trafficPlan: normalPlan,
      );

      final ucsActual = ucsEngine.search(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        trafficPlan: plan,
      );

      ucsEvaluation = _buildEvaluation(
        normalResult: ucsNormal,
        actualResult: ucsActual,
        plan: plan,
      );
    }

    if (runGreedy) {
      final greedyEngine = GreedyEngine(graphRepository);

      final greedyNormal = greedyEngine.search(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        trafficPlan: normalPlan,
      );

      final greedyActual = greedyEngine.search(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        trafficPlan: plan,
      );

      greedyEvaluation = _buildEvaluation(
        normalResult: greedyNormal,
        actualResult: greedyActual,
        plan: plan,
      );
    }

    final anyFound =
        ucsEvaluation?.found == true || greedyEvaluation?.found == true;

    final alternatives = includeAlternatives && anyFound
        ? searchAlternatives(
            originId: originId,
            destinationId: destinationId,
            objective: objective,
            scenarioId: scenarioId,
            trafficPlan: plan,
          )
        : const <RouteResult>[];

    return DynamicSearchOutcome(
      plan: plan,
      ucs: ucsEvaluation,
      greedy: greedyEvaluation,
      alternatives: alternatives,
    );
  }

  List<RouteResult> searchAlternatives({
    required String originId,
    required String destinationId,
    OptimizationObjective objective = OptimizationObjective.time,
    String scenarioId = 'S00',
    DynamicTrafficPlan? trafficPlan,
    int? maxAlternatives,
    int? maxCandidates,
  }) {
    final plan =
        trafficPlan ??
        trafficRepository.createPlan(
          originId: originId,
          destinationId: destinationId,
          objective: objective,
          scenarioId: scenarioId,
        );

    final effectiveMaxAlternatives =
        maxAlternatives ?? graphRepository.config.maxAlternatives;
    final effectiveMaxCandidates =
        maxCandidates ?? graphRepository.config.maxYenCandidates;

    return YenEngine(graphRepository).search(
      originId: originId,
      destinationId: destinationId,
      objective: objective,
      trafficPlan: plan,
      maxAlternatives: effectiveMaxAlternatives,
      maxCandidates: effectiveMaxCandidates,
    );
  }
}
