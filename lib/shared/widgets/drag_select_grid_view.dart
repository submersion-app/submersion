import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import 'package:submersion/shared/haptics/app_haptics.dart';

/// Signature for the item builder used by [DragSelectGridView].
///
/// [context] is the build context, [item] is the data item of type [T],
/// and [isSelected] indicates whether the item is currently selected.
typedef DragSelectItemBuilder<T> =
    Widget Function(BuildContext context, T item, bool isSelected);

/// A grid view that supports drag-to-range-select inside selection mode.
///
/// In normal mode, selection mode is entered only through the surface's own
/// Select control, never by a gesture on an item. Without
/// [onItemPressHover] no long-press recognizer is registered at all, so a
/// hold falls through to the tap recognizer (which has no upper duration
/// bound) and fires [onItemTap] on release, exactly as a quick tap would.
/// With it, a touch hold is a press reported there instead, and only a mouse
/// hold still taps.
///
/// In selection mode, taps toggle individual items, and long-pressing an item
/// anchors a drag; dragging from the anchor adds every item between anchor and
/// finger position to the existing selection. When selection becomes empty,
/// selection mode exits automatically.
///
/// This widget is a pure Flutter widget with no Riverpod dependency.
/// It communicates entirely via callbacks.
class DragSelectGridView<T> extends StatefulWidget {
  /// The list of data items to display in the grid.
  final List<T> items;

  /// Builder that creates a widget for each item.
  final DragSelectItemBuilder<T> itemBuilder;

  /// Delegate that controls the layout of the grid.
  final SliverGridDelegate gridDelegate;

  /// The initial set of selected indices.
  final Set<int> initialSelection;

  /// Called whenever the selection changes.
  final ValueChanged<Set<int>> onSelectionChanged;

  /// Called when selection mode is entered or exited.
  final ValueChanged<bool> onSelectionModeChanged;

  /// Called when an item is tapped while not in selection mode.
  final ValueChanged<int>? onItemTap;

  /// Padding around the grid.
  final EdgeInsetsGeometry? padding;

  /// Whether the grid should shrink-wrap its contents.
  final bool shrinkWrap;

  /// Custom scroll physics for the grid.
  final ScrollPhysics? physics;

  /// Whether to start in selection mode.
  final bool startInSelectionMode;

  /// Indices of items that cannot be selected (e.g., already-linked items).
  final Set<int> disabledIndices;

  /// Whether unchecking the last item leaves selection mode on its own.
  ///
  /// Set false when an outer selection controller owns the mode: it alone
  /// knows whether the mode was entered deliberately (Select button, which
  /// must survive at zero checked) or incidentally (which must evaporate),
  /// and the grid cannot tell those apart. The owner then drives the grid back
  /// out through [startInSelectionMode].
  final bool exitOnEmptySelection;

  /// Called, outside selection mode, as a touch or stylus long press moves
  /// over the items (issue #5217), so a surface can mark the item under the
  /// finger the way a mouse hover marks it.
  ///
  /// Called with the pressed item's index once the press is accepted, with
  /// each different index the finger moves onto, and with null when the
  /// finger lifts or the pointer is cancelled. A gap between items, or a
  /// point off the grid, reports nothing: the press stays on the last item.
  /// If the grid is disposed mid-press, the null comes after that frame,
  /// because the listener may write state a build must not.
  ///
  /// A mouse never reports here; it hovers, and its hold still taps.
  final ValueChanged<int?>? onItemPressHover;

  const DragSelectGridView({
    super.key,
    required this.items,
    required this.itemBuilder,
    required this.gridDelegate,
    this.initialSelection = const {},
    required this.onSelectionChanged,
    required this.onSelectionModeChanged,
    this.onItemTap,
    this.padding,
    this.shrinkWrap = false,
    this.physics,
    this.startInSelectionMode = false,
    this.disabledIndices = const {},
    this.exitOnEmptySelection = true,
    this.onItemPressHover,
  });

  @override
  State<DragSelectGridView<T>> createState() => _DragSelectGridViewState<T>();
}

class _DragSelectGridViewState<T> extends State<DragSelectGridView<T>> {
  late Set<int> _selectedIndices;
  late bool _isSelectionMode;
  int? _dragAnchorIndex;
  Set<int> _preDragSelection = {};
  final ScrollController _scrollController = ScrollController();
  Timer? _autoScrollTimer;

  /// Keys for each grid item, used for hit-testing during drag.
  final Map<int, GlobalKey> _itemKeys = {};

  /// Edge zone in pixels where auto-scroll triggers during drag.
  static const double _autoScrollEdgeZone = 50.0;

  /// Auto-scroll speed in pixels per tick.
  static const double _autoScrollSpeed = 8.0;

  @override
  void initState() {
    super.initState();
    _selectedIndices = Set<int>.from(widget.initialSelection);
    _isSelectionMode = widget.startInSelectionMode;
  }

