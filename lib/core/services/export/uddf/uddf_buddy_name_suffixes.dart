import 'package:xml/xml.dart';

import 'package:submersion/features/buddies/domain/entities/buddy.dart';

/// Buddy name suffixes in the UDDF full backup (issue #5795).
///
/// UDDF has no element for a label that tells same-named buddies apart, and
/// `<name>` must stay the person's real name, so the suffixes go in a private
/// block inside `<applicationdata><submersion>`:
///
/// ```xml
/// <buddynamesuffixes>
///   <buddynamesuffix buddyref="buddy_ID">Egypt</buddynamesuffix>
/// </buddynamesuffixes>
/// ```
///
/// The `buddyref` matches the `id` the `<buddy>` element carries. Only the
/// full backup writes the block; an export shared with other people does
/// not.
abstract final class UddfBuddyNameSuffixes {
  static const section = 'buddynamesuffixes';
  static const entry = 'buddynamesuffix';

  static String buddyRef(String buddyId) => 'buddy_$buddyId';

  /// Writes one entry per buddy with a non-blank suffix; nothing when none
  /// has one.
  static void write(XmlBuilder builder, Iterable<Buddy> buddies) {
    final named = [
      for (final b in buddies)
        if (Buddy.normalizeNameSuffix(b.nameSuffix) case final suffix?)
          (ref: buddyRef(b.id), suffix: suffix),
    ];
    if (named.isEmpty) return;
    builder.element(
      section,
      nest: () {
        for (final n in named) {
          builder.element(
            entry,
            attributes: {'buddyref': n.ref},
            nest: n.suffix,
          );
        }
      },
    );
  }

  /// The suffixes in [submersion]'s block, by `buddyref`; empty when the
  /// file has none.
  static Map<String, String> parse(XmlElement submersion) => {
    for (final section in submersion.findElements(section))
      for (final e in section.findElements(entry))
        ?e.getAttribute('buddyref'): ?Buddy.normalizeNameSuffix(e.innerText),
  };
}
