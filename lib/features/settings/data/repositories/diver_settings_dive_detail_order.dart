part of 'diver_settings_repository.dart';

/// Bringing a stored Dive Details order up to the one the page shows
/// (issue #5940).
extension DiverSettingsDiveDetailOrder on DiverSettingsRepository {
  /// The section list and order-customised columns of [columns], when the
  /// row [diverId] holds stores them differently but reads back as exactly
  /// [settings]' order and flag; otherwise none.
  ///
  /// A read resolves the order (see `resolveDiveDetailOrder`), and a save
  /// writes only what changed since that read, so without this the row
  /// would keep an untouched diver's old default for ever and a device
  /// still on an older build would never show the new order. Writing them
  /// only when the row resolves to the same thing makes this a restatement
  /// of what the row already means: it cannot undo a list or flag a peer
  /// changed since.
  Future<Map<String, Expression<Object>>> _diveDetailOrderCatchUp(
    String diverId,
    AppSettings settings,
    Map<String, Expression<Object>> columns,
  ) async {
    final row = await _rowFor(diverId);
    if (row == null) return const {};
    final json = DiveDetailSectionConfig.sectionsToJson(
      settings.diveDetailSections,
    );
    final flag = settings.diveDetailOrderCustomised;
    if (row.diveDetailSections == json &&
        row.diveDetailOrderCustomised == flag) {
      return const {};
    }
    final stored = DiverSettingsRepository._withResolvedOrder(
      await _withIncidentsShown(diverId, row, _mapRowToAppSettings(row)),
    );
    if (DiveDetailSectionConfig.sectionsToJson(stored.diveDetailSections) !=
            json ||
        stored.diveDetailOrderCustomised != flag) {
      return const {};
    }
    return {
      for (final name in const [
        'dive_detail_sections',
        'dive_detail_order_customised',
      ])
        name: columns[name]!,
    };
  }
}
