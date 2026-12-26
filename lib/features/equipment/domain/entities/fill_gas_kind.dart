/// The gas a prepaid fill card pays for (issue #6093). It sorts the cards a
/// tank is offered and never stops the diver picking another. `.name` is
/// what the `fill_gas_kind` attribute stores.
enum FillGasKind {
  air,
  nitrox,
  trimix,
  any;

  /// The kind stored as [key]; [any] when unset, or written by a newer
  /// build this one does not know.
  static FillGasKind fromKey(String? key) => values.firstWhere(
    (kind) => kind.name == key,
    orElse: () => FillGasKind.any,
  );
}
