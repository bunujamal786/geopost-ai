import 'package:flutter/material.dart';

import '../api/api_config.dart';
import '../theme/geopost_text.dart';

/// Shown in small grey text at the bottom of Welcome and Settings so the
/// owner can tell which build is on the phone. Update it every round
/// (r2, r3, ...) and state it in the report.
const appBuildLabel = 'full-structure · 2026-11-30 · A2';

/// The label as shown: ` · server` is added when the app uses the test
/// server (`API_BASE_URL` set, A1), so the tester can see which mode runs.
String buildLabelText({bool? serverMode}) =>
    (serverMode ?? ApiConfig.isServerMode) ? '$appBuildLabel · server' : appBuildLabel;

/// Small grey build label (Welcome, Settings).
class BuildLabel extends StatelessWidget {
  const BuildLabel({super.key, this.serverMode});

  /// Tests only; null = from `API_BASE_URL`.
  final bool? serverMode;

  @override
  Widget build(BuildContext context) {
    final label = buildLabelText(serverMode: serverMode);
    return Semantics(
      label: 'Build $label',
      excludeSemantics: true,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: GeoText.note.copyWith(fontSize: 11),
      ),
    );
  }
}

/// Settings, server mode only (A1, text changed in A2; removed again in A3):
/// a small grey line under the build label.
class ServerModeNote extends StatelessWidget {
  const ServerModeNote({super.key, this.serverMode});

  static const text = 'House data uses the test server. Delivery data is still demo.';

  /// Tests only; null = from `API_BASE_URL`.
  final bool? serverMode;

  @override
  Widget build(BuildContext context) {
    if (!(serverMode ?? ApiConfig.isServerMode)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(text, textAlign: TextAlign.center, style: GeoText.note.copyWith(fontSize: 11)),
    );
  }
}
