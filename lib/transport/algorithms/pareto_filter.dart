import '../models/route_result.dart';

class ParetoDecision {
  final RouteResult route;
  final String status;
  final bool dominated;
  final bool redundant;

  const ParetoDecision({
    required this.route,
    required this.status,
    required this.dominated,
    required this.redundant,
  });
}

class ParetoResult {
  final List<RouteResult> recommended;
  final List<RouteResult> backup;
  final List<ParetoDecision> decisions;

  ParetoResult({
    required List<RouteResult> recommended,
    required List<RouteResult> backup,
    required List<ParetoDecision> decisions,
  }) : recommended = List.unmodifiable(recommended),
       backup = List.unmodifiable(backup),
       decisions = List.unmodifiable(decisions);
}

class ParetoFilter {
  final double epsilon;
  final double nearDuplicateMeters;

  const ParetoFilter({this.epsilon = 0.0000001, this.nearDuplicateMeters = 10});

  List<double> _metrics(RouteResult route) => [
    route.distanceKm,
    route.timeMinutes,
    route.fareGeneralIdr.toDouble(),
    route.transferCount.toDouble(),
  ];

  bool dominates(RouteResult a, RouteResult b) {
    final x = _metrics(a);
    final y = _metrics(b);

    var strictlyBetter = false;

    for (var i = 0; i < x.length; i++) {
      if (x[i] > y[i] + epsilon) {
        return false;
      }

      if (x[i] < y[i] - epsilon) {
        strictlyBetter = true;
      }
    }

    return strictlyBetter;
  }

  bool isNearDuplicate(RouteResult a, RouteResult b) {
    final distanceDifference = (a.distanceKm - b.distanceKm).abs() * 1000;

    return distanceDifference < nearDuplicateMeters &&
        a.transferCount != b.transferCount;
  }

  int _compare(RouteResult a, RouteResult b) {
    var result = a.timeMinutes.compareTo(b.timeMinutes);

    if (result != 0) {
      return result;
    }

    result = a.fareGeneralIdr.compareTo(b.fareGeneralIdr);

    if (result != 0) {
      return result;
    }

    result = a.transferCount.compareTo(b.transferCount);

    if (result != 0) {
      return result;
    }

    return a.distanceKm.compareTo(b.distanceKm);
  }

  ParetoResult filter(List<RouteResult> routes, {int maxRecommendations = 3}) {
    final recommended = <RouteResult>[];
    final backup = <RouteResult>[];
    final decisions = <ParetoDecision>[];

    final sorted = [...routes]..sort(_compare);

    if (sorted.isNotEmpty) {
      final first = sorted.first;

      if (sorted.any(
        (route) =>
            route.originId != first.originId ||
            route.destinationId != first.destinationId ||
            route.objective != first.objective,
      )) {
        throw ArgumentError('Routes must belong to the same request.');
      }
    }

    for (final route in sorted) {
      if (!route.found || route.rideEdgeCount == 0) {
        decisions.add(
          ParetoDecision(
            route: route,
            status: 'INVALID',
            dominated: false,
            redundant: false,
          ),
        );

        continue;
      }

      final dominators = sorted
          .where(
            (other) =>
                !identical(other, route) &&
                other.found &&
                other.rideEdgeCount > 0 &&
                dominates(other, route),
          )
          .toList();

      final dominated = dominators.isNotEmpty;

      final redundant = dominators.any(
        (other) => isNearDuplicate(other, route),
      );

      String status;

      if (redundant) {
        status = 'CADANGAN_REDUNDAN';
        backup.add(route);
      } else if (dominated) {
        status = 'CADANGAN_TERDOMINASI';
        backup.add(route);
      } else if (recommended.length >= maxRecommendations) {
        status = 'CADANGAN_BATAS_TAMPILAN';
        backup.add(route);
      } else {
        status = 'REKOMENDASI_UTAMA';
        recommended.add(route);
      }

      decisions.add(
        ParetoDecision(
          route: route,
          status: status,
          dominated: dominated,
          redundant: redundant,
        ),
      );
    }

    return ParetoResult(
      recommended: recommended,
      backup: backup,
      decisions: decisions,
    );
  }
}
