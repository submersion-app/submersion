/// Which layout to use for list views.
enum ListViewMode {
  /// Full-size card with all details
  detailed,

  /// Two-line compact card
  compact,

  /// Single-row flat, divider-separated
  dense,

  /// Spreadsheet-style table with configurable columns
  table;

  /// The layout a list row draws for this mode: detailed stays detailed, and
  /// compact and a dense value stored by an older build draw the compact
  /// row, now that no list offers dense (#5542). Table never reaches a row.
  ListViewMode get rowMode => this == ListViewMode.detailed
      ? ListViewMode.detailed
      : ListViewMode.compact;

  /// Parse from stored string, defaulting to detailed.
  static ListViewMode fromName(String name) {
    return ListViewMode.values.firstWhere(
      (e) => e.name == name,
      orElse: () => ListViewMode.detailed,
    );
  }
}
