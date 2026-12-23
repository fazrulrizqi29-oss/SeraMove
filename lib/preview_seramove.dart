import 'transport/widgets/transport_map_view.dart';

import 'package:flutter/material.dart';

import 'transport/controllers/route_search_controller.dart';
import 'transport/models/route_result.dart';
import 'transport/widgets/location_selection_panel.dart';

void main() {
  runApp(const SeraMovePreview());
}

class SeraMovePreview extends StatelessWidget {
  const SeraMovePreview({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SeraMove Preview',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
      ),
      home: const PreviewScreen(),
    );
  }
}

class PreviewScreen extends StatefulWidget {
  const PreviewScreen({super.key});

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  late final RouteSearchController controller;

  @override
  void initState() {
    super.initState();

    controller = RouteSearchController(assetDirectory: 'assets/data_v1_2_0');

    controller.initialize();
  }

  @override
  void dispose() {
    controller.dispose();

    super.dispose();
  }

  Widget resultCard(RouteResult route) {
    if (!route.found) {
      return Card(
        child: ListTile(
          title: Text(route.algorithm),
          subtitle: Text(route.failureReason ?? 'Rute tidak ditemukan'),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              route.algorithm,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text('Trayek: ${route.routeIds.join(" -> ")}'),
            Text(
              'Jarak: '
              '${route.distanceKm.toStringAsFixed(4)} km',
            ),
            Text(
              'Waktu: '
              '${route.timeMinutes.toStringAsFixed(4)} menit',
            ),
            Text('Tarif: Rp${controller.displayedFare(route)}'),
            Text('Perpindahan: ${route.transferCount}'),
            Text('Expanded nodes: ${route.expandedNodes}'),
            Text(
              'Runtime: '
              '${route.executionTimeMs.toStringAsFixed(4)} ms',
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SeraMove - Dynamic Traffic Preview v1.2.0'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LocationSelectionPanel(controller: controller),
                      const SizedBox(height: 24),
                      const Divider(),
                      const SizedBox(height: 16),
                      TransportMapView(controller: controller),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ListenableBuilder(
                listenable: controller,
                builder: (context, child) {
                  final ucs = controller.ucsResult;
                  final greedy = controller.greedyResult;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (ucs != null) resultCard(ucs),
                      if (greedy != null) resultCard(greedy),
                      if (controller.alternatives.isNotEmpty)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Rekomendasi alternatif',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  'Alternatif: '
                                  '${controller.alternatives.length}',
                                ),
                                Text(
                                  'Rekomendasi utama: '
                                  '${controller.recommendedRoutes.length}',
                                ),
                                Text(
                                  'Cadangan: '
                                  '${controller.backupRoutes.length}',
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
