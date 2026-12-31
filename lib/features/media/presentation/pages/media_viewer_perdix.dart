part of 'media_viewer_page.dart';

/// The dive computer face's data for the item on screen.
extension _ViewerPerdix on _MediaViewerPageState {
  /// Same source-aware profile/analysis pairing as the fullscreen
  /// profile page: analysis curves are read by index, so the profile
  /// passed to the resolver must be the one the analysis was computed
  /// over (multi-computer dives).
  ///
  /// Built ONLY when the face can actually render: a dive-linked,
  /// profile-synced item with the overlay turned on. The watches
  /// below start the per-source profile analysis, and through it the
  /// full Buhlmann pipeline with its recursive residual-CNS/tissue
  /// lookback across the surrounding dives. Watching that
  /// unconditionally ran the whole cascade on the UI isolate for
  /// every dive-linked item the viewer showed, with the result
  /// discarded whenever the overlay was off -- the first ingredient
  /// of the app-wide freeze after viewing media (2026-08 hang
  /// reports). Toggling the overlay on simply rebuilds and starts the
  /// watches then.
  PerdixFaceResolver _perdixResolverFor(String currentDiveId, Dive? dive) {
    final activeSourceId = ref.watch(activeDiveSourceProvider(currentDiveId));
    final analysis = ref
        .watch(
          sourceProfileAnalysisProvider((
            diveId: currentDiveId,
            sourceId: activeSourceId,
          )),
        )
        .value;
    final sourceProfiles =
        ref.watch(sourceProfilesProvider(currentDiveId)).value ?? const {};
    final dataSources =
        ref.watch(diveDataSourcesProvider(currentDiveId)).value ?? const [];
    final gasSwitches =
        ref.watch(gasSwitchesProvider(currentDiveId)).value ?? const [];
    final tankPressures = ref
        .watch(activeSourceTankPressuresProvider(currentDiveId))
        .value;
    return buildPerdixResolver(
      dive: dive,
      activeSourceId: activeSourceId,
      analysis: analysis,
      sourceProfiles: sourceProfiles,
      dataSources: dataSources,
      gasSwitches: gasSwitches,
      tankPressures: tankPressures,
      l10n: l10nForLocaleTag(ref.watch(localeProvider)),
    );
  }
}
