import 'package:flutter/material.dart';

import 'algorithms/app_settings.dart';
import 'screens/map_screen.dart';
import 'screens/seramove_screen.dart';

const primaryBlue = Color(0xFF2563EB);
const darkNavy = Color(0xFF172554);
const pageBackground = Color(0xFFF5F7FB);

class TransitRouteOptimizer extends StatelessWidget {
  const TransitRouteOptimizer({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SeraMove',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: pageBackground,
        colorScheme: ColorScheme.fromSeed(seedColor: primaryBlue),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: darkNavy,
          elevation: 0,
        ),
      ),
      home: const MainNavigation(),
    );
  }
}

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  @override
  void initState() {
    super.initState();
    AppSettings.load();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 700;

        return Scaffold(
          appBar: AppBar(
            title: const Text(
              'SERAMOVE',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            actions: [
              IconButton(
                tooltip: 'Visualisasi algoritma legacy',
                icon: const Icon(Icons.history_edu),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                        appBar: AppBar(
                          title: const Text('Legacy - Dataset Lama'),
                        ),
                        body: const MapScreen(),
                      ),
                    ),
                  );
                },
              ),
              if (isWide)
                const Padding(
                  padding: EdgeInsets.only(right: 24),
                  child: Center(
                    child: Text(
                      'SERANG, BANTEN',
                      style: TextStyle(
                        color: primaryBlue,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          body: const SeraMoveScreen(),
        );
      },
    );
  }
}
