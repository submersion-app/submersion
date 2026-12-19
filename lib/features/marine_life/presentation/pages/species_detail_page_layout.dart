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
  static const _heroMaxHeight = 320.0;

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
    // One spacing step between blocks. The blocks on the right open with
    // their own step, as each one draws nothing when it has nothing to show.
    final left = <Widget>[
      header,
      const SizedBox(height: Spacing.s16),
      _calculated(_strip()),
      const SizedBox(height: Spacing.s16),
      _calculated(_facts()),
      if (descriptionCard != null) ...[
        const SizedBox(height: Spacing.s16),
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
                children: [...left, ...right],
              ),
      ),
    );
  }

  Widget _heroFor(Species species) {
    final l10n = context.l10n;
    final stored = isCreating
        ? const NoPicture()
        : ref.watch(speciesPicturesProvider).value?[speciesId] ??
              const NoPicture();
    // The saved cover gives way once the stored pictures reload with it,
    // not on a stale or partial reload that still shows the old picture.
    ref.listen(speciesPicturesProvider, (previous, next) {
      if (_coverJustSaved == null || !next.hasValue || next.isLoading) return;
      if (identical(previous?.value, next.value)) return;
      if (!_showsSavedCover(next.value?[speciesId] ?? const NoPicture())) {
        return;
      }
      setState(() {
        _coverJustSaved = null;
        _coverJustSavedMediaId = null;
      });
    });
    // A cover chosen in the sitting shows at once, though only Save writes
    // it (issue #5916).
    final picture = _heldCoverPicture() ?? stored;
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
                  _canChangeCover &&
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
  /// Offered only on an unlocked page, and held in its sitting until Save,
  /// as the strip's menu is (issue #5916).
  Future<void> _changeCover() async {
    final session = maybeEditController?.session;
    if (session == null || ref.read(currentDiverIdProvider) == null) return;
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
    final stored = (await loaded(
      ref.read(speciesCoversProvider.future),
      const <String, SpeciesCover>{},
    ))[speciesId];
    if (!mounted || !_stillChoosing(session)) return;
    final shown = _shownCover(session, stored);
    final cropped = {for (final c in crops) c.mediaId};
    final choice = await showSpeciesCoverSheet(
      context,
      entries: speciesStripEntries(
        crops: crops,
        uncropped: [
          for (final m in media)
            if (!cropped.contains(m.id)) m,
        ],
        coverMediaId: shown.mediaId,
        coverIdentificationId: shown.identificationId,
      ),
      hasCover: shown.isChosen,
      canAddFromOutside: ref.read(deviceCapabilitiesProvider).mediaAttach,
    );
    if (choice == null || !mounted || !_stillChoosing(session)) return;
    switch (choice) {
      case CoverFromTile(:final mediaId, :final identificationId):
        _holdCover(
          session,
          HeldTileCover(mediaId: mediaId, identificationId: identificationId),
          stored,
        );
      case CoverAutomatic():
        _holdCover(session, const HeldAutomaticCover(), stored);
      case CoverFromOutside():
        final adopter = ref.read(speciesCoverAdopterProvider);
        final picks = await ref.read(speciesCoverPickerProvider)(context);
        // The picker takes several; the first photo is the cover.
        final asset = picks?.where((a) => !a.isVideo).firstOrNull;
        if (!mounted || !_stillChoosing(session)) return;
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
        _holdCover(
          session,
          HeldOutsideCover(asset: asset, preview: adopter.previewOf(asset)),
          stored,
        );
    }
  }

  /// Whether [session] is still the open sitting that takes a cover. The
  /// cover flow awaits loads, the sheet and the picker, and the page may be
  /// saved or cancelled meanwhile: a sheet then would open on a locked page
  /// and its choice go nowhere (issue #5916).
  bool _stillChoosing(EditSession<Species> session) =>
      mounted &&
      identical(maybeEditController?.session, session) &&
      _canChangeCover &&
      !session.isFrozen &&
      !session.isDisposed;

  /// Holds [cover] in [session] for Save; [stored] is the cover as written,
  /// which choosing again undoes the change.
  void _holdCover(
    EditSession<Species> session,
    HeldSpeciesCover cover,
    SpeciesCover? stored,
  ) {
    if (ref.read(currentDiverIdProvider) == null) return;
    // Read again at Save, which may come after a switch of diver.
    final container = ProviderScope.containerOf(context, listen: false);
    holdSpeciesCover(
      session,
      cover,
      stored: stored,
      diverId: () => container.read(currentDiverIdProvider),
      adopter: ref.read(speciesCoverAdopterProvider),
      covers: ref.read(speciesCoverRepositoryProvider),
    );
  }

  /// The cover as the page shows it: the one held in [session], else
  /// [stored]. A picture from outside is on no tile, so it marks none.
  ({String? mediaId, String? identificationId, bool isChosen}) _shownCover(
    EditSession<Species>? session,
    SpeciesCover? stored,
  ) => switch (session == null ? null : heldSpeciesCover(session)) {
    null => (
      mediaId: stored?.mediaId,
      identificationId: stored?.identificationId,
      isChosen: stored != null,
    ),
    HeldTileCover(:final mediaId, :final identificationId) => (
      mediaId: mediaId,
      identificationId: identificationId,
      isChosen: true,
    ),
    HeldAutomaticCover() => (
      mediaId: null,
      identificationId: null,
      isChosen: false,
    ),
    HeldOutsideCover() => (
      mediaId: null,
      identificationId: null,
      isChosen: true,
    ),
  };

  /// Whether the cover may be changed now: on an unlocked page, and not
  /// while its save runs, which would take no new choice (issue #5916).
  bool get _canChangeCover =>
      isSittingOpen && !(maybeEditController?.isSaving ?? false);

  /// The picture of the cover held in the sitting, or of the one its save
  /// just wrote; null when there is neither (or its picture has not
  /// loaded): the stored picture shows then.
  SpeciesPicture? _heldCoverPicture() {
    final session = maybeEditController?.session;
    final held = session == null ? _coverJustSaved : heldSpeciesCover(session);
    switch (held) {
      case null:
        return null;
      case HeldTileCover(:final mediaId, :final identificationId):
        if (identificationId != null) {
          final crop =
              (ref.watch(speciesCropsProvider(speciesId)).value ??
                      const <SpeciesCrop>[])
                  .where((c) => c.identificationId == identificationId)
                  .firstOrNull;
          if (crop != null) return CropPicture(crop);
        }
        final photo =
            (ref.watch(mediaForSpeciesProvider(speciesId)).value ??
                    const <MediaItem>[])
                .where((m) => m.id == mediaId)
                .firstOrNull;
        return photo == null ? null : PhotoPicture(photo);
      case HeldAutomaticCover():
        // The app's own pick, as the stored pictures make it with no cover.
        return chooseSpeciesPicture(
          bestCrop: ref.watch(speciesBestCropsProvider).value?[speciesId],
          newestPhoto: ref.watch(speciesCoverMediaProvider).value?[speciesId],
        );
      case HeldOutsideCover(:final preview):
        return PhotoPicture(preview);
    }
  }

  /// Whether [picture], as the stored pictures reloaded it, shows the cover
  /// the last save wrote: the chosen tile, the media a pick from outside
  /// became, or the app's own pick after a clear. Read in a listener, so it
  /// reads rather than watches.
  bool _showsSavedCover(SpeciesPicture picture) {
    switch (_coverJustSaved) {
      case null:
        return true;
      case HeldTileCover(:final mediaId, :final identificationId):
        return switch (picture) {
          CropPicture(:final crop) =>
            identificationId == null
                ? crop.mediaId == mediaId
                : crop.identificationId == identificationId,
          PhotoPicture(:final media) =>
            identificationId == null && media.id == mediaId,
          NoPicture() => false,
        };
      case HeldAutomaticCover():
        return picture ==
            chooseSpeciesPicture(
              bestCrop: ref.read(speciesBestCropsProvider).value?[speciesId],
              newestPhoto: ref
                  .read(speciesCoverMediaProvider)
                  .value?[speciesId],
            );
      case HeldOutsideCover():
        final adopted = _coverJustSavedMediaId;
        return adopted == null ||
            switch (picture) {
              CropPicture(:final crop) => crop.mediaId == adopted,
              PhotoPicture(:final media) => media.id == adopted,
              NoPicture() => false,
            };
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
    final stored = ref.watch(speciesCoversProvider).value?[speciesId];
    final session = maybeEditController?.session;
    final shown = _shownCover(session, stored);
    // A locked page offers no cover menu, only the photos; unlocked, the
    // menu holds its choice for Save, as the sheet does (issue #5916).
    final canChangeCover =
        session != null &&
        _canChangeCover &&
        ref.watch(currentDiverIdProvider) != null;
    return SpeciesCropStrip(
      crops: crops,
      uncropped: [
        for (final m in media)
          if (!cropped.contains(m.id)) m,
      ],
      media: media,
      coverIdentificationId: shown.identificationId,
      coverMediaId: shown.mediaId,
      onSetCover: !canChangeCover
          ? null
          : (mediaId, identificationId) => _holdCover(
              session,
              HeldTileCover(
                mediaId: mediaId,
                identificationId: identificationId,
              ),
              stored,
            ),
      onClearCover: !canChangeCover
          ? null
          : () => _holdCover(session, const HeldAutomaticCover(), stored),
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
