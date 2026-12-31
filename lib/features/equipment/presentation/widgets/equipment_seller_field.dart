import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/widgets/contact_suggestions.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The purchase record's Seller (issue #5140): a text field that suggests
/// the diver's buddies and dive centres as they type. Picking one links it
/// and shows it as a chip; anything typed and not picked stays a typed
/// name, so a stranger or a shop needs no contact. With [role] buyer, who
/// bought a Sold item instead (issue #6254).
class EquipmentSellerField extends ConsumerStatefulWidget {
  final GearSeller value;
  final ValueChanged<GearSeller> onChanged;
  final GearContactRole role;

  const EquipmentSellerField({
    super.key,
    required this.value,
    required this.onChanged,
    this.role = GearContactRole.seller,
  });

  @override
  ConsumerState<EquipmentSellerField> createState() =>
      _EquipmentSellerFieldState();
}

String _label(AppLocalizations l10n, GearContactRole role) => switch (role) {
  GearContactRole.seller => l10n.attrLabel_retailer,
  GearContactRole.buyer => l10n.attrLabel_buyer,
};

bool _isLinked(GearSeller v) => v.buddyId != null || v.centerId != null;

class _EquipmentSellerFieldState extends ConsumerState<EquipmentSellerField> {
  late final TextEditingController _text;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(
      text: _isLinked(widget.value) ? '' : widget.value.name,
    );
  }

  @override
  void didUpdateWidget(EquipmentSellerField old) {
    super.didUpdateWidget(old);
    // Back to typing after a chip was cleared, or a value set from outside
    // (a clone's prefill): show the value, not the text left behind. Typing
    // itself never lands here, as its value is the text, give or take the
    // outer spaces the field ignores.
    final value = widget.value;
    if (!_isLinked(value) &&
        (_isLinked(old.value) || value.name.trim() != _text.text.trim())) {
      _text.text = value.name;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<ContactSuggestion> _suggestions(
    String typed,
    List<Buddy> buddies,
    List<DiveCenter> centers,
  ) {
    if (typed.trim().isEmpty) return const [];
    return [
      ...suggestContacts(typed, buddies: buddies, centers: centers),
      ContactSuggestion(ContactKind.typed, typed.trim()),
    ];
  }

  void _pick(ContactSuggestion option) {
    if (option.kind == ContactKind.typed) return;
    widget.onChanged((
      buddyId: option.kind == ContactKind.buddy ? option.id : null,
      centerId: option.kind == ContactKind.center ? option.id : null,
      name: option.name,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final buddies = ref.watch(allBuddiesProvider).value ?? const <Buddy>[];
    final centers =
        ref.watch(allDiveCentersProvider).value ?? const <DiveCenter>[];
    final value = widget.value;
    if (_isLinked(value)) return _chip(context, value, buddies, centers);
    return LayoutBuilder(
      builder: (context, constraints) => RawAutocomplete<ContactSuggestion>(
        textEditingController: _text,
        focusNode: _focus,
        displayStringForOption: (o) => o.name,
        optionsBuilder: (typed) => _suggestions(typed.text, buddies, centers),
        onSelected: _pick,
        fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
            TextField(
              key: ValueKey('gear-edit-${widget.role.name}'),
              controller: controller,
              focusNode: focusNode,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: _label(context.l10n, widget.role),
              ),
              onChanged: (text) =>
                  widget.onChanged((buddyId: null, centerId: null, name: text)),
              // Enter keeps what was typed: submitting the list would link
              // its first suggestion, a buddy the diver never picked.
              onSubmitted: (_) => focusNode.unfocus(),
            ),
        optionsViewBuilder: (context, onSelected, options) =>
            ContactSuggestionList(
              width: constraints.maxWidth,
              options: options.toList(),
              onSelected: onSelected,
            ),
      ),
    );
  }

  Widget _chip(
    BuildContext context,
    GearSeller value,
    List<Buddy> buddies,
    List<DiveCenter> centers,
  ) {
    final l10n = context.l10n;
    final isBuddy = value.buddyId != null;
    // The current name when this profile can open the link; otherwise the
    // name stored with it.
    final name = isBuddy
        ? buddies
              .where((b) => b.id == value.buddyId)
              .firstOrNull
              ?.labelWithSuffix
        : centers.where((c) => c.id == value.centerId).firstOrNull?.name;
    return InputDecorator(
      decoration: InputDecoration(labelText: _label(l10n, widget.role)),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: InputChip(
          key: ValueKey('gear-edit-${widget.role.name}-chip'),
          avatar: Icon(
            contactIconFor(isBuddy ? ContactKind.buddy : ContactKind.center),
          ),
          label: Text(
            name ?? value.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          deleteButtonTooltipMessage: switch (widget.role) {
            GearContactRole.seller => l10n.equipment_seller_clear,
            GearContactRole.buyer => l10n.equipment_buyer_clear,
          },
          onDeleted: () =>
              widget.onChanged((buddyId: null, centerId: null, name: '')),
        ),
      ),
    );
  }
}
