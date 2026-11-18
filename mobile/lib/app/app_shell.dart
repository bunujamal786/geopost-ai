import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/geopost_text.dart';
import '../theme/geopost_tokens.dart';

/// Citizen bottom tabs: Home, My ID, Household, Settings (Home.dc.html nav).
/// Each tab keeps its own navigation stack.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const _tabs = [
    (label: 'Home', icon: Icons.home_outlined, selected: Icons.home),
    (label: 'My ID', icon: Icons.badge_outlined, selected: Icons.badge),
    (label: 'Household', icon: Icons.group_outlined, selected: Icons.group),
    (label: 'Settings', icon: Icons.settings_outlined, selected: Icons.settings),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: GeoColors.card,
          border: Border(top: BorderSide(color: GeoColors.stone)),
        ),
        child: NavigationBar(
          selectedIndex: navigationShell.currentIndex,
          // Re-selecting the current tab returns to its first screen.
          onDestinationSelected: (index) => navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          ),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            for (final tab in _tabs)
              NavigationDestination(
                icon: Icon(tab.icon, size: 22, color: GeoColors.grey),
                selectedIcon: Icon(tab.selected, size: 22, color: GeoColors.ink),
                label: tab.label,
              ),
          ],
        ),
      ),
    );
  }
}

/// Shown for an unknown route.
class RouteNotFoundScreen extends StatelessWidget {
  const RouteNotFoundScreen({super.key, required this.onHome});

  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(GeoSizes.screenGutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Page not found', style: GeoText.headline),
              const SizedBox(height: 16),
              TextButton(onPressed: onHome, child: const Text('Go to start')),
            ],
          ),
        ),
      ),
    );
  }
}
