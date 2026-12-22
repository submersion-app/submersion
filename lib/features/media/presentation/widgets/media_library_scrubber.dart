import 'package:flutter/material.dart';
import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';
import 'package:submersion/features/media/presentation/helpers/media_scrubber_details.dart';
import 'package:submersion/features/media/presentation/helpers/media_scrubber_knots.dart';
import 'package:submersion/features/media/presentation/helpers/media_scrubber_labels.dart';
import 'package:submersion/features/media/presentation/providers/media_library_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_library_sort_provider.dart';
import 'package:submersion/features/media/presentation/providers/media_scrubber_providers.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_grid.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/list_scrubber/list_scrubber.dart';
import 'package:submersion/shared/widgets/list_scrubber/list_scrubber_mapping.dart';
import 'package:submersion/shared/widgets/list_scrubber/scrubber_marker.dart';

final _log = LoggerService.forClass(MediaLibraryScrubber);

/// Builds the Library's justified scroll view with the scrubber's
/// [controller] (null keeps the view on the inherited primary controller)
/// and a callback for each new layout table.
typedef MediaLibraryScrollViewBuilder =
    Widget Function(
      ScrollController? controller,
      ValueChanged<JustifiedMediaTable> onTable,
    );

/// The Library's scrubber: the Dives list's scrubber over every photo the
/// Library's query holds, loaded or not, with the thumb, labels and grid in
/// exact step (issue #5449).
class MediaLibraryScrubber extends ConsumerStatefulWidget {
  const MediaLibraryScrubber({
    super.key,
    required this.view,
    required this.loadedEntries,
    required this.sectionSizes,
    required this.topPadding,
    required this.builder,
  });

  final MediaScrubberView view;

  /// The loaded rows in the grid's order.
  final List<MediaLibraryEntry> loadedEntries;

  /// The loaded rows per group, in order: one group for the flat grid.
  final List<int> sectionSizes;

  /// The scroll view's padding above the gallery.
  final double topPadding;
  final MediaLibraryScrollViewBuilder builder;

  @override
  ConsumerState<MediaLibraryScrubber> createState() =>
      _MediaLibraryScrubberState();
}

class _MediaLibraryScrubberState extends ConsumerState<MediaLibraryScrubber> {
  final ScrollController _own = ScrollController();
  bool _loading = false;
  int _drop = 0;

  JustifiedMediaTable? _table;
  final _mapping = _CurrentMapping();

  List<MediaScrubberEntry>? _entries;
  MediaScrubberView? _view;
  SortState<MediaSortField>? _sort;
  UnitFormatter? _units;
  String? _locale;
  List<MediaLibraryEntry>? _loaded;
  Color? _stripe;
  int _loadedSlotCount = 0;
  List<ScrubberMarker> _markers = const [];
  List<int> _favorites = const [];
  List<ScrubberSegment> _segments = const [];
  List<ScrubberDensityBin> _density = const [];

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  /// The inherited primary controller where the platform hands one down
  /// (the iOS status-bar tap scrolls through it), else the scrubber's own.
  ScrollController? _inherited(BuildContext context) =>
      PrimaryScrollController.shouldInherit(context, Axis.vertical)
      ? PrimaryScrollController.maybeOf(context)
      : null;

  void _onTable(JustifiedMediaTable table) {
    _table = table;
    _mapping.update(table, widget.sectionSizes, widget.topPadding);
  }

  /// Recomputes what the scrubber draws only when what it is built from
  /// changes.
  void _refreshCache({
    required List<MediaScrubberEntry> entries,
    required SortState<MediaSortField> sort,
    required UnitFormatter units,
    required AppLocalizations l10n,
    required String locale,
    required Color stripe,
  }) {
    final view = widget.view;
    final loaded = widget.loadedEntries;
    final labelsChanged =
        !identical(entries, _entries) ||
        view != _view ||
        sort != _sort ||
        units != _units ||
        locale != _locale ||
        stripe != _stripe;
    if (labelsChanged) {
      _markers = mediaScrubberMarkers(
        entries,
        view,
        sort.field,
        direction: sort.direction,
        units: units,
        l10n: l10n,
      );
      _favorites = mediaScrubberFavoriteSlots(entries);
      final byDate =
          view == MediaScrubberView.grid &&
          sort.field == MediaSortField.dateTaken;
      _segments = byDate ? mediaScrubberDiveRuns(entries, stripe) : const [];
      _density = byDate ? mediaScrubberMonthBins(entries) : const [];
    }
    if (labelsChanged || !identical(loaded, _loaded)) {
      // The index's rows that are loaded: the run of it the loaded rows
      // match from the top. A reload that has not reached the index yet
      // matches less, and the scrubber reaches only that far until it does.
      var count = 0;
      final most = entries.length < loaded.length
          ? entries.length
          : loaded.length;
      while (count < most && entries[count].id == loaded[count].item.id) {
        count++;
      }
      _loadedSlotCount = count;
    }
    _entries = entries;
    _view = view;
    _sort = sort;
    _units = units;
    _locale = locale;
    _loaded = loaded;
    _stripe = stripe;
  }

