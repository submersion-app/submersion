import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show
        RenderAbstractViewport,
        RenderShrinkWrappingViewport,
        RevealedOffset,
        ViewportOffset;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/gas_calculators/domain/blending/blender_gas_role.dart';
import 'package:submersion/features/gas_calculators/domain/blending/flush_fee.dart';
import 'package:submersion/features/gas_calculators/presentation/providers/gas_blender_providers.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_decimal_digits_formatter.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_formatting.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_responsive_field_row.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_section_title.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_volume_conversion.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';

/// The three fill-gas roles the blender draws from -- oxygen, helium and
/// topup -- one row each, in the diver's configured fill order.
///
/// Oxygen and helium are fixed at 100% purity; only the topup role's oxygen
/// fraction is editable (issue #42). Dragging a row by its handle changes
/// the fill sequence, not the roles themselves, so a price and a purge
/// volume both stay attached to their role's row wherever that row sits in
/// the list. The handle sits where up/down arrows used to (issue #5880), the
/// same handle the Dive types page reorders with; a screen reader moves a
/// row through the handle's move up/down actions instead.
class BlenderFillGasesCard extends ConsumerWidget {
  const BlenderFillGasesCard({
    super.key,
    required this.topupO2Controller,
    required this.priceControllers,
    required this.flushVolumeControllers,
  });

  /// The topup role's oxygen-percentage field.
  final TextEditingController topupO2Controller;

  /// Price per 100 litres for each role, indexed by [BlenderGasRole.index]
  /// -- not by fill order -- so a price stays put when the rows above it
  /// are reordered (Eric's PR #1359 review point 3: the price sits next to
  /// the gas it prices rather than in a separate card).
  final List<TextEditingController> priceControllers;

  /// Hose-purge volume for each role, indexed by [BlenderGasRole.index] --
  /// not by fill order -- same reordering guarantee as [priceControllers].
  /// Moved here from the Cost card (issue #42 follow-up) so the purge volume
  /// is entered once, next to the price it is billed at, rather than on a
  /// card the diver reopens every fill.
  final List<TextEditingController> flushVolumeControllers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(unitFormatterProvider);
    final order = ref.watch(blenderFillOrderProvider);

