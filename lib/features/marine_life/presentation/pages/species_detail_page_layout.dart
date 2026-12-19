part of 'species_detail_page.dart';

/// The species page's layout (issue #5027), field-guide style: the hero and
/// its crop strip, the facts, the description, then where, how deep and when
/// it was seen, the sightings and the photos. Two columns on a wide window.
mixin _SpeciesDetailPageLayout
    on
        ConsumerState<SpeciesDetailPage>,
        RecordEditHost<SpeciesDetailPage, Species>,
        RecordOpenUnlocked<SpeciesDetailPage, Species>,
        _SpeciesDetailPageEditing,
        RecordCreating<SpeciesDetailPage, Species> {
  String get speciesId;

  Widget _buildTaxonomyBadge(BuildContext context, String taxonomyClass);

  Widget _buildDescription(
    BuildContext context,
    String description, {
    Widget? pencil,
  });

  /// The tallest the hero grows, however wide its column.
  static const _heroMaxHeight = 420.0;

  /// The narrowest details pane that takes two columns. A pane beside the
  /// list (issue #5531) measures the space it is given, so it gets one
  /// column where the window alone would have given two; the full page keeps
  /// its rule, two columns from the master-detail width.
  static const _paneTwoColumnWidth = 720.0;

  Widget _layout(Species species) {
    final l10n = context.l10n;
    final description = species.localizedDescription(l10n);
    final showDescription =
        (description != null && description.isNotEmpty) ||
        _showsWhileEmpty(SpeciesCardId.description);
    final header = _framed(
      SpeciesCardId.header,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heroFor(species),
          if (species.taxonomyClass != null) ...[
            const SizedBox(height: 8),
            _buildTaxonomyBadge(context, species.taxonomyClass!),
          ],
        ],
      ),
    );
    final descriptionCard = showDescription
        ? _framed(
            SpeciesCardId.description,
            _buildDescription(
              context,
              description ?? '',
              pencil: RecordCardPencil(
                cardTitle: SpeciesCardId.description.localizedDisplayName(l10n),
              ),
            ),
          )
        : null;
    // A species not yet created has none of the rest (plan 11, Question 9).
    if (isCreating) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header, ?descriptionCard],
        ),
      );
    }
    final left = <Widget>[
      header,
      const SizedBox(height: 12),
      _calculated(_strip()),
      const SizedBox(height: 12),
      _calculated(_facts()),
      if (descriptionCard != null) ...[
        const SizedBox(height: 12),
        descriptionCard,
      ],
    ];
    final right = <Widget>[
      _calculated(SpeciesWhereSeenSection(speciesId: speciesId)),
      _calculated(_depthSeason()),
      _calculated(_timeline()),
      _calculated(SpeciesSightingsSection(speciesId: speciesId)),
      _photosInSitting(),
    ];
    final windowWide =
        MediaQuery.sizeOf(context).width >= ResponsiveBreakpoints.masterDetail;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.all(Spacing.s16),
        child:
            (widget.embedded
                ? constraints.maxWidth >= _paneTwoColumnWidth
                : windowWide)
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: left,
                    ),
                  ),
                  const SizedBox(width: Spacing.s24),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: right,
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...left,
                  const SizedBox(height: Spacing.s12),
                  ...right,
                ],
              ),
      ),
    );
  }

  Widget _heroFor(Species species) {
    final l10n = context.l10n;
    final picture = isCreating
        ? const NoPicture()
        : ref.watch(speciesPicturesProvider).value?[speciesId] ??
              const NoPicture();
    final media =
        ref.watch(mediaForSpeciesProvider(speciesId)).value ??
        const <MediaItem>[];
    final cropMedia = picture is CropPicture
        ? media.where((m) => m.id == picture.crop.mediaId).firstOrNull
        : null;
    // Only a species with no picture can offer Find photos, so only then is
    // the candidate query worth running.
    final canFind =
        !isCreating &&
        picture is NoPicture &&
        (ref.watch(speciesTagCandidatesProvider(speciesId)).value ?? const [])
            .isNotEmpty;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.r16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _heroMaxHeight),
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: Stack(
            fit: StackFit.expand,
            children: [
              SpeciesHero(
                species: species,
                picture: picture,
                cropMedia: cropMedia,
                emptyAction: canFind
                    ? FilledButton.tonalIcon(
                        key: const ValueKey('species_find_photos'),
                        onPressed: () => _findPhotos(species),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text(l10n.marineLife_speciesDetail_findPhotos),
                      )
                    : null,
              ),
              // Changing the cover is editing, so it waits for the page to
              // be unlocked, as the pencils do (issue #5916).
              if (!isCreating &&
                  isSittingOpen &&
                  ref.watch(currentDiverIdProvider) != null)
                PositionedDirectional(
                  top: Spacing.s8,
                  start: Spacing.s8,
                  // Clear of the pencil's disc at the other corner, so a long
                  // label or a large text size shortens the chip instead.
                  end: Spacing.s8 + Spacing.s48,
                  child: Align(
                    alignment: AlignmentDirectional.topStart,
                    child: ActionChip(
                      key: const ValueKey('species_change_cover'),
                      avatar: const Icon(Icons.photo_library_outlined),
                      label: Text(
                        l10n.marineLife_speciesDetail_changeCover,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      backgroundColor: Theme.of(
                        context,
                      ).colorScheme.surface.withValues(alpha: 0.8),
                      onPressed: _changeCover,
                    ),
                  ),
                ),
              PositionedDirectional(
                top: Spacing.s8,
                end: Spacing.s8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(
                      context,
                    ).colorScheme.surface.withValues(alpha: 0.8),
                    shape: BoxShape.circle,
                  ),
                  child: RecordCardPencil(
                    cardTitle: SpeciesCardId.header.localizedDisplayName(l10n),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Swaps the cover (issue #5771): one of the species' own tiles, a
  /// picture from the photo library or a file, or back to the app's pick.
  /// Offered only on an unlocked page (issue #5916), and saves at once, as
  /// the strip's menu does, rather than waiting for the sitting's Save.
  Future<void> _changeCover() async {
    final diverId = ref.read(currentDiverIdProvider);
    if (diverId == null) return;
    // Waited for, so a tap before the strip has loaded still offers every
    // picture; a read that fails offers none of its own rather than none.
    Future<T> loaded<T>(Future<T> read, T empty) async {
      try {
        return await read;
      } catch (_) {
        return empty;
      }
    }

    final crops = await loaded(
      ref.read(speciesCropsProvider(speciesId).future),
      const <SpeciesCrop>[],
    );
    final media = await loaded(
      ref.read(mediaForSpeciesProvider(speciesId).future),
      const <MediaItem>[],
    );
    final cover = (await loaded(
      ref.read(speciesCoversProvider.future),
      const <String, SpeciesCover>{},
    ))[speciesId];
    if (!mounted) return;
    final cropped = {for (final c in crops) c.mediaId};
    final choice = await showSpeciesCoverSheet(
      context,
      entries: speciesStripEntries(
        crops: crops,
        uncropped: [
          for (final m in media)
            if (!cropped.contains(m.id)) m,
        ],
        coverMediaId: cover?.mediaId,
        coverIdentificationId: cover?.identificationId,
      ),
      hasCover: cover != null,
      canAddFromOutside: ref.read(deviceCapabilitiesProvider).mediaAttach,
    );
    if (choice == null || !mounted) return;
    final covers = ref.read(speciesCoverRepositoryProvider);
    switch (choice) {
      case CoverFromTile(:final mediaId, :final identificationId):
        await saveWithFeedback(
          context,
          () => ref
              .read(speciesCoverAdopterProvider)
              .useTile(
                diverId: diverId,
                speciesId: speciesId,
                mediaId: mediaId,
                identificationId: identificationId,
              ),
        );
      case CoverAutomatic():
        await saveWithFeedback(
          context,
          () => covers.clearCover(diverId: diverId, speciesId: speciesId),
        );
      case CoverFromOutside():
        final adopter = ref.read(speciesCoverAdopterProvider);
        final picks = await ref.read(speciesCoverPickerProvider)(context);
        // The picker takes several; the first photo is the cover.
        final asset = picks?.where((a) => !a.isVideo).firstOrNull;
        if (!mounted) return;
        if (asset == null) {
          // Only videos picked: say why the cover stays as it was.
          if (picks != null && picks.isNotEmpty) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(
                content: Text(context.l10n.marineLife_coverSheet_videoNotCover),
              ),
            );
          }
          return;
        }
        await saveWithFeedback(
          context,
          () => adopter.adopt(
            diverId: diverId,
            speciesId: speciesId,
            asset: asset,
          ),
        );
    }
  }

  /// Unlocks the page if it is locked, then opens the tag picker on the
  /// photos of the dives the species was logged on.
  Future<void> _findPhotos(Species shown) async {
    if (maybeEditController?.session == null) editController.unlock(shown);
    await WidgetsBinding.instance.endOfFrame;
    final session = maybeEditController?.session;
    if (session != null && mounted) await _tagInSitting(session);
  }

  Widget _strip() {
    final crops = ref.watch(speciesCropsProvider(speciesId)).value ?? const [];
    final media =
        ref.watch(mediaForSpeciesProvider(speciesId)).value ??
        const <MediaItem>[];
    final cropped = {for (final c in crops) c.mediaId};
    final cover = ref.watch(speciesCoversProvider).value?[speciesId];
    final diverId = ref.watch(currentDiverIdProvider);
    final covers = ref.read(speciesCoverRepositoryProvider);
    // A locked page offers no cover menu, only the photos (issue #5916).
    final canChangeCover = isSittingOpen && diverId != null;
    return SpeciesCropStrip(
      crops: crops,
      uncropped: [
        for (final m in media)
          if (!cropped.contains(m.id)) m,
      ],
      media: media,
      coverIdentificationId: cover?.identificationId,
      coverMediaId: cover?.mediaId,
      onSetCover: !canChangeCover
          ? null
          : (mediaId, identificationId) {
              saveWithFeedback(
                context,
                // As the sheet's tiles: a photo kept with no place is queued.
                () => ref
                    .read(speciesCoverAdopterProvider)
                    .useTile(
                      diverId: diverId,
                      speciesId: speciesId,
                      mediaId: mediaId,
                      identificationId: identificationId,
                    ),
              );
            },
      onClearCover: !canChangeCover
          ? null
          : () {
              saveWithFeedback(
                context,
                () => covers.clearCover(diverId: diverId, speciesId: speciesId),
              );
            },
    );
  }

  Widget _facts() {
    final l10n = context.l10n;
    return ref
        .watch(speciesInsightsProvider(speciesId))
        .when(
          loading: () => const SizedBox(height: 56),
          // Says so rather than dropping the facts: a failed query is not a
          // species with nothing to show (issue #1930).
          error: (_, _) => Text(
            l10n.marineLife_speciesDetail_statsError,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          data: (insights) {
            final entry = (ref.watch(seenSpeciesProvider).value ?? const [])
                .where((e) => e.species.id == speciesId)
                .firstOrNull;
            final box = ref
                .watch(speciesPracticeStatesProvider)
                .value?[speciesId]
                ?.box;
            return SpeciesFactsRow(
              insights: insights,
              rarity: entry == null
                  ? null
                  : rarityFor(entry, now: DateTime.now(), practiceBox: box),
            );
          },
        );
  }

  Widget _depthSeason() {
    final months = ref.watch(speciesMonthCountsProvider(speciesId)).value;
    if (months == null) return const SizedBox.shrink();
    final insights = ref.watch(speciesInsightsProvider(speciesId)).value;
    return SpeciesDepthSeasonSection(
      photoDepths:
          ref.watch(speciesPhotoDepthsProvider(speciesId)).value ?? const [],
      minDiveDepth: insights?.minDepthMeters,
      maxDiveDepth: insights?.maxDepthMeters,
      monthCounts: months,
    );
  }

  Widget _timeline() => SpeciesSightingsTimeline(
    records: ref.watch(speciesSightingsProvider(speciesId)).value ?? const [],
  );
}
