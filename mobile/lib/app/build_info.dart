import 'package:flutter/material.dart';

import '../theme/geopost_text.dart';

/// Shown in small grey text at the bottom of Welcome and Settings so the
/// owner can tell which build is on the phone. Update it every round
/// (r2, r3, ...) and state it in the report.
const appBuildLabel = 'full-structure · 2026-11-24 · r6';

/// Small grey build label (Welcome, Settings).
class BuildLabel extends StatelessWidget {
  const BuildLabel({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Build $appBuildLabel',
    excludeSemantics: true,
    child: Text(
      appBuildLabel,
      textAlign: TextAlign.center,
      style: GeoText.note.copyWith(fontSize: 11),
    ),
  );
}
