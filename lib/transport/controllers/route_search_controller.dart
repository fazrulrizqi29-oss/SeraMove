import 'package:flutter/foundation.dart';

import '../algorithms/ucs_engine.dart';
import '../algorithms/greedy_engine.dart';
import '../algorithms/yen_engine.dart';
import '../algorithms/pareto_filter.dart';

import '../models/dynamic_traffic_plan.dart';
import '../models/graph_edge.dart';
import '../models/rerouting_evaluation.dart';
import '../models/route_result.dart';
import '../models/transit_location.dart';
import '../models/traffic_scenario.dart';

import '../repositories/graph_repository.dart';
import '../services/dynamic_route_search_service.dart';
import '../services/osrm_routing_service.dart';
import '../services/route_geometry_service.dart';

enum SearchMode { ucs, greedy, compare }

enum PassengerType { general, student }

class RouteSearchController extends ChangeNotifier {
  final String assetDirectory;
  final OsrmRoutingService _osrmService;

  RouteSearchController({
    this.assetDirectory = 'assets/data',
    OsrmRoutingService? osrmService,
  }) : _osrmService = osrmService ?? OsrmRoutingService();

  GraphRepository? _repository;
  RouteGeometryService? _geometryService;
  DynamicRouteSearchService? _dynamicSearchService;
  DynamicSearchOutcome? _dynamicOutcome;

  bool get showUcsLayer => _showUcsLayer;
  bool get showGreedyLayer => _showGreedyLayer;
  bool get showWalkingLayer => _showWalkingLayer;
  bool get showConnectorsLayer => _showConnectorsLayer;
  bool get showTrafficLayer => _showTrafficLayer;

  void setShowUcsLayer(bool value) {
    if (_showUcsLayer == value || _disposed) return;
    _showUcsLayer = value;
    _notify();
  }

  void setShowGreedyLayer(bool value) {
    if (_showGreedyLayer == value || _disposed) return;
    _showGreedyLayer = value;
    _notify();
  }

  void setShowWalkingLayer(bool value) {
    if (_showWalkingLayer == value || _disposed) return;
    _showWalkingLayer = value;
    _notify();
  }

  void setShowConnectorsLayer(bool value) {
    if (_showConnectorsLayer == value || _disposed) return;
    _showConnectorsLayer = value;
    _notify();
  }

  void setShowTrafficLayer(bool value) {
    if (_showTrafficLayer == value || _disposed) return;
    _showTrafficLayer = value;
    _notify();
  }

  /// Tambahan waktu tempuh simulasi kemacetan (menit) untuk tampilan aplikasi.
  /// S01 Ringan: +5 menit, S02 Sedang: +10 menit, S03 Berat: +15 menit,
  /// S04 Sangat Berat: +20 menit. S00 Normal & S05 Penutupan Jalan: +0 menit.
  static int trafficDelayMinutesForScenario(String scenarioId) {
    switch (scenarioId) {
      case 'S01':
        return 5;
      case 'S02':
        return 10;
      case 'S03':
        return 15;
      case 'S04':
        return 20;
      default:
        return 0;
    }
  }

  int get selectedTrafficDelayMinutes =>
      trafficDelayMinutesForScenario(_scenarioId);

  bool get isClosureScenario =>
      _scenarioId == 'S05' || selectedScenario?.closed == true;

  bool get hasTrafficWeightIncrease => selectedTrafficDelayMinutes > 0;

  double displayedTimeMinutes(RouteResult route) {
    if (!route.found) return 0;
    final delay = selectedTrafficDelayMinutes;
    if (delay <= 0) return route.timeMinutes;

    final eval = identical(route, _ucsResult)
        ? _dynamicOutcome?.ucs
        : identical(route, _greedyResult)
        ? _dynamicOutcome?.greedy
        : null;
    final baseTime = eval?.normalTimeMinutes ?? route.timeMinutes;
    return baseTime + delay;
  }

  double displayedObjectiveCost(RouteResult route) {
    if (!route.found) return route.totalCost;
    if (route.objective == OptimizationObjective.time &&
        selectedTrafficDelayMinutes > 0) {
      return displayedTimeMinutes(route);
    }
    return route.totalCost;
  }

  RouteGeometryService? get geometryService => _geometryService;

  bool _disposed = false;
  bool _loading = false;
  bool _searching = false;
  bool _analyzingAlternatives = false;

  bool _showUcsLayer = true;
  bool _showGreedyLayer = true;
  bool _showWalkingLayer = true;
  bool _showConnectorsLayer = true;
  bool _showTrafficLayer = true;

