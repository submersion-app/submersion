import 'package:flutter/material.dart';

import 'package:submersion/core/router/web_unavailable_routes.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/explained_page.dart';

/// Shown in place of a screen a browser cannot serve: the feature exists in
/// the app, and this says why a web page cannot offer it.
class WebUnavailablePage extends StatelessWidget {
  const WebUnavailablePage({super.key, required this.feature});

  final WebUnavailableFeature feature;

  /// The feature named in a `?feature=` query, defaulting to dive computers.
  static WebUnavailableFeature featureFromQuery(String? name) =>
      WebUnavailableFeature.values.where((f) => f.name == name).firstOrNull ??
      WebUnavailableFeature.diveComputers;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final reason = switch (feature.reason) {
      WebUnavailableReason.hardware => l10n.web_unavailable_reason_hardware,
      WebUnavailableReason.background => l10n.web_unavailable_reason_background,
      WebUnavailableReason.files => l10n.web_unavailable_reason_files,
      WebUnavailableReason.icloud => l10n.web_unavailable_reason_icloud,
      WebUnavailableReason.git => l10n.web_unavailable_reason_git,
    };
    return ExplainedPage(
      icon: Icons.web_asset_off_outlined,
      title: l10n.web_unavailable_title,
      body: reason,
    );
  }
}