  @override
  Widget build(BuildContext context) {
    final notifier = ref.watch(mediaLibraryNotifierProvider.notifier);
    final index = ref.watch(mediaScrubberIndexProvider).value;
    // Kept through a refetch for the same query; never used for another.
    final entries = index != null && index.builtFor(notifier)
        ? index.entries
        : const <MediaScrubberEntry>[];
    final sort = ref.watch(mediaLibrarySortProvider);
    final units = ref.watch(unitFormatterProvider);
    final l10n = context.l10n;
    _refreshCache(
      entries: entries,
      sort: sort,
      units: units,
      l10n: l10n,
      locale: Localizations.localeOf(context).toString(),
      stripe: Theme.of(context).colorScheme.tertiary.withValues(alpha: 0.7),
    );
    _mapping.update(_table, widget.sectionSizes, widget.topPadding);
    final inherited = _inherited(context);
    final controller = inherited ?? _own;
    final view = widget.view;
    final field = sort.field;

    return ListScrubber(
      controller: controller,
      slotCount: entries.length,
      loadedSlotCount: _loadedSlotCount,
      mapping: _mapping,
      labelFor: (slot) => mediaScrubberValue(
        entries[slot],
        view,
        field,
        units: units,
        l10n: l10n,
      ),
      detailFor: (slot) => mediaScrubberDetail(
        entries[slot],
        view,
        field,
        units: units,
        l10n: l10n,
      ),
      markers: _markers,
      highlightTicks: _favorites,
      highlightTickColor: AppColors.favorite,
      segments: _segments,
      density: _density,
      busyLabel: _loading ? l10n.common_label_loading : null,
      onScrubEnd: (slot) => _land(entries, slot),
      child: widget.builder(inherited == null ? _own : null, _onTable),
    );
  }

  /// Only the latest drop clears the busy state and lands. A drop on a
  /// loaded photo leaves the grid where the drag put it when the photo is
  /// in full view, and otherwise scrolls only as far as it takes to show
  /// it; a drop past the loaded photos loads through it and puts it at the
  /// top, as the Dives scrubber does.
  Future<void> _land(List<MediaScrubberEntry> entries, int slot) async {
    final drop = ++_drop;
    final id = entries[slot].id;
    final needsLoad = !widget.loadedEntries.any((e) => e.item.id == id);
    if (_loading != needsLoad) setState(() => _loading = needsLoad);
    if (!needsLoad) {
      _show(drop, id, toTop: false);
      return;
    }
    var loaded = false;
    try {
      loaded = await ref
          .read(mediaLibraryNotifierProvider.notifier)
          .loadThrough(id, targetIndex: slot);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to load the media library through a scrubber drop',
        error: e,
        stackTrace: stackTrace,
      );
    } finally {
      if (mounted && drop == _drop) setState(() => _loading = false);
    }
    if (!mounted || drop != _drop || !loaded) return;
    _show(drop, id, toTop: true);
  }

  /// Shows [id] after the frame lays out its rows, unless a later drop came
  /// in first.
  void _show(int drop, String id, {required bool toTop}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || drop != _drop) return;
      final controller = _inherited(context) ?? _own;
      final table = _table;
      if (!controller.hasClients || table == null) return;
      final slot = widget.loadedEntries.indexWhere((e) => e.item.id == id);
      final place = _placeOf(table, slot);
      if (place == null) return;
      final position = controller.position;
      final max = position.maxScrollExtent;
      double clamp(double offset) => offset.clamp(0.0, max);
      final cell = table.cellOf(place.section, place.tile);
      if (toTop) {
        // The photo's own row, not a point part way down it; a group's
        // first photo shows its group's header.
        final first = place.tile == 0 ? table.firstCellOf(place.section) : cell;
        controller.jumpTo(clamp(table.rectOf(first).top + widget.topPadding));
        return;
      }
      final rect = table.rectOf(cell).shift(Offset(0, widget.topPadding));
      final top = position.pixels;
      final bottom = top + position.viewportDimension;
      if (rect.top >= top && rect.bottom <= bottom) return;
      controller.jumpTo(
        clamp(
          rect.top < top ? rect.top : rect.bottom - position.viewportDimension,
        ),
      );
    });
  }

  /// The group and index in it of loaded row [slot], or null when the
  /// table does not hold it.
  ({int section, int tile})? _placeOf(JustifiedMediaTable table, int slot) {
    if (slot < 0) return null;
    var start = 0;
    for (var s = 0; s < widget.sectionSizes.length; s++) {
      final size = widget.sectionSizes[s];
      if (slot < start + size) {
        final tile = slot - start;
        return table.tileCellOf(s, tile) == null
            ? null
            : (section: s, tile: tile);
      }
      start += size;
    }
    return null;
  }
}

/// The mapping for the current layout, rebuilt only when the table or the
/// groups change. The table arrives during layout, after the scrubber has
/// built, so the scrubber holds this and it reads the latest table when
/// asked.
class _CurrentMapping implements ListScrubberMapping {
  JustifiedMediaTable? _table;
  List<int>? _sizes;
  double? _topPadding;
  ListScrubberMapping? _mapping;

  void update(JustifiedMediaTable? table, List<int> sizes, double topPadding) {
    if (identical(table, _table) &&
        _sameSizes(sizes) &&
        topPadding == _topPadding) {
      return;
    }
    _table = table;
    _sizes = sizes;
    _topPadding = topPadding;
    _mapping = table == null
        ? null
        : mediaScrubberMapping(table, sizes, topPadding: topPadding);
  }

  bool _sameSizes(List<int> sizes) {
    final old = _sizes;
    if (old == null || old.length != sizes.length) return false;
    for (var i = 0; i < sizes.length; i++) {
      if (old[i] != sizes[i]) return false;
    }
    return true;
  }

  @override
  double scrollForSlot(num slot, {required double maxScrollExtent}) =>
      _mapping?.scrollForSlot(slot, maxScrollExtent: maxScrollExtent) ?? 0;

  @override
  double slotForScroll(double pixels, {required double maxScrollExtent}) =>
      _mapping?.slotForScroll(pixels, maxScrollExtent: maxScrollExtent) ?? 0;
}