  int _analysisRequestId = 0;
  int _osrmRequestId = 0;
  int _yenAnalysisRunCount = 0;
  int _selectedMaxAlternatives = 3;
  bool _estimatingOsrm = false;

  String? _error;
  String? _alternativesError;
  String? _lastAlternativesCacheKey;

  String? _originId;
  String? _destinationId;

  String _scenarioId = 'S00';

  OptimizationObjective _objective = OptimizationObjective.time;

  SearchMode _mode = SearchMode.compare;

  PassengerType _passengerType = PassengerType.general;

  RouteResult? _ucsResult;
  RouteResult? _greedyResult;
  OsrmRouteEstimate? _ucsOsrmEstimate;
  OsrmRouteEstimate? _greedyOsrmEstimate;
  RouteResult? _previewedAlternative;

  List<RouteResult> _alternatives = const [];
  List<TransitLocation> _sortedLocations = const [];
  List<TrafficScenario> _sortedScenarios = const [];

  ParetoResult? _paretoResult;

  GraphRepository? get repository => _repository;

  bool get isReady => _repository != null;

  bool get isLoading => _loading;

  bool get isSearching => _searching;

  bool get isAnalyzingAlternatives => _analyzingAlternatives;

  String? get error => _error;

  String? get alternativesError => _alternativesError;

  int get maxAlternatives => _selectedMaxAlternatives;

  int get yenAnalysisRunCount => _yenAnalysisRunCount;

  bool get hasAlternativesAnalysis => _lastAlternativesCacheKey != null;

  RouteResult? get previewedAlternative => _previewedAlternative;

  String? get originId => _originId;

  String? get destinationId => _destinationId;

  String get scenarioId => _scenarioId;

  OptimizationObjective get objective => _objective;

  SearchMode get mode => _mode;

  PassengerType get passengerType => _passengerType;

  RouteResult? get ucsResult => _ucsResult;

  RouteResult? get greedyResult => _greedyResult;

  OsrmRouteEstimate? get ucsOsrmEstimate => _ucsOsrmEstimate;

  OsrmRouteEstimate? get greedyOsrmEstimate => _greedyOsrmEstimate;

  bool get isEstimatingOsrm => _estimatingOsrm;

  OsrmRouteEstimate? osrmEstimateFor(RouteResult route) {
    if (identical(route, _ucsResult)) {
      return _ucsOsrmEstimate;
    }
    if (identical(route, _greedyResult)) {
      return _greedyOsrmEstimate;
    }
    return null;
  }

  List<RouteResult> get alternatives => _alternatives;

  ParetoResult? get paretoResult => _paretoResult;

  bool get usesDynamicTraffic => _dynamicSearchService != null;

  DynamicTrafficPlan? get dynamicTrafficPlan => _dynamicOutcome?.plan;

  ReroutingEvaluation? get ucsRerouting => _dynamicOutcome?.ucs;

  ReroutingEvaluation? get greedyRerouting => _dynamicOutcome?.greedy;

  Set<String> get affectedTrafficGeometryIds =>
      _dynamicOutcome?.plan.affectedGeometryIds ?? const <String>{};

  Set<String> get affectedTrafficRouteIds =>
      _dynamicOutcome?.plan.affectedRouteIds ?? const <String>{};

  int get affectedTrafficEdgeCount =>
      _dynamicOutcome?.plan.affectedEdgeCount ?? 0;

  List<RouteResult> get recommendedRoutes =>
      _paretoResult?.recommended ?? const [];

  List<RouteResult> get backupRoutes => _paretoResult?.backup ?? const [];

  List<TransitLocation> get locations => _sortedLocations;

  List<TransitLocation> get uncoveredLocations =>
      _repository?.uncoveredLocations ?? const [];

  List<TrafficScenario> get scenarios => _sortedScenarios;

  TrafficScenario? get selectedScenario =>
      _repository?.getScenario(_scenarioId);

  TransitLocation? get selectedOrigin =>
      _repository?.getLocation(_originId ?? '');

  TransitLocation? get selectedDestination =>
      _repository?.getLocation(_destinationId ?? '');

  bool get canSearch =>
      isReady &&
      !_loading &&
      !_searching &&
      selectedOrigin?.transportCovered == true &&
      selectedDestination?.transportCovered == true &&
      _originId != _destinationId;