    return Card(
      child: Padding(
        // No bottom inset here: every row carries its own bottom gap, so
        // the last row's gap stands in for it.
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BlenderSectionTitle(context.l10n.gasCalculators_blender_fillGases),
            // A viewport that never scrolls, so the list's nearest scroll
            // view is the settings page itself: a row dragged toward the
            // screen edge scrolls the page and can reach a slot that is off
            // screen. A shrink-wrapped list view would scroll only itself,
            // and it has nothing to scroll.
            _PageRevealingViewport(
              slivers: [
                SliverReorderableList(
                  itemCount: order.length,
                  onReorderStart: AppHaptics.of(context).reorderLifted,
                  onReorderEnd: AppHaptics.of(context).reorderDropped,
                  // onReorderItem already adjusts newIndex for the removed
                  // row.
                  onReorderItem: (oldIndex, newIndex) =>
                      _move(ref, order, oldIndex, newIndex),
                  proxyDecorator: _liftedRow,
                  itemBuilder: (context, position) => Padding(
                    key: ValueKey(order[position]),
                    // The same gap on every row: a gap that depended on the
                    // row's position would change size as the row moved, so
                    // the rows would jump when a drag into or out of the
                    // first slot ended.
                    padding: const EdgeInsets.only(bottom: Spacing.s16),
                    child: KeyedSubtree(
                      key: _RowKey(order[position], priceControllers),
                      child: _roleRow(
                        context,
                        ref,
                        role: order[position],
                        position: position,
                        order: order,
                        units: units,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _roleRow(
    BuildContext context,
    WidgetRef ref, {
    required BlenderGasRole role,
    required int position,
    required List<BlenderGasRole> order,
    required UnitFormatter units,
  }) {
    final label = blenderGasRoleLabel(context, role);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.titleSmall),
            ),
            _FillGasDragHandle(
              role: role,
              index: position,
              label: label,
              moveUpLabel: context.l10n.gasCalculators_blender_moveGasUp(label),
              moveDownLabel: context.l10n.gasCalculators_blender_moveGasDown(
                label,
              ),
              onMoveUp: position == 0
                  ? null
                  : () => _move(ref, order, position, position - 1),
              onMoveDown: position == order.length - 1
                  ? null
                  : () => _move(ref, order, position, position + 1),
            ),
          ],
        ),
        const SizedBox(height: 4),
        // Oxygen and helium are fixed at 100% purity, so the fraction isn't
        // shown at all for those roles -- not even as read-only text (issue
        // #44 follow-up): a fixed value nobody can change is not information
        // a diver needs on this card. Only the topup role's mix is
        // configurable, so its row carries a third field. All three fields
        // sit side by side when there is room, and stack on a narrow screen
        // (issue #1876), the same for every role rather than singling
        // Topup's mix field out with its own fixed-width pairing.
        BlenderResponsiveFieldRow(
          fields: [
            if (role == BlenderGasRole.topup) _topupO2Field(context, ref),
            _priceField(context, ref, role, units),
            _flushVolumeField(context, ref, role, units),
          ],
        ),
      ],
    );
  }

  Widget _topupO2Field(BuildContext context, WidgetRef ref) {
    return ListenableBuilder(
      listenable: topupO2Controller,
      builder: (context, _) => TextField(
        key: const Key('blender-topup-o2'),
        controller: topupO2Controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          ...numberInputFormatters(),
          const BlenderDecimalDigitsFormatter(),
        ],
        decoration: InputDecoration(
          labelText: '${context.l10n.gasCalculators_blender_o2} (%)',
          errorText: invalidNumberText(
            context,
            topupO2Controller.text,
            allowNegative: false,
          ),
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (v) {
          final topup = ref.read(blenderTopupO2PercentProvider.notifier);
          topup.state = switch (readNumber(v, allowNegative: false)) {
            NumberValue(:final value) => value.clamp(0.0, 100.0),
            NumberBlank() => 0.0, // no oxygen in the topup, as before
            // Used to read as 0 % too; keep the fraction, the field says why.
            NumberInvalid() => topup.state,
          };
        },
        onEditingComplete: () => saveBlenderPreferences(ref),
        onSubmitted: (_) => saveBlenderPreferences(ref),
      ),
    );
  }

  Widget _priceField(
    BuildContext context,
    WidgetRef ref,
    BlenderGasRole role,
    UnitFormatter units,
  ) {
    final controller = priceControllers[role.index];
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TextField(
        key: Key('blender-gas-price-${role.name}'),
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          ...numberInputFormatters(),
          // 5 digits, not the 3-digit default: a metric price per 100 L
          // converts to roughly 28x itself per 100 cuft (issue #1876
          // Copilot review), so a perfectly ordinary 50/100L becomes
          // ~1416/100cuft -- 3 digits would make that unreadable.
          const BlenderDecimalDigitsFormatter(maxIntDigits: 5),
        ],
        decoration: InputDecoration(
          labelText: context.l10n.gasCalculators_blender_unitPrice(
            units.volumeSymbol,
          ),
          errorText: invalidNumberText(
            context,
            controller.text,
            allowNegative: false,
          ),
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => _onPriceChanged(ref),
        onEditingComplete: () => saveBlenderPreferences(ref),
        onSubmitted: (_) => saveBlenderPreferences(ref),
      ),
    );
  }

  /// Rebuilds the whole role-indexed price list from every row's controller.
  ///
  /// Blank text clears a role's price to null (no price set yet). Unreadable,
  /// non-blank text keeps whatever was stored before rather than silently
  /// discarding a price the diver already entered -- the field's `errorText`
  /// is what tells them the keystroke was rejected.
  void _onPriceChanged(WidgetRef ref) {
    final settings = ref.read(settingsProvider);
    final previous = ref.read(blenderGasPricesProvider);
    ref.read(blenderGasPricesProvider.notifier).state = [
      for (var i = 0; i < priceControllers.length; i++)
        _priceOrKeep(priceControllers[i].text, previous, i, settings),
    ];
  }

  double? _priceOrKeep(
    String text,
    List<double?> previous,
    int index,
    AppSettings settings,
  ) {
    return switch (readNumber(text, allowNegative: false)) {
      NumberValue(:final value) => displayToPricePer100Liters(value, settings),
      NumberBlank() => null,
      NumberInvalid() => index < previous.length ? previous[index] : null,
    };
  }

  Widget _flushVolumeField(
    BuildContext context,
    WidgetRef ref,
    BlenderGasRole role,
    UnitFormatter units,
  ) {
    final label = blenderGasRoleLabel(context, role);
    final controller = flushVolumeControllers[role.index];
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TextField(
        key: Key('blender-flush-fee-volume-${role.name}'),
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          ...numberInputFormatters(),
          const BlenderDecimalDigitsFormatter(),
        ],
        decoration: InputDecoration(
          labelText:
              '$label '
              '${context.l10n.gasCalculators_blender_flushFeeVolume} '
              '(${units.volumeSymbol})',
          errorText: invalidNumberText(
            context,
            controller.text,
            allowNegative: false,
          ),
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => _onFlushVolumeChanged(ref),
        onEditingComplete: () => saveBlenderPreferences(ref),
        onSubmitted: (_) => saveBlenderPreferences(ref),
      ),
    );
  }

