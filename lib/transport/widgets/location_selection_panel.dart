import 'search_settings_panel.dart';

import 'package:flutter/material.dart';

import '../controllers/route_search_controller.dart';
import '../models/transit_location.dart';
import '../models/location_group.dart';

class LocationSelectionPanel extends StatelessWidget {
  final RouteSearchController controller;

  const LocationSelectionPanel({super.key, required this.controller});

  Future<void> _selectLocation(
    BuildContext context, {
    required bool isOrigin,
  }) async {
    final selected = await showDialog<TransitLocation>(
      context: context,
      builder: (context) {
        return _LocationPickerDialog(
          title: isOrigin ? 'Pilih lokasi asal' : 'Pilih lokasi tujuan',
          locations: controller.locations,
          excludedId: isOrigin ? controller.destinationId : controller.originId,
        );
      },
    );

    if (selected == null || !context.mounted) {
      return;
    }

    if (isOrigin) {
      controller.setOrigin(selected.id);
    } else {
      controller.setDestination(selected.id);
    }
  }

  void _showUncoveredLocations(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Lokasi belum tercakup'),
          content: SizedBox(
            width: 450,
            height: 360,
            child: ListView(
              children: [
                const Text(
                  'Lokasi berikut belum terhubung '
                  'dengan jaringan angkot pada dataset.',
                ),
                const SizedBox(height: 12),
                ...LocationGroup.build(
                  controller.uncoveredLocations,
                  coveredOnly: false,
                ).map(
                  (group) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.location_off_outlined),
                    title: Text(group.name),
                    subtitle: Text(
                      group.isIntersection
                          ? '${group.accessPointCount} titik akses: '
                                '${group.locations.map((l) => l.id).join(", ")}'
                          : group.locations.first.id,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tutup'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        if (controller.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!controller.isReady) {
          return Column(
            children: [
              Text(controller.error ?? 'Dataset belum dimuat.'),
              TextButton(
                onPressed: controller.initialize,
                child: const Text('Muat dataset'),
              ),
            ],
          );
        }

        final enabled = !controller.isSearching;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Lokasi perjalanan',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '${controller.locations.length} lokasi tersedia',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            _LocationField(
              fieldKey: const Key('origin_picker'),
              label: 'Lokasi asal',
              value: controller.selectedOrigin?.displayName,
              icon: Icons.trip_origin,
              color: Colors.green,
              enabled: enabled,
              onTap: () => _selectLocation(context, isOrigin: true),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                key: const Key('swap_locations'),
                tooltip: 'Tukar lokasi',
                onPressed: enabled ? controller.swapLocations : null,
                icon: const Icon(Icons.swap_vert),
              ),
            ),
            _LocationField(
              fieldKey: const Key('destination_picker'),
              label: 'Lokasi tujuan',
              value: controller.selectedDestination?.displayName,
              icon: Icons.location_on_outlined,
              color: Colors.red,
              enabled: enabled,
              onTap: () => _selectLocation(context, isOrigin: false),
            ),
            const SizedBox(height: 12),
            if (controller.originId != null &&
                controller.originId == controller.destinationId)
              const Text(
                'Lokasi asal dan tujuan harus berbeda.',
                style: TextStyle(color: Colors.red),
              ),
            TextButton.icon(
              onPressed: () => _showUncoveredLocations(context),
              icon: const Icon(Icons.info_outline),
              label: Text(
                '${controller.uncoveredLocations.length} '
                'lokasi belum tercakup',
              ),
            ),
            const SizedBox(height: 8),
            const Divider(height: 32),
            SearchSettingsPanel(controller: controller),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const Key('search_route_button'),
              onPressed: controller.canSearch
                  ? () => controller.search()
                  : null,
              icon: controller.isSearching
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search),
              label: Text(
                controller.isSearching ? 'Mencari rute...' : 'Cari rute',
              ),
            ),
            if (controller.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  controller.error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _LocationField extends StatelessWidget {
  final Key fieldKey;
  final String label;
  final String? value;
  final IconData icon;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  const _LocationField({
    required this.fieldKey,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      key: fieldKey,
      onPressed: enabled ? onTap : null,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 4),
                Text(value ?? 'Pilih lokasi'),
              ],
            ),
          ),
          const Icon(Icons.expand_more),
        ],
      ),
    );
  }
}

class _LocationPickerDialog extends StatefulWidget {
  final String title;
  final List<TransitLocation> locations;
  final String? excludedId;

  const _LocationPickerDialog({
    required this.title,
    required this.locations,
    required this.excludedId,
  });

  @override
  State<_LocationPickerDialog> createState() => _LocationPickerDialogState();
}

class _LocationPickerDialogState extends State<_LocationPickerDialog> {
  String query = '';

  Widget _accessPointTile(BuildContext context, TransitLocation location) {
    return ListTile(
      key: ValueKey(location.id),
      dense: true,
      contentPadding: const EdgeInsets.only(left: 24, right: 12),
      leading: const Icon(Icons.place_outlined),
      title: Text(location.accessPointLabel),
      subtitle: Text(
        '${location.latitude.toStringAsFixed(6)}, '
        '${location.longitude.toStringAsFixed(6)}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.pop(context, location),
    );
  }

  Widget _groupTile(BuildContext context, LocationGroup group) {
    if (!group.isIntersection) {
      final location = group.locations.first;

      return ListTile(
        key: ValueKey(location.id),
        leading: const Icon(Icons.place_outlined),
        title: Text(location.name),
        subtitle: Text('${location.category} - ${location.id}'),
        onTap: () => Navigator.pop(context, location),
      );
    }

    return Card(
      key: ValueKey(group.key),
      margin: const EdgeInsets.symmetric(horizontal: 0, vertical: 4),
      elevation: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.alt_route),
            title: Text(
              group.name,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text('${group.accessPointCount} titik akses tersedia'),
          ),
          const Divider(height: 1),
          for (final location in group.locations)
            _accessPointTile(context, location),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = LocationGroup.build(
      widget.locations,
      query: query,
      excludedId: widget.excludedId,
    );

    final locationCount = groups.fold<int>(
      0,
      (total, group) => total + group.accessPointCount,
    );

    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 450,
        height: 400,
        child: Column(
          children: [
            TextField(
              key: const Key('location_search_field'),
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Cari nama lokasi atau ID...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) {
                setState(() {
                  query = value;
                });
              },
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('$locationCount lokasi ditemukan'),
            ),
            if (groups.any((group) => group.isIntersection))
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Pilih titik akses yang sesuai. '
                  'Setiap titik memiliki posisi dan '
                  'koneksi angkot yang berbeda.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: groups.isEmpty
                  ? const Center(child: Text('Lokasi tidak ditemukan'))
                  : ListView.builder(
                      itemCount: groups.length,
                      itemBuilder: (context, index) {
                        return _groupTile(context, groups[index]);
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
      ],
    );
  }
}
