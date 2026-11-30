import 'package:flutter/material.dart';

import '../../data/auth_repository.dart';
import '../../data/house_repository.dart';
import '../../theme/geopost_text.dart';
import '../../theme/geopost_tokens.dart';
import '../../widgets/geopost_widgets.dart';

/// Server mode (A2): shows [builder] only when the house is loaded. While
/// loading: a spinner. Server not reachable: the A1 network text and
/// "Try again" (no old copy is shown; nothing is cached). The demo is always
/// ready, so demo screens look exactly as before.
class HouseLoadGate extends StatelessWidget {
  const HouseLoadGate({super.key, required this.repo, required this.builder});

  static const tryAgain = 'Try again';
  static const loadingLabel = 'Loading your house';

  final HouseRepository repo;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) => switch (repo.loadState) {
        HouseLoad.ready => builder(context),
        HouseLoad.failed => _Failed(
          message: repo.loadError ?? AuthCopy.network,
          onRetry: repo.reload,
        ),
        // none: the router is about to open the register flow.
        HouseLoad.loading || HouseLoad.none => Scaffold(
          backgroundColor: GeoColors.paper,
          body: Center(
            child: Semantics(
              label: loadingLabel,
              child: CircularProgressIndicator(),
            ),
          ),
        ),
      },
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GeoColors.paper,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 40, color: GeoColors.grey),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center, style: GeoText.body),
              const SizedBox(height: 24),
              PrimaryPillButton(label: HouseLoadGate.tryAgain, onPressed: onRetry),
            ],
          ),
        ),
      ),
    );
  }
}