  /// Rebuilds the whole role-indexed flush-volume list from every row's
  /// controller, mirroring [_onPriceChanged]: blank clears to zero (no purge
  /// volume set), unreadable non-blank text keeps whatever was stored before
  /// instead of silently zeroing a volume the diver already entered.
  void _onFlushVolumeChanged(WidgetRef ref) {
    final settings = ref.read(settingsProvider);
    final previous = ref.read(blenderFlushFeeGasesProvider);
    ref.read(blenderFlushFeeGasesProvider.notifier).state = [
      for (var i = 0; i < flushVolumeControllers.length; i++)
        FlushFeeGasSetting(
          volumeLiters: _flushVolumeOrKeep(
            flushVolumeControllers[i].text,
            previous,
            i,
            settings,
          ),
        ),
    ];
  }

  double _flushVolumeOrKeep(
    String text,
    List<FlushFeeGasSetting> previous,
    int index,
    AppSettings settings,
  ) {
    return switch (readNumber(text, allowNegative: false)) {
      NumberValue(:final value) => displayVolumeToLiters(value, settings),
      NumberBlank() => 0,
      NumberInvalid() =>
        index < previous.length ? previous[index].volumeLiters : 0,
    };
  }

  void _move(WidgetRef ref, List<BlenderGasRole> order, int from, int to) {
    final updated = List.of(order);
    final role = updated.removeAt(from);
    updated.insert(to, role);
    ref.read(blenderFillOrderProvider.notifier).state = updated;
    saveBlenderPreferences(ref);
  }
}

/// The offset of the fill gas list's viewport, which never scrolls.
final _fixedOffset = ViewportOffset.zero();

/// The fill gas list's viewport: it never scrolls, and it leaves revealing a
/// row to the page around it.
///
/// Focus traversal scrolls the page through [ScrollPosition.ensureVisible],
/// which asks the viewport nearest the focused widget how far to scroll. For
/// anything in a row that is this viewport, so it answers in page terms: a
/// handle tabbed to below the fold otherwise stayed off screen (found in
/// review).
class _PageRevealingViewport extends ShrinkWrappingViewport {
  _PageRevealingViewport({required super.slivers})
    : super(offset: _fixedOffset, clipBehavior: Clip.none);

  @override
  RenderShrinkWrappingViewport createRenderObject(BuildContext context) {
    return _RenderPageRevealingViewport(
      axisDirection: axisDirection,
      crossAxisDirection:
          crossAxisDirection ??
          Viewport.getDefaultCrossAxisDirection(context, axisDirection),
      offset: offset,
      paintOrder: paintOrder,
      clipBehavior: clipBehavior,
      scrollCacheExtent: scrollCacheExtent,
    );
  }
}

class _RenderPageRevealingViewport extends RenderShrinkWrappingViewport {
  _RenderPageRevealingViewport({
    super.axisDirection,
    required super.crossAxisDirection,
    required super.offset,
    super.paintOrder,
    super.clipBehavior,
    super.scrollCacheExtent,
  });

  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) {
    // This viewport never scrolls, so the only offset worth reporting is the
    // page's. Without a page around it, fall back to its own.
    final page = RenderAbstractViewport.maybeOf(parent);
    if (page == null) {
      return super.getOffsetToReveal(target, alignment, rect: rect, axis: axis);
    }
    return page.getOffsetToReveal(target, alignment, rect: rect, axis: axis);
  }
}

/// The lifted row while it is dragged: raised on a [Material], which its
/// text fields need wherever they are drawn.
Widget _liftedRow(Widget child, int index, Animation<double> animation) {
  return AnimatedBuilder(
    animation: animation,
    builder: (context, child) => Material(
      elevation: lerpDouble(0, 6, Curves.easeInOut.transform(animation.value))!,
      child: child,
    ),
    child: child,
  );
}

