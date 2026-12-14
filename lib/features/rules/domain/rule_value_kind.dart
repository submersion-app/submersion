/// The kind of value a "set field" action carries, which picks its input
/// control and how the value is shown in a change list.
enum RuleValueKind {
  text,
  number,
  enumName,

  /// Any combination of [enumName]-style names, stored as the column's own
  /// JSON array (dive weather conditions, issue #5578).
  enumSet,
  boolean,
  rating,
  entityRef,
}
