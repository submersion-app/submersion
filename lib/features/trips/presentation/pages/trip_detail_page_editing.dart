part of 'trip_detail_page.dart';

/// The trip page's use of the shared editing host and its tabs (issue
/// #4527, phase 3): what is its own about saving, reading back, its cards,
/// the tab each is on and the frames they sit in.
mixin _TripDetailPageEditing
    on
        ConsumerState<TripDetailPage>,
        RecordEditHost<TripDetailPage, Trip>,
        RecordOpenUnlocked<TripDetailPage, Trip>,
        RecordEditTabs<TripDetailPage, Trip> {
  TabController get tabController;

  /// Which page of the Overview's story shows.
  ValueNotifier<TripStorySelection?> get storySelection;

  /// The cards only the story's Trip page draws, of those the Overview has:
  /// all of its cards but Notes, which a day page draws too, as its Day
  /// plan.
  static final _onStoryTripPage = tripStoryTripPageCards.difference({
    TripCardId.notes,
  });

  /// Shows the story's Trip page, where [id] is drawn, when the story is on
  /// a day: a card asked to show itself there (a Save refused for it, one
  /// brought in from the strip, an edit address naming it) would otherwise
  /// be opened out of sight.
  void showStoryPageOf(TripCardId id) {
    if (!_onStoryTripPage.contains(id)) return;
    const tripPage = TripStorySelection.trip();
    if (storySelection.value != tripPage) storySelection.value = tripPage;
  }

  @override
  String get hostRecordId => widget.tripId;

  @override
  bool openUnlockedOf(TripDetailPage widget) => widget.openUnlocked;

  @override
  VoidCallback? get onOpenedSittingEnded => widget.onSittingEnded;

  @override
  void initState() {
    super.initState();
    // A locked page is in the slot from the start, so a drop on it is
    // refused rather than held in an unlocked page of the trip beneath.
    _tellDropSlot();
  }

  @override
  void didUpdateWidget(TripDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The list's pane can hand this page another trip.
    _tellDropSlot();
  }

  @override
  void onEditChanged() {
    _tellDropSlot();
    noteOpenedSittingEnded();
    super.onEditChanged();
    final request = maybeEditController?.revealRequest;
    if (request == null) return;
    final id = TripCardId.values.asNameMap()[request.cardId];
    if (id != null) showStoryPageOf(id);
  }

  @override
  void disposeEditing() {
    _tellDropSlot(gone: true);
    super.disposeEditing();
  }

  /// Where a photo drop finds this page (issue #1746), read once so the
  /// page's entry can still be taken away once the page has gone.
  late final StateController<List<OpenTripSitting>> _dropSlot = ref.read(
    openTripSittingsProvider.notifier,
  );

  /// What this page last told [_dropSlot]: its trip and its sitting.
  (String, EditSession<Trip>?)? _told;

  /// Tells a photo drop which trip this page shows and its open sitting, or
  /// that the page has gone, as a gear item page does. Set after the
  /// frame's work, since a lock can come while the page is being built.
  void _tellDropSlot({bool gone = false}) {
    final session = gone ? null : maybeEditController?.session;
    final id = session?.stored.id ?? hostRecordId;
    final told = gone ? null : (id, session);
    if (told == _told) return;
    _told = told;
    final slot = _dropSlot;
    final entry = gone
        ? null
        : OpenTripSitting(
            page: this,
            tripId: id,
            session: session,
            showPhotos: () => showTab(TripCardId.photos.tab!.index),
          );
    Future.microtask(() {
      // The app (its provider scope) may have gone with the page.
      if (!slot.mounted) return;
      slot.state = withTripPage(slot.state, page: this, entry: entry);
    });
  }

  @override
  Iterable<EditCard<Trip>> get hostEditCards => tripEditCards.values;

  // Tabs.

  @override
  int? tabOfCard(String cardId) =>
      TripCardId.values.asNameMap()[cardId]?.tab?.index;

  @override
  int get tabInView => tabController.index;

  @override
  void showTab(int tab) => tabController.animateTo(tab);

  /// The cards the page leaves out while they are empty, on every tab.
  @override
  List<AddStripEntry> addStripEntriesOnEveryTab(Trip working) {
    final session = maybeEditController?.session;
    if (session == null) return const [];
    return [
      for (final id in tripOptionalCards)
        if (_offered(id, working) && !_showsWhileEmpty(id))
          AddStripEntry(
            cardId: id.name,
            label: tripEditCards[id]!.title(context),
            changed: session.changedCardIds.contains(id.name),
          ),
    ];
  }

  /// Whether the strip offers [id]: an empty card, or the Plan from the
  /// trip's first day, when the story has no place of its own for it. The
  /// Overview is laid out from the trip as stored while unlocked; a new
  /// trip's always has the Plan row. The Courses are asked of the sitting,
  /// which holds them.
  bool _offered(TripCardId id, Trip working) {
    if (id == TripCardId.plan) {
      // A new trip's Overview always draws its Plan row (plan 11).
      if (isCreating) return false;
      final stored = maybeEditController?.session?.stored ?? working;
      // A trip not dated yet shows the prepare Overview, which draws the
      // Plan row (issue #5287).
      return stored.hasDates && !stored.startsAfter(clock.now());
    }
    if (id == TripCardId.courses) {
      // A new trip has its courses added once it exists.
      final session = maybeEditController?.session;
      if (isCreating || session == null) return false;
      return tripCoursesInSitting(ref.read, session)?.isEmpty ?? false;
    }
    return tripEditCards[id]!.isEmpty(working);
  }

  /// Whether [id] is shown though empty: open or brought in from the strip
  /// during the sitting.
  bool _showsWhileEmpty(TripCardId id) {
    final controller = maybeEditController;
    if (controller == null || !controller.isUnlocked) return false;
    return controller.openCardIds.contains(id.name) ||
        controller.addedCardIds.contains(id.name);
  }

  /// Opens the card [id], unlocking the page on [shown] first when it is
  /// locked.
  void _openCard(TripCardId id, Trip shown) {
    final controller = editController;
    if (!controller.isUnlocked) controller.unlock(shown);
    if (!controller.isUnlocked) return;
    showTab((id.tab ?? TripDetailTab.overview).index);
    controller.openCard(id.name);
  }

  /// What the page hands its tabs: the trip as the cards show it, the trip
  /// the Overview lays itself out from, and the frames.
  TripCardSlots _slots(Trip shown, Trip stored) {
    final session = maybeEditController?.session;
    return TripCardSlots(
      shown: shown,
      layout: session?.stored ?? stored,
      session: session,
      frame: (id, child) {
        final card = tripEditCards[id];
        if (card == null) return child;
        return RecordCardFrame<Trip>(card: card, child: child);
      },
      dayPlanFrame: (day, child) {
        final notes = tripEditCards[TripCardId.notes]!;
        return RecordCardFrame<Trip>(
          card: EditCard<Trip>(
            id: notes.id,
            title: notes.title,
            isEmpty: notes.isEmpty,
            editorBuilder: (context, session) =>
                TripDayPlanCardEditor(session: session, day: day),
          ),
          child: child,
        );
      },
      showsWhileEmpty: _showsWhileEmpty,
      isOpen: (id) =>
          maybeEditController?.openCardIds.contains(id.name) ?? false,
      openCard: (id) => _openCard(id, shown),
      unlockAt: (id) {
        final controller = editController;
        if (!controller.isUnlocked) controller.unlock(shown);
        if (!controller.isUnlocked) return null;
        showTab((id.tab ?? TripDetailTab.overview).index);
        return controller.session;
      },
    );
  }
}