/// Keeps a fill gas row's state, and its handle's keyboard focus, as the row
/// moves: the list's own key for a row includes its position, so it changes
/// with every move. [owner] is the page's list of price controllers, so two
/// cards never share a key.
@immutable
class _RowKey extends GlobalObjectKey {
  const _RowKey(this.role, this.owner) : super(role);

  final BlenderGasRole role;
  final Object owner;

  @override
  bool operator ==(Object other) =>
      other is _RowKey && other.role == role && identical(other.owner, owner);

  @override
  int get hashCode => Object.hash(role, identityHashCode(owner));
}

/// The drag handle of one fill gas row, where its up/down arrows used to be
/// (issue #5880).
///
/// A pointer drags the row from here at once. The arrows were also reachable
/// without one, so the handle keeps that: Tab focuses it, with a visible
/// ring, and Alt+Up / Alt+Down move the row; a screen reader gets the same
/// moves as custom actions. Flutter web does not hand custom actions to the
/// browser, so the handle is also a button: a tap, a click, Enter or a
/// screen reader's press opens a menu of the same moves, and from the
/// keyboard the menu takes focus. Null [onMoveUp] or [onMoveDown] means the
/// row is already first or last.
class _FillGasDragHandle extends StatefulWidget {
  const _FillGasDragHandle({
    required this.role,
    required this.index,
    required this.label,
    required this.moveUpLabel,
    required this.moveDownLabel,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final BlenderGasRole role;
  final int index;
  final String label;
  final String moveUpLabel;
  final String moveDownLabel;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  State<_FillGasDragHandle> createState() => _FillGasDragHandleState();
}

class _FillGasDragHandleState extends State<_FillGasDragHandle> {
  var _focusHighlight = false;
  final _menu = MenuController();
  final _focusNode = FocusNode(debugLabel: 'fill gas drag handle');
  final _moveUpFocus = FocusNode(debugLabel: 'fill gas move up');
  final _moveDownFocus = FocusNode(debugLabel: 'fill gas move down');

  @override
  void dispose() {
    _focusNode.dispose();
    _moveUpFocus.dispose();
    _moveDownFocus.dispose();
    super.dispose();
  }

  void _toggleMenu() => _menu.isOpen ? _menu.close() : _menu.open();

  /// Enter or Space on the focused handle. A menu does not take focus when
  /// it opens, so Tab or an arrow key would carry focus on to the next field
  /// and leave the moves out of reach: the first move that applies takes it
  /// once the menu is built.
  void _toggleMenuFromKeyboard() {
    if (_menu.isOpen) {
      _menu.close();
      return;
    }
    _menu.open();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_menu.isOpen) return;
      (widget.onMoveUp != null ? _moveUpFocus : _moveDownFocus).requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final up = widget.onMoveUp;
    final down = widget.onMoveDown;
    return ReorderableDragStartListener(
      index: widget.index,
      child: MenuAnchor(
        controller: _menu,
        childFocusNode: _focusNode,
        menuChildren: [
          MenuItemButton(
            focusNode: _moveUpFocus,
            leadingIcon: const Icon(Icons.arrow_upward),
            onPressed: up,
            child: Text(widget.moveUpLabel),
          ),
          MenuItemButton(
            focusNode: _moveDownFocus,
            leadingIcon: const Icon(Icons.arrow_downward),
            onPressed: down,
            child: Text(widget.moveDownLabel),
          ),
        ],
        child: Semantics(
          key: Key('blender-gas-drag-${widget.role.name}'),
          container: true,
          button: true,
          label: widget.label,
          customSemanticsActions: {
            CustomSemanticsAction(label: widget.moveUpLabel): ?up,
            CustomSemanticsAction(label: widget.moveDownLabel): ?down,
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): ?up,
              const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true):
                  ?down,
            },
            child: FocusableActionDetector(
              focusNode: _focusNode,
              mouseCursor: SystemMouseCursors.grab,
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    _toggleMenuFromKeyboard();
                    return null;
                  },
                ),
              },
              onShowFocusHighlight: (show) =>
                  setState(() => _focusHighlight = show),
              // A tap opens the menu; a drag that moves past the touch slop
              // wins over it and drags the row instead.
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleMenu,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Radii.r8),
                    border: _focusHighlight
                        ? Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 2,
                          )
                        : null,
                  ),
                  child: const SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(Icons.drag_handle),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
