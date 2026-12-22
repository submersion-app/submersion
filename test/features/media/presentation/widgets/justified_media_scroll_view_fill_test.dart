import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_grid.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_scroll_view.dart';

class _Tile extends StatelessWidget {
  const _Tile();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

/// A gallery that grows by [pageSize] square thumbnails each time the view
/// asks for more, up to [total], as the Library's paged reads do.
class _PagedGallery extends StatefulWidget {
  const _PagedGallery({
    required this.pageSize,
    required this.total,
    required this.onLoadMore,
  });

  final int pageSize;
  final int total;
  final VoidCallback onLoadMore;

  @override
  State<_PagedGallery> createState() => _PagedGalleryState();
}

class _PagedGalleryState extends State<_PagedGallery> {
  late int _loaded = widget.pageSize;

  bool get _hasMore => _loaded < widget.total;

  void _loadMore() {
    widget.onLoadMore();
    if (!_hasMore) return;
    setState(() {
      _loaded = (_loaded + widget.pageSize).clamp(0, widget.total);
    });
  }

  @override
  Widget build(BuildContext context) {
    return JustifiedMediaScrollView(
      sectionsFor: (_) => [
        JustifiedSection(
          headerExtents: const [],
          ratios: List<double>.filled(_loaded, 1),
        ),
      ],
      rowHeight: 80,
      cellBuilder: (context, cell) => const _Tile(),
      hasMore: _hasMore,
      onLoadMore: _loadMore,
    );
  }
}

/// The gallery loads its next page when the loaded rows leave the end of
/// the view in reach without a scroll (issue #5584), not only on a scroll.
void main() {
  Future<void> setSize(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpGallery(WidgetTester tester, Widget gallery) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: gallery)));
    // The metrics notice comes after the frame that laid the view out.
    await tester.pumpAndSettle();
  }

  testWidgets('a first page that does not fill the view asks for the next', (
    tester,
  ) async {
    await setSize(tester, const Size(800, 1200));
    var calls = 0;
    await pumpGallery(
      tester,
      JustifiedMediaScrollView(
        sectionsFor: (_) => [
          JustifiedSection(
            headerExtents: const [],
            ratios: List<double>.filled(4, 1),
          ),
        ],
        rowHeight: 80,
        cellBuilder: (context, cell) => const SizedBox.shrink(),
        hasMore: true,
        onLoadMore: () => calls++,
      ),
    );

    expect(calls, greaterThan(0));
  });

  testWidgets('keeps loading until the view is filled, then stops', (
    tester,
  ) async {
    await setSize(tester, const Size(800, 1200));
    var calls = 0;
    await pumpGallery(
      tester,
      _PagedGallery(pageSize: 10, total: 2000, onLoadMore: () => calls++),
    );

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    // Filled past the view and the load-ahead margin, and by no more than
    // a page (10 thumbnails, about two rows of 80): the whole library must
    // not stream in with nobody scrolling.
    expect(
      position.maxScrollExtent,
      greaterThan(JustifiedMediaScrollView.loadMoreThreshold),
    );
    expect(
      position.maxScrollExtent,
      lessThan(JustifiedMediaScrollView.loadMoreThreshold + 200),
    );
    expect(calls, lessThan(40));
  });

  testWidgets('a library smaller than the view loads all of it', (
    tester,
  ) async {
    await setSize(tester, const Size(800, 1200));
    var calls = 0;
    await pumpGallery(
      tester,
      _PagedGallery(pageSize: 5, total: 12, onLoadMore: () => calls++),
    );

    // Three pages: the first, then two more asked for without a scroll.
    expect(find.byType(_Tile), findsNWidgets(12));
    expect(calls, 2);
  });

  testWidgets('a window made taller asks for the next page', (tester) async {
    await setSize(tester, const Size(800, 600));
    var calls = 0;
    await pumpGallery(
      tester,
      JustifiedMediaScrollView(
        sectionsFor: (_) => [
          JustifiedSection(
            headerExtents: const [],
            ratios: List<double>.filled(100, 1),
          ),
        ],
        rowHeight: 80,
        cellBuilder: (context, cell) => const SizedBox.shrink(),
        hasMore: true,
        onLoadMore: () => calls++,
      ),
    );
    expect(calls, 0);

    // Same width, so the same layout table: only the metrics change.
    tester.view.physicalSize = const Size(800, 1600);
    await tester.pumpAndSettle();

    expect(calls, greaterThan(0));
  });

  testWidgets('a first page that fills the view waits for a scroll', (
    tester,
  ) async {
    await setSize(tester, const Size(800, 600));
    var calls = 0;
    await pumpGallery(
      tester,
      JustifiedMediaScrollView(
        sectionsFor: (_) => [
          JustifiedSection(
            headerExtents: const [],
            ratios: List<double>.filled(200, 1),
          ),
        ],
        rowHeight: 80,
        cellBuilder: (context, cell) => const SizedBox.shrink(),
        hasMore: true,
        onLoadMore: () => calls++,
      ),
    );

    expect(calls, 0);
  });

  testWidgets('scrolling a full view to its end asks for the next page', (
    tester,
  ) async {
    await setSize(tester, const Size(800, 600));
    var calls = 0;
    await pumpGallery(
      tester,
      JustifiedMediaScrollView(
        sectionsFor: (_) => [
          JustifiedSection(
            headerExtents: const [],
            ratios: List<double>.filled(200, 1),
          ),
        ],
        rowHeight: 80,
        cellBuilder: (context, cell) => const SizedBox.shrink(),
        hasMore: true,
        onLoadMore: () => calls++,
      ),
    );
    expect(calls, 0);

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();

    expect(calls, greaterThan(0));
  });

  testWidgets('a scrollable nested in a cell asks for nothing', (tester) async {
    await setSize(tester, const Size(800, 600));
    var calls = 0;
    await pumpGallery(
      tester,
      JustifiedMediaScrollView(
        sectionsFor: (_) => [
          JustifiedSection(
            headerExtents: const [],
            ratios: List<double>.filled(200, 1),
          ),
        ],
        rowHeight: 80,
        // A short horizontal list: its own end is always in reach.
        cellBuilder: (context, cell) => ListView(
          scrollDirection: Axis.horizontal,
          children: const [SizedBox(width: 4)],
        ),
        hasMore: true,
        onLoadMore: () => calls++,
      ),
    );

    expect(calls, 0);
  });

  testWidgets('nothing more to load asks for nothing', (tester) async {
    await setSize(tester, const Size(800, 1200));
    var calls = 0;
    await pumpGallery(
      tester,
      JustifiedMediaScrollView(
        sectionsFor: (_) => [
          JustifiedSection(
            headerExtents: const [],
            ratios: List<double>.filled(4, 1),
          ),
        ],
        rowHeight: 80,
        cellBuilder: (context, cell) => const SizedBox.shrink(),
        hasMore: false,
        onLoadMore: () => calls++,
      ),
    );

    expect(calls, 0);
  });
}
