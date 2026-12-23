import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/dynamic_traffic_plan.dart';
import '../models/graph_edge.dart';
import 'graph_repository.dart';

class DynamicTrafficRepository {
  final String assetDirectory;
  final String datasetVersion;
  final Map<String, DynamicTrafficScenario> scenarios;
  final Map<String, TrafficCorridor> corridors;
  final Map<String, TrafficOdReference> odReferences;
  final Map<String, List<String>> geometryStateMapping;

  DynamicTrafficRepository._({
    required this.assetDirectory,
    required this.datasetVersion,
    required Map<String, DynamicTrafficScenario> scenarios,
    required Map<String, TrafficCorridor> corridors,
    required Map<String, TrafficOdReference> odReferences,
    required Map<String, List<String>> geometryStateMapping,
  }) : scenarios = Map.unmodifiable(scenarios),
       corridors = Map.unmodifiable(corridors),
       odReferences = Map.unmodifiable(odReferences),
       geometryStateMapping = Map.unmodifiable({
         for (final entry in geometryStateMapping.entries)
           entry.key: List<String>.unmodifiable(entry.value),
       });

  static Future<DynamicTrafficRepository> load({
    required GraphRepository graphRepository,
    AssetBundle? bundle,
  }) async {
    final assets = bundle ?? rootBundle;
    final directory = graphRepository.assetDirectory;

    Future<Map<String, dynamic>> read(String filename) async {
      final content = await assets.loadString('$directory/$filename');
      final decoded = jsonDecode(content);

      return decoded is Map<String, dynamic>
          ? decoded
          : Map<String, dynamic>.from(decoded as Map);
    }

    final loaded = await Future.wait<Map<String, dynamic>>([
      read('dynamic_traffic_config.json'),
      read('traffic_corridor_index.json'),
      read('traffic_od_index.json'),
    ]);

    final config = loaded[0];
    final corridorJson = loaded[1];
    final odJson = loaded[2];

    final version = graphRepository.datasetVersion;

    for (final data in [config, corridorJson, odJson]) {
      if (data['dataset_version'] != version) {
        throw const FormatException('Dynamic traffic version mismatch');
      }
    }

    if (config['real_time'] != false || config['enabled'] != true) {
      throw const FormatException('Invalid dynamic traffic configuration');
    }

    final scenarios = <String, DynamicTrafficScenario>{};

    for (final item in config['scenarios'] as List) {
      final scenario = DynamicTrafficScenario.fromJson(
        item is Map<String, dynamic>
            ? item
            : Map<String, dynamic>.from(item as Map),
      );

      if (scenarios.containsKey(scenario.id)) {
        throw const FormatException('Duplicate scenario ID');
      }

      scenarios[scenario.id] = scenario;
    }

    if (scenarios.length != 6 ||
        scenarios['S00']?.isNormal != true ||
        scenarios['S00']?.factor != 1 ||
        scenarios['S00']?.closed != false ||
        scenarios['S05']?.closed != true) {
      throw const FormatException('Invalid scenario definitions');
    }

    final mapping = <String, List<String>>{};

    final mappingRaw = corridorJson['geometry_state_mapping'];
    final mappingJson = mappingRaw is Map<String, dynamic>
        ? mappingRaw
        : Map<String, dynamic>.from(mappingRaw as Map);

    final mappedEdgeIds = <String>{};

    for (final entry in mappingJson.entries) {
      final ids = List<String>.from(entry.value as List);

      if (ids.length != 2 || ids.toSet().length != 2) {
        throw const FormatException('Invalid geometry-state mapping');
      }

      for (final id in ids) {
        final edge = graphRepository.getEdge(id);

        if (edge == null ||
            !edge.isRide ||
            edge.geometryEdgeId != entry.key ||
            !mappedEdgeIds.add(id)) {
          throw FormatException('Invalid mapped edge: $id');
        }
      }

      mapping[entry.key] = ids;
    }

    if (mapping.length != corridorJson['ride_geometry_count'] ||
        mappedEdgeIds.length != corridorJson['state_ride_edge_count']) {
      throw const FormatException('Geometry mapping count mismatch');
    }

    final corridors = <String, TrafficCorridor>{};

    for (final item in corridorJson['corridors'] as List) {
      final corridor = TrafficCorridor.fromJson(
        item is Map<String, dynamic>
            ? item
            : Map<String, dynamic>.from(item as Map),
      );

      final sortedSeeds = corridor.selectedGeometryIds.toSet().toList()..sort();

      if (sortedSeeds.isEmpty ||
          sortedSeeds.length > 2 ||
          sortedSeeds.length != corridor.selectedGeometryIds.length ||
          sortedSeeds.join('|') != corridor.key ||
          corridors.containsKey(corridor.key)) {
        throw const FormatException('Invalid corridor key');
      }

      final affectedIds = <String>{};

      for (final geometry in corridor.affectedGeometries) {
        final expected = mapping[geometry.geometryId];

        if (expected == null ||
            !expected.toSet().containsAll(geometry.stateEdgeIds) ||
            !affectedIds.add(geometry.geometryId)) {
          throw FormatException(
            'Invalid affected geometry: '
            '${geometry.geometryId}',
          );
        }

        for (final edgeId in geometry.stateEdgeIds) {
          final edge = graphRepository.getEdge(edgeId)!;

          if (edge.routeId != geometry.routeId ||
              edge.direction != geometry.direction) {
            throw const FormatException('Affected geometry route mismatch');
          }
        }
      }

      for (final seed in sortedSeeds) {
        final matches = corridor.affectedGeometries.where(
          (geometry) => geometry.geometryId == seed,
        );

        if (matches.length != 1 || matches.single.affectedRatio != 1) {
          throw const FormatException('Seed geometry must be fully affected');
        }
      }

      corridors[corridor.key] = corridor;
    }

    if (corridors.length != corridorJson['combination_count']) {
      throw const FormatException('Corridor count mismatch');
    }

    for (final id in mapping.keys) {
      if (!corridors.containsKey(id)) {
        throw FormatException('Missing single-segment corridor: $id');
      }
    }

    final odReferences = <String, TrafficOdReference>{};

    for (final item in odJson['records'] as List) {
      final reference = TrafficOdReference.fromJson(
        item is Map<String, dynamic>
            ? item
            : Map<String, dynamic>.from(item as Map),
      );

      final origin = graphRepository.getLocation(reference.originId);

      final destination = graphRepository.getLocation(reference.destinationId);

      final corridor = corridors[reference.corridorKey];

      if (origin == null ||
          destination == null ||
          !origin.transportCovered ||
          !destination.transportCovered ||
          reference.originId == reference.destinationId ||
          reference.referenceAlgorithm != 'UCS' ||
          !reference.referenceCost.isFinite ||
          reference.referenceCost < 0 ||
          corridor == null ||
          odReferences.containsKey(reference.key)) {
        throw FormatException('Invalid OD reference: ${reference.key}');
      }

      final seeds = reference.selectedGeometryIds.toSet();

      if (seeds.length != reference.selectedGeometryIds.length ||
          seeds.length != corridor.selectedGeometryIds.length ||
          !seeds.containsAll(corridor.selectedGeometryIds)) {
        throw const FormatException('OD seed mismatch');
      }

      odReferences[reference.key] = reference;
    }

    final covered = graphRepository.coveredLocations;

    final expectedCount =
        covered.length *
        (covered.length - 1) *
        OptimizationObjective.values.length;

    if (odReferences.length != expectedCount ||
        odReferences.length != odJson['record_count']) {
      throw const FormatException('Incomplete OD reference index');
    }

    return DynamicTrafficRepository._(
      assetDirectory: directory,
      datasetVersion: version,
      scenarios: scenarios,
      corridors: corridors,
      odReferences: odReferences,
      geometryStateMapping: mapping,
    );
  }