  bool get canAnalyzeAlternatives =>
      isReady &&
      !_loading &&
      !_searching &&
      !_analyzingAlternatives &&
      selectedOrigin?.transportCovered == true &&
      selectedDestination?.transportCovered == true &&
      _originId != _destinationId;

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> initialize() async {
    if (_disposed || _loading || isReady) {
      return;
    }

    _loading = true;
    _error = null;

    _notify();

    try {
      final data = await GraphRepository.load(assetDirectory: assetDirectory);

      late final RouteGeometryService geometry;
      DynamicRouteSearchService? dynamicSearch;

      if (data.datasetVersion == '1.2.0') {
        final loaded = await Future.wait<Object>([
          RouteGeometryService.load(data),
          DynamicRouteSearchService.load(data),
        ]);
        geometry = loaded[0] as RouteGeometryService;
        dynamicSearch = loaded[1] as DynamicRouteSearchService;
      } else {
        geometry = await RouteGeometryService.load(data);
      }

      if (_disposed) {
        return;
      }

      final sorted = <TransitLocation>[...data.coveredLocations]
        ..sort((a, b) => a.name.compareTo(b.name));
      final sortedScenarios = data.trafficScenarios.values.toList()
        ..sort((a, b) => a.id.compareTo(b.id));

      _repository = data;
      _sortedLocations = List.unmodifiable(sorted);
      _sortedScenarios = List.unmodifiable(sortedScenarios);
      _geometryService = geometry;
      _dynamicSearchService = dynamicSearch;
      _selectedMaxAlternatives = data.config.maxAlternatives;
    } catch (error) {
      _error = 'DATASET_LOAD_FAILED: $error';
    } finally {
      _loading = false;
      _notify();
    }
  }

  void _clearAlternatives() {
    _analysisRequestId++;
    _analyzingAlternatives = false;
    _alternatives = const [];
    _paretoResult = null;
    _previewedAlternative = null;
    _alternativesError = null;
    _lastAlternativesCacheKey = null;
  }

  void _clearResults() {
    _osrmRequestId++;
    _estimatingOsrm = false;
    _ucsResult = null;
    _greedyResult = null;
    _ucsOsrmEstimate = null;
    _greedyOsrmEstimate = null;
    _dynamicOutcome = null;
    _error = null;
    _clearAlternatives();
  }

  void setOrigin(String? id) {
    if (_searching || _disposed) {
      return;
    }

    if (id != null && _repository?.getLocation(id)?.transportCovered != true) {
      throw ArgumentError('Origin is not covered: $id');
    }

    _originId = id;

    _clearResults();
    _notify();
  }

  void setDestination(String? id) {
    if (_searching || _disposed) {
      return;
    }

    if (id != null && _repository?.getLocation(id)?.transportCovered != true) {
      throw ArgumentError('Destination is not covered: $id');
    }

    _destinationId = id;

    _clearResults();
    _notify();
  }

  void swapLocations() {
    if (_searching || _disposed) {
      return;
    }

    final previousOrigin = _originId;

    _originId = _destinationId;
    _destinationId = previousOrigin;

    _clearResults();
    _notify();
  }

  void setObjective(OptimizationObjective value) {
    if (_searching || _disposed) {
      return;
    }

    _objective = value;

    _clearResults();
    _notify();
  }

  void setMode(SearchMode value) {
    if (_searching || _disposed) {
      return;
    }

    _mode = value;

    _clearResults();
    _notify();
  }

  void setPassengerType(PassengerType value) {
    if (_searching || _disposed) {
      return;
    }

    _passengerType = value;

    _notify();
  }

  void setScenario(String id) {
    if (_searching || _disposed) {
      return;
    }

    if (_repository?.getScenario(id) == null) {
      throw ArgumentError('Unknown traffic scenario: $id');
    }

    _scenarioId = id;

    _clearResults();
    _notify();
  }

  void setMaxAlternatives(int value) {
    if (_disposed || _analyzingAlternatives || value < 1) {
      return;
    }

    if (_selectedMaxAlternatives == value) {
      return;
    }

    _selectedMaxAlternatives = value;
    _clearAlternatives();
    _notify();
  }

  void selectAlternativeForPreview(RouteResult? route) {
    if (_disposed) {
      return;
    }

    if (identical(_previewedAlternative, route)) {
      return;
    }

    _previewedAlternative = route;
    _notify();
  }

  void clearAlternativePreview() {
    selectAlternativeForPreview(null);
  }

  bool isAlternativeValid(RouteResult route) {
    return route.found && YenEngine.validJourney(route.edges);
  }

  bool alternativeViolatesClosure(RouteResult route) {
    final plan = _dynamicOutcome?.plan;
    if (plan != null) {
      return plan.isClosure &&
          route.edges.any((edge) => plan.closesEdge(edge.id));
    }

    final scenario = selectedScenario;
    if (scenario != null && scenario.closed) {
      final closedIds = scenario.effectiveAffectedEdgeIds;
      return route.edges.any((edge) => closedIds.contains(edge.id));
    }

    return false;
  }

