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

  Future<void> select(ConverterCategory category) async {
    state = category;
    await ref
        .read(sharedPreferencesProvider)
        .setString(kUnitConverterCategoryPrefKey, category.id);
  }
}