  int get scenarioCount => scenarios.length;

  int get corridorCount => corridors.length;

  int get odReferenceCount => odReferences.length;

  int get selectableGeometryCount => geometryStateMapping.length;

  TrafficOdReference? getReference({
    required String originId,
    required String destinationId,
    required OptimizationObjective objective,
  }) {
    return odReferences['$originId|$destinationId|${objective.name}'];
  }

  DynamicTrafficPlan createPlan({
    required String originId,
    required String destinationId,
    required OptimizationObjective objective,
    required String scenarioId,
  }) {
    final scenario = scenarios[scenarioId];

    if (scenario == null) {
      throw ArgumentError('Unknown traffic scenario: $scenarioId');
    }

    final reference = getReference(
      originId: originId,
      destinationId: destinationId,
      objective: objective,
    );

    if (reference == null) {
      throw ArgumentError('Unsupported origin-destination pair');
    }

    if (scenario.isNormal) {
      return DynamicTrafficPlan(
        originId: originId,
        destinationId: destinationId,
        objective: objective,
        scenario: scenario,
        selectedGeometryIds: const [],
        affectedGeometries: const [],
      );
    }

    final corridor = corridors[reference.corridorKey]!;

    return DynamicTrafficPlan(
      originId: originId,
      destinationId: destinationId,
      objective: objective,
      scenario: scenario,
      selectedGeometryIds: reference.selectedGeometryIds,
      affectedGeometries: corridor.affectedGeometries,
    );
  }

  Map<String, dynamic> summary() => {
    'dataset_version': datasetVersion,
    'scenarios': scenarioCount,
    'corridors': corridorCount,
    'od_references': odReferenceCount,
    'selectable_geometries': selectableGeometryCount,
    'state_ride_edges': geometryStateMapping.values.fold<int>(
      0,
      (sum, ids) => sum + ids.length,
    ),
  };
}
