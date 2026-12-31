import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';

/// Where the converter remembers the category used last. Device-local on
/// purpose: it is a convenience, not a diver setting, so it is not synced.
const String kUnitConverterCategoryPrefKey = 'unit_converter_last_category';

/// The converter's selected category. Opens on the one used last on this
/// device, so a diver who checks psi at every fill lands on Pressure; the
/// first open is Pressure too.
final unitConverterCategoryProvider =
    NotifierProvider<UnitConverterCategoryNotifier, ConverterCategory>(
      UnitConverterCategoryNotifier.new,
    );

class UnitConverterCategoryNotifier extends Notifier<ConverterCategory> {
  @override
  ConverterCategory build() =>
      ConverterCategory.fromId(
        ref
            .watch(sharedPreferencesProvider)
            .getString(kUnitConverterCategoryPrefKey),
      ) ??
      ConverterCategory.pressure;

  /// Writes in tap order. A store that rewrites its whole file (Windows,
  /// Linux) could otherwise let an earlier write land last and reopen the
  /// converter on a category the diver had already left.
  Future<void> _writes = Future<void>.value();

  Future<void> select(ConverterCategory category) {
    state = category;
    final prefs = ref.read(sharedPreferencesProvider);
    final write = _writes.then(
      (_) => prefs.setString(kUnitConverterCategoryPrefKey, category.id),
    );
    // A failed write must not stall the ones queued behind it.
    _writes = write.then<void>((_) {}).catchError((Object _) {});
    return write.then<void>((_) {});
  }
}