  @override
  void didUpdateWidget(covariant DragSelectGridView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!setEquals(widget.initialSelection, oldWidget.initialSelection)) {
      _selectedIndices = Set<int>.from(widget.initialSelection);
    }
    if (widget.startInSelectionMode != oldWidget.startInSelectionMode) {
      _isSelectionMode = widget.startInSelectionMode;
    }
    _pressSurvivesUpdate(oldWidget);
  }

  /// Squares a press in progress with a new widget.
  ///
  /// When the cell that holds the press stops listening (selection mode, no
  /// callback, or its item is gone), its lift will never arrive, so the press
  /// ends now, told to the callback that heard it start. When only the item
  /// under the finger is gone, that report ends but the press goes on, and
  /// its next move reports afresh. When another item, or the same item with
  /// new data, sits at the reported index, the index is reported again, so
  /// the surface marks what is under the finger now.
  void _pressSurvivesUpdate(DragSelectGridView<T> oldWidget) {
    final pressCell = _pressCell;
    final pressIndex = _pressIndex;
    if (pressCell == null) return;
    if (!_pressHoverActive || pressCell >= widget.items.length) {
      _pressCell = null;
      _endPressAfterFrame(oldWidget.onItemPressHover);
    } else if (pressIndex == null) {
      return;
    } else if (pressIndex >= widget.items.length) {
      _endPressAfterFrame(oldWidget.onItemPressHover);
    } else if (widget.items[pressIndex] != oldWidget.items[pressIndex]) {
      final onItemPressHover = widget.onItemPressHover;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pressIndex == pressIndex) {
          onItemPressHover?.call(pressIndex);
        }
      });
    }
  }

  @override
  void dispose() {
    _pressCell = null;
    _endPressAfterFrame(widget.onItemPressHover);
    _autoScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  /// The item a touch press last reported through
  /// [DragSelectGridView.onItemPressHover], while the finger is down.
  int? _pressIndex;

  /// The cell whose recognizer holds the press: only its finger moves,
  /// lifts or cancels the press, so a second finger elsewhere neither ends
  /// it nor starts another.
  int? _pressCell;

  /// Starts a press from [cell], unless another finger already holds one.
  void _pressStarted(int cell) {
    if (_pressCell != null) return;
    _pressCell = cell;
    _pressMovedTo(cell);
  }

  /// Reports [index] as the pressed item, unless it is no item (a gap, off
  /// the grid) or the one already reported.
  void _pressMovedTo(int? index) {
    if (index == null || index == _pressIndex) return;
    _pressIndex = index;
    AppHaptics.of(context).selection();
    widget.onItemPressHover?.call(index);
  }

  /// Whether items listen for a touch press to report through
  /// [DragSelectGridView.onItemPressHover].
  bool get _pressHoverActive =>
      !_isSelectionMode && widget.onItemPressHover != null;

  /// The pointers a press comes from: everything but a mouse (and a
  /// trackpad's pan, which is no press).
  static const Set<PointerDeviceKind> _pressDevices = {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };

  /// Ends the press, if one was reported, by telling [onItemPressHover]
  /// null after this frame: it is called from a build or a teardown, where
  /// the listener may not write state.
  void _endPressAfterFrame(ValueChanged<int?>? onItemPressHover) {
    if (_pressIndex == null) return;
    _pressIndex = null;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => onItemPressHover?.call(null),
    );
  }

  /// Ends the press, if one was reported.
  void _pressEnded() {
    _pressCell = null;
    if (_pressIndex == null) return;
    _pressIndex = null;
    widget.onItemPressHover?.call(null);
  }

  /// Anchor a range drag on [anchorIndex], keeping what is already checked.
  ///
  /// Only reachable in selection mode, so the drag extends a selection the
  /// user already opened rather than starting one. [_preDragSelection] is the
  /// set as it stood before the anchor was added, because [_onDragUpdate]
  /// re-unions it with the whole anchor-to-finger span on every move.
  void _beginRangeDrag(int anchorIndex) {
    if (widget.disabledIndices.contains(anchorIndex)) return;
    final priorSelection = Set<int>.from(_selectedIndices);
    setState(() {
      _dragAnchorIndex = anchorIndex;
      _preDragSelection = priorSelection;
      _selectedIndices = Set<int>.from(priorSelection)..add(anchorIndex);
    });
    widget.onSelectionChanged(_selectedIndices);
    AppHaptics.of(context).confirm();
  }

  void _toggleSelection(int index) {
    if (widget.disabledIndices.contains(index)) return;
    final newSelection = Set<int>.from(_selectedIndices);
    if (newSelection.contains(index)) {
      newSelection.remove(index);
    } else {
      newSelection.add(index);
    }

    setState(() {
      _selectedIndices = newSelection;
      if (_selectedIndices.isEmpty && widget.exitOnEmptySelection) {
        _isSelectionMode = false;
        widget.onSelectionModeChanged(false);
      }
    });
    widget.onSelectionChanged(_selectedIndices);
  }

  /// Finds the item index at a global position by hit-testing item keys.
  int? _indexAtPosition(Offset globalPosition) {
    for (final entry in _itemKeys.entries) {
      final renderBox =
          entry.value.currentContext?.findRenderObject() as RenderBox?;
      if (renderBox == null || !renderBox.hasSize) continue;

      final localPosition = renderBox.globalToLocal(globalPosition);
      if (renderBox.paintBounds.contains(localPosition)) {
        return entry.key;
      }
    }
    return null;
  }

  void _onDragUpdate(Offset globalPosition) {
    if (_dragAnchorIndex == null) return;

    final currentIndex = _indexAtPosition(globalPosition);
    if (currentIndex == null) return;

    final rangeStart = min(_dragAnchorIndex!, currentIndex);
    final rangeEnd = max(_dragAnchorIndex!, currentIndex);
    final dragRangeIndices = Set<int>.from(
      List.generate(
        rangeEnd - rangeStart + 1,
        (i) => rangeStart + i,
      ).where((i) => !widget.disabledIndices.contains(i)),
    );

    final newSelection = Set<int>.from(_preDragSelection)
      ..addAll(dragRangeIndices);

    if (!setEquals(newSelection, _selectedIndices)) {
      if (newSelection.length != _selectedIndices.length) {
        AppHaptics.of(context).selection();
      }

      setState(() {
        _selectedIndices = newSelection;
      });
      widget.onSelectionChanged(_selectedIndices);
    }

    _handleAutoScroll(globalPosition);
  }

  void _onDragEnd() {
    _dragAnchorIndex = null;
    _preDragSelection = {};
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
  }

  void _handleAutoScroll(Offset globalPosition) {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !_scrollController.hasClients) return;

    final localY = renderBox.globalToLocal(globalPosition).dy;
    final height = renderBox.size.height;

    double scrollDelta = 0;
    if (localY < _autoScrollEdgeZone) {
      final proximity = 1.0 - (localY / _autoScrollEdgeZone).clamp(0.0, 1.0);
      scrollDelta = -_autoScrollSpeed * proximity;
    } else if (localY > height - _autoScrollEdgeZone) {
      final proximity =
          1.0 - ((height - localY) / _autoScrollEdgeZone).clamp(0.0, 1.0);
      scrollDelta = _autoScrollSpeed * proximity;
    }

    if (scrollDelta != 0) {
      _autoScrollTimer?.cancel();
      _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
        if (!_scrollController.hasClients) return;
        final newOffset = (_scrollController.offset + scrollDelta).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        _scrollController.jumpTo(newOffset);
      });
    } else {
      _autoScrollTimer?.cancel();
      _autoScrollTimer = null;
    }
  }

  GlobalKey _keyForIndex(int index) {
    return _itemKeys.putIfAbsent(index, GlobalKey.new);
  }

  @override
  Widget build(BuildContext context) {
    // Clean up keys for indices that no longer exist.
    _itemKeys.removeWhere((key, _) => key >= widget.items.length);

    return GridView.builder(
      controller: widget.shrinkWrap ? null : _scrollController,
      shrinkWrap: widget.shrinkWrap,
      physics: widget.physics,
      padding: widget.padding,
      gridDelegate: widget.gridDelegate,
      itemCount: widget.items.length,
      itemBuilder: (context, index) {
        final isSelected = _selectedIndices.contains(index);
        final pressHover = _pressHoverActive;
        final item = widget.itemBuilder(
          context,
          widget.items[index],
          isSelected,
        );

        return GestureDetector(
          key: _keyForIndex(index),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_isSelectionMode) {
              _toggleSelection(index);
            } else {
              widget.onItemTap?.call(index);
            }
          },
          // All three are null outside selection mode so no long-press
          // recognizer is registered at all, leaving the gesture free for
          // whatever the item itself wants to do with it.
          onLongPressStart: _isSelectionMode
              ? (_) => _beginRangeDrag(index)
              : null,
          onLongPressMoveUpdate: _isSelectionMode
              ? (details) => _onDragUpdate(details.globalPosition)
              : null,
          onLongPressEnd: _isSelectionMode ? (_) => _onDragEnd() : null,
          // Always built, with no callbacks while inactive, so entering
          // selection mode never changes the tree's shape and remounts the
          // item (a thumbnail would reload its image).
          child: GestureDetector(
            // Touch only: a mouse hovers instead, and its hold must still
            // reach the tap recognizer above.
            supportedDevices: _pressDevices,
            // A pointer affordance: a screen reader's long press would mark
            // and clear in one moment, showing nothing.
            excludeFromSemantics: true,
            onLongPressStart: pressHover ? (_) => _pressStarted(index) : null,
            onLongPressMoveUpdate: pressHover
                ? (details) {
                    if (_pressCell != index) return;
                    _pressMovedTo(_indexAtPosition(details.globalPosition));
                  }
                : null,
            onLongPressEnd: pressHover
                ? (_) {
                    if (_pressCell == index) _pressEnded();
                  }
                : null,
            // Also called for a pointer cancelled after the press was
            // accepted, and for a long press that never started (a drag, a
            // tap), which holds no press and so ends none.
            onLongPressCancel: pressHover
                ? () {
                    if (_pressCell == index) _pressEnded();
                  }
                : null,
            child: item,
          ),
        );
      },
    );
  }
}
