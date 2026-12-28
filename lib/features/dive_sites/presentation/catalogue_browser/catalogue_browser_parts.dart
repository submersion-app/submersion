import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/locale_number_symbols.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/scroll_when_short.dart';

/// Opens a record from a browse list. [ownSiteId] is the diver's site
/// that stands for it, when they have one.
typedef CatalogueRecordOpener =
    void Function(CatalogueBrowseRecord record, String? ownSiteId);

/// A line naming the section and how many records are listed.
class CatalogueCountLine extends StatelessWidget {
  const CatalogueCountLine({
    super.key,
    required this.section,
    required this.count,
  });

  final CatalogueSection section;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s8,
        Spacing.s16,
        Spacing.s4,
      ),
      child: Text(
        l10n.siteCatalogue_sectionCount(
          catalogueSectionLabel(l10n, section),
          localeNumberFormat().format(count),
        ),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A short message in place of a list. It scrolls where the room left
/// under a field and chips is shorter than its words: large text, or
/// words the diver typed that run to several lines.
class CatalogueBrowserMessage extends StatelessWidget {
  const CatalogueBrowserMessage(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => ScrollWhenShort(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s24),
        child: Text(text, textAlign: TextAlign.center),
      ),
    ),
  );
}

/// The least height a level of the browser is laid out in at the standard
/// text size: its field, its chips on two lines, and a couple of rows. All
/// of those grow with the diver's text size, and the height with them.
const double kCatalogueLevelMinHeight = 280;

/// A level of the browser (a field, and chips or a count line, over a
/// list) in a window that may be too short for it: a phone held sideways
/// with the keyboard up, or a window dragged very short.
///
/// With less than [kCatalogueLevelMinHeight], scaled to the diver's text
/// size, the level keeps that height and scrolls as a whole, so the list
/// under the field can still be reached. With more it fills the window and
/// only its list scrolls.
class CatalogueShortWindow extends StatelessWidget {
  const CatalogueShortWindow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxHeight;
      if (!room.isFinite) return child;
      // At three times the text size the field and chips alone are taller
      // than a phone held sideways.
      final least = MediaQuery.textScalerOf(
        context,
      ).scale(kCatalogueLevelMinHeight);
      final short = room < least;
      // One tree either way, so the level keeps its state (what was typed,
      // where its list was scrolled) when the keyboard comes and goes.
      return SingleChildScrollView(
        // The level's own list is the page's primary scrollable.
        primary: false,
        physics: short ? null : const NeverScrollableScrollPhysics(),
        child: SizedBox(height: short ? least : room, child: child),
      );
    },
  );
}
