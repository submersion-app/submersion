import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/contact_suggestions.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Where gear the diver does not own came from (issue #3326): a dive center,
/// a friend, a test event. Always plain text; the diver's buddies and dive
/// centers are only suggested, and picking one types its name.
class BorrowedFromField extends ConsumerStatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const BorrowedFromField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  @override
  ConsumerState<BorrowedFromField> createState() => _BorrowedFromFieldState();
}

class _BorrowedFromFieldState extends ConsumerState<BorrowedFromField> {
  late final _text = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void didUpdateWidget(BorrowedFromField old) {
    super.didUpdateWidget(old);
    // A value set from outside shows. Typing never lands here: its value is
    // the text, give or take the outer spaces the owner may drop.
    if (widget.value.trim() != _text.text.trim()) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final buddies = ref.watch(allBuddiesProvider).value ?? const <Buddy>[];
    final centers =
        ref.watch(allDiveCentersProvider).value ?? const <DiveCenter>[];
    return LayoutBuilder(
      builder: (context, constraints) => RawAutocomplete<ContactSuggestion>(
        textEditingController: _text,
        focusNode: _focus,
        displayStringForOption: (o) => o.name,
        // Above the field when the keyboard is right under it, as in the
        // sheet that adds gear from a dive.
        optionsViewOpenDirection: OptionsViewOpenDirection.mostSpace,
        optionsBuilder: (typed) =>
            suggestContacts(typed.text, buddies: buddies, centers: centers),
        onSelected: (option) => widget.onChanged(option.name),
        fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
            TextField(
              key: const ValueKey('gear-borrowed-from'),
              controller: controller,
              focusNode: focusNode,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: context.l10n.attrLabel_borrowed_from,
                prefixIcon: const Icon(Icons.storefront_outlined),
              ),
              onChanged: widget.onChanged,
              // Enter keeps what was typed rather than taking the first
              // suggestion, as the Seller field does.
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
}