  int displayedFare(RouteResult route) {
    return _passengerType == PassengerType.student
        ? route.fareStudentIdr
        : route.fareGeneralIdr;
  }

  Future<void> search({bool includeAlternatives = false}) async {
    if (_disposed || _searching) {
      return;
    }

    if (!canSearch) {
      _error = 'INVALID_SEARCH_INPUT';

      _notify();

      return;
    }

    final data = _repository!;

    final origin = _originId!;
    final destination = _destinationId!;

    final scenario = selectedScenario;

    _clearResults();

    _searching = true;

    _notify();

    try {
      await Future<void>.delayed(Duration.zero);

      if (_disposed) {
        return;
      }

      final dynamicSearch = _dynamicSearchService;

      if (dynamicSearch != null) {
        final outcome = dynamicSearch.search(
          originId: origin,
          destinationId: destination,
          objective: _objective,
          scenarioId: _scenarioId,
          runUcs: _mode == SearchMode.ucs || _mode == SearchMode.compare,
          runGreedy: _mode == SearchMode.greedy || _mode == SearchMode.compare,
          includeAlternatives: includeAlternatives,
        );

        _dynamicOutcome = outcome;
        _ucsResult = outcome.ucs?.actualResult;
        _greedyResult = outcome.greedy?.actualResult;

        if (includeAlternatives) {
          _alternatives = outcome.alternatives;
        }
      } else {
        if (_mode == SearchMode.ucs || _mode == SearchMode.compare) {
          _ucsResult = UcsEngine(data).search(
            originId: origin,
            destinationId: destination,
            objective: _objective,
            scenario: scenario,
          );
        }

        if (_mode == SearchMode.greedy || _mode == SearchMode.compare) {
          _greedyResult = GreedyEngine(data).search(
            originId: origin,
            destinationId: destination,
            objective: _objective,
            scenario: scenario,
          );
        }
      }

      final found = _ucsResult?.found == true || _greedyResult?.found == true;

      if (!found) {
        _error = 'ROUTE_NOT_FOUND';
        return;
      }

      if (includeAlternatives) {
        if (dynamicSearch == null) {
          _alternatives = YenEngine(data).search(
            originId: origin,
            destinationId: destination,
            objective: _objective,
            scenario: scenario,
            maxAlternatives: _selectedMaxAlternatives,
            maxCandidates: data.config.maxYenCandidates,
          );
        }

        _paretoResult =
            ParetoFilter(
              nearDuplicateMeters: data.config.nearDuplicateDiagnosticM,
            ).filter(
              _alternatives,
              maxRecommendations: data.config.maxPrimaryRecommendations,
            );

        _yenAnalysisRunCount++;
        _lastAlternativesCacheKey = _alternativesCacheKey(
          origin: origin,
          destination: destination,
          objective: _objective,
          scenarioId: _scenarioId,
          maxAlternatives: _selectedMaxAlternatives,
        );
      }

      await _estimateOsrmForCurrentResults(
        data: data,
        plan: _dynamicOutcome?.plan,
      );
    } catch (error) {
      _clearResults();

      _error = 'SEARCH_FAILED: $error';
    } finally {
      _searching = false;

      _notify();
    }
  }

  Future<void> _estimateOsrmForCurrentResults({
    required GraphRepository data,
    DynamicTrafficPlan? plan,
  }) async {
    final ucs = _ucsResult;
    final greedy = _greedyResult;
    final needsUcs = ucs?.found == true;
    final needsGreedy = greedy?.found == true;

    if (!needsUcs && !needsGreedy) {
      return;
    }

    final requestId = ++_osrmRequestId;
    _estimatingOsrm = true;
    _notify();

    final extraTrafficMinutes = selectedTrafficDelayMinutes;

    try {
      final results = await Future.wait<OsrmRouteEstimate?>([
        needsUcs
            ? _osrmService.estimateRoute(
                route: ucs!,
                repository: data,
                trafficPlan: plan,
                extraTrafficMinutes: extraTrafficMinutes > 0
                    ? extraTrafficMinutes
                    : null,
              )
            : Future<OsrmRouteEstimate?>.value(null),
        needsGreedy
            ? _osrmService.estimateRoute(
                route: greedy!,
                repository: data,
                trafficPlan: plan,
                extraTrafficMinutes: extraTrafficMinutes > 0
                    ? extraTrafficMinutes
                    : null,
              )
            : Future<OsrmRouteEstimate?>.value(null),
      ]);

      if (_disposed || requestId != _osrmRequestId) {
        return;
      }

      _ucsOsrmEstimate = results[0];
      _greedyOsrmEstimate = results[1];
    } catch (_) {
      if (_disposed || requestId != _osrmRequestId) {
        return;
      }
      _ucsOsrmEstimate = null;
      _greedyOsrmEstimate = null;
    } finally {
      if (!_disposed && requestId == _osrmRequestId) {
        _estimatingOsrm = false;
        _notify();
      }
    }
  }

