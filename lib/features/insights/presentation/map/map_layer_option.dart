import 'package:submersion/core/providers/provider.dart';

/// One choice of an Insights map layer that a saved view keeps (issue
/// #6431): where the choice lives, what it starts as, and how it is written.
///
/// A layer lists its own (`InsightsMapLayer.savedOptions`), so a view needs
/// to know none of them by name.
class MapLayerOption<T> {
  const MapLayerOption({
    required this.key,
    required this.provider,
    required this.initial,
    required this.encode,
    required this.decode,
  });

  /// A choice among [values], written by name.
  static MapLayerOption<E> choice<E extends Enum>(
    String key,
    StateProvider<E> provider,
    List<E> values,
    E initial,
  ) => MapLayerOption(
    key: key,
    provider: provider,
    initial: initial,
    encode: (value) => value.name,
    decode: (json) => values.asNameMap()[json],
  );

  static MapLayerOption<bool> flag(
    String key,
    StateProvider<bool> provider, {
    required bool initial,
  }) => MapLayerOption(
    key: key,
    provider: provider,
    initial: initial,
    encode: (value) => value,
    decode: (json) => json is bool ? json : null,
  );

  /// Something the diver picked, by its id, or nothing.
  static MapLayerOption<String?> pick(
    String key,
    StateProvider<String?> provider,
  ) => MapLayerOption(
    key: key,
    provider: provider,
    initial: null,
    encode: (value) => value,
    decode: (json) => json is String ? json : null,
  );

  /// Names the option among its layer's, in stored views: never change one.
  final String key;
  final StateProvider<T> provider;

  /// What the option is until the diver changes it.
  final T initial;

  /// The value as JSON holds it.
  final Object? Function(T value) encode;

  /// The value JSON holds, or null when this build cannot read it.
  final T? Function(Object? json) decode;

  /// [value], one of this option's own, as JSON holds it. Unlike [encode],
  /// it can be called on an option whose type the caller does not know.
  Object? jsonOf(Object? value) => encode(value as T);

  Object? watch(Ref ref) => encode(ref.watch(provider));

  Object? get initialJson => encode(initial);

  /// [json] as this build would write it: what it cannot read is the
  /// option's own start.
  Object? normalize(Object? json) => encode(decode(json) ?? initial);

  void apply(WidgetRef ref, Object? json) =>
      ref.read(provider.notifier).state = decode(json) ?? initial;
}
