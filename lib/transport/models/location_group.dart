import 'transit_location.dart';

class LocationGroup {
  final String key;
  final String name;
  final bool isIntersection;
  final List<TransitLocation> locations;

  LocationGroup({
    required this.key,
    required this.name,
    required this.isIntersection,
    required List<TransitLocation> locations,
  }) : locations = List.unmodifiable(locations);

  int get accessPointCount => locations.length;

  static List<LocationGroup> build(
    Iterable<TransitLocation> locations, {
    String query = '',
    String? excludedId,
    bool coveredOnly = true,
  }) {
    final grouped = <String, List<TransitLocation>>{};

    for (final location in locations) {
      if (location.id == excludedId) {
        continue;
      }

      if (coveredOnly && !location.transportCovered) {
        continue;
      }

      if (!location.matchesSearch(query)) {
        continue;
      }

      final key = location.isGrouped
          ? 'group:${location.locationGroupId}'
          : 'location:${location.id}';

      grouped.putIfAbsent(key, () => []).add(location);
    }

    final result = <LocationGroup>[];

    for (final entry in grouped.entries) {
      final members = entry.value..sort((a, b) => a.id.compareTo(b.id));

      final first = members.first;

      result.add(
        LocationGroup(
          key: entry.key,
          name: first.groupDisplayName,
          isIntersection: first.isGrouped,
          locations: members,
        ),
      );
    }

    result.sort((a, b) {
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());

      return byName != 0 ? byName : a.key.compareTo(b.key);
    });

    return List.unmodifiable(result);
  }
}