  String _alternativesCacheKey({
    required String origin,
    required String destination,
    required OptimizationObjective objective,
    required String scenarioId,
    required int maxAlternatives,
  }) {
    final modeKey = usesDynamicTraffic ? 'dynamic' : 'static';
    return '$origin|$destination|${objective.name}|$scenarioId|$maxAlternatives|$modeKey';
  }

  Future<void> analyzeAlternatives({
    int? maxAlternatives,
    bool force = false,
  }) async {
    if (_disposed || _searching || _analyzingAlternatives) {
      return;
    }

    if (!canAnalyzeAlternatives) {
      _alternativesError = 'INVALID_SEARCH_INPUT';
      _notify();
      return;
    }

    final data = _repository!;
    final origin = _originId!;
    final destination = _destinationId!;
    final objective = _objective;
    final scenarioId = _scenarioId;
    final scenario = selectedScenario;
    final requestedK = maxAlternatives ?? _selectedMaxAlternatives;

    if (requestedK < 1) {
      _alternativesError = 'INVALID_MAX_ALTERNATIVES';
      _notify();
      return;
    }

    _selectedMaxAlternatives = requestedK;

    final cacheKey = _alternativesCacheKey(
      origin: origin,
      destination: destination,
      objective: objective,
      scenarioId: scenarioId,
      maxAlternatives: requestedK,
    );

    if (!force && _lastAlternativesCacheKey == cacheKey) {
      return;
    }

    final requestId = ++_analysisRequestId;
    _analyzingAlternatives = true;
    _alternativesError = null;
    _previewedAlternative = null;
    _notify();

    try {
      await Future<void>.delayed(Duration.zero);

      if (_disposed || requestId != _analysisRequestId) {
        return;
      }

      final dynamicSearch = _dynamicSearchService;
      final List<RouteResult> foundAlternatives;

      if (dynamicSearch != null) {
        final existingPlan = _dynamicOutcome?.plan;
        final matchingPlan =
            existingPlan != null &&
                existingPlan.originId == origin &&
                existingPlan.destinationId == destination &&
                existingPlan.objective == objective &&
                existingPlan.scenario.id == scenarioId
            ? existingPlan
            : null;

        foundAlternatives = dynamicSearch.searchAlternatives(
          originId: origin,
          destinationId: destination,
          objective: objective,
          scenarioId: scenarioId,
          trafficPlan: matchingPlan,
          maxAlternatives: requestedK,
          maxCandidates: data.config.maxYenCandidates,
        );
      } else {
        foundAlternatives = YenEngine(data).search(
          originId: origin,
          destinationId: destination,
          objective: objective,
          scenario: scenario,
          maxAlternatives: requestedK,
          maxCandidates: data.config.maxYenCandidates,
        );
      }

      if (_disposed || requestId != _analysisRequestId) {
        return;
      }

      _alternatives = foundAlternatives;
      _paretoResult =
          ParetoFilter(
            nearDuplicateMeters: data.config.nearDuplicateDiagnosticM,
          ).filter(
            foundAlternatives,
            maxRecommendations: data.config.maxPrimaryRecommendations,
          );
      _lastAlternativesCacheKey = cacheKey;
      _yenAnalysisRunCount++;
    } catch (error) {
      if (_disposed || requestId != _analysisRequestId) {
        return;
      }

      _alternatives = const [];
      _paretoResult = null;
      _lastAlternativesCacheKey = null;
      _alternativesError = 'ALTERNATIVES_FAILED: $error';
    } finally {
      if (requestId == _analysisRequestId) {
        _analyzingAlternatives = false;
        _notify();
      }
    }
  }

  void reset() {
    if (_searching || _disposed) {
      return;
    }

    _originId = null;
    _destinationId = null;

    _scenarioId = 'S00';

    _objective = OptimizationObjective.time;

    _mode = SearchMode.compare;

    _passengerType = PassengerType.general;

    _selectedMaxAlternatives = _repository?.config.maxAlternatives ?? 3;

    _clearResults();

    _notify();
  }

  @override
  void dispose() {
    _disposed = true;

    super.dispose();
  }
}
