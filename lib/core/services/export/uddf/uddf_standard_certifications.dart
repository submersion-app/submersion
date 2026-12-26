import 'package:xml/xml.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/uddf/uddf_certification_union.dart';
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';

/// Certifications in the standard UDDF place (issue #6150).
///
/// Other dive logs write them where the UDDF specification puts them, under
/// the `<education>` of the owner or a buddy, not in Submersion's private
/// `<applicationdata><submersion><certifications>`:
///
/// ```xml
/// <diver>
///   <owner>
///     <education>
///       <certification>
///         <level>Bronze</level>  <!-- or <specialty> -->
///         <certificatenumber>192837</certificatenumber>
///         <organization>VDST</organization>
///         <instructor>
///           <personal>
///             <firstname>Jane</firstname>
///             <lastname>Smith</lastname>
///           </personal>
///         </instructor>  <!-- or <link ref="..."/> to one -->
///         <issuedate><datetime>2005-06-26</datetime></issuedate>
///         <validdate><datetime>2007-02-28</datetime></validdate>
///       </certification>
///     </education>
///   </owner>
/// </diver>
/// ```
///
/// Agency and level stay as the file's text: the entity importer matches them
/// to a built-in or a custom agency (issue #690).
abstract final class UddfStandardCertifications {
  /// Every named card of the logbook owner, as the maps
  /// [UddfImportParsers.parseCertification] produces.
  static List<Map<String, dynamic>> ofOwner(XmlElement uddfElement) => [
    for (final diver in uddfElement.findElements('diver'))
      for (final owner in diver.findElements('owner'))
        ...ofPerson(owner, diver: diver),
  ];

  /// Every named card of [person], an `<owner>` or a `<buddy>` of [diver].
  static List<Map<String, dynamic>> ofPerson(
    XmlElement person, {
    required XmlElement diver,
  }) => [
    for (final education in person.findElements('education'))
      for (final certElement in education.findElements('certification'))
        ?_parseCard(certElement, diver),
  ];

  /// Reads the cards of [buddyElement], a `<buddy>` of [diver], into
  /// [buddy], the map [UddfImportParsers.parseFullBuddy] made of it.
  ///
  /// The specification lets a buddy hold `<certification>` directly as well
  /// as under `<education>`. Submersion writes one card directly, as a level
  /// and an agency that [buddy] already holds, so that one is left alone.
  static void addBuddyCards(
    Map<String, dynamic> buddy,
    XmlElement buddyElement, {
    required XmlElement diver,
  }) {
    final directElements = buddyElement.findElements('certification');
    if (directElements.isNotEmpty &&
        UddfImportParsers.writtenBySubmersion(buddyElement)) {
      return;
    }
    final direct = [
      for (final certElement in directElements) ?_parseCard(certElement, diver),
    ];
    final cards = unionCertificationCards(
      direct,
      ofPerson(buddyElement, diver: diver),
    );
    if (cards.isEmpty) return;
    buddy['certifications'] = cards;
    // The list now holds the direct card in full.
    if (direct.isNotEmpty) {
      buddy
        ..remove('certificationLevel')
        ..remove('certificationAgency');
    }
  }

  /// One card, or null when neither a level nor a specialty names it.
  static Map<String, dynamic>? _parseCard(
    XmlElement certElement,
    XmlElement diver,
  ) {
    final level = _text(certElement, 'level');
    final specialty = _text(certElement, 'specialty');
    final title = level ?? specialty;
    if (title == null) return null;

    return {
      'name': level != null && specialty != null
          ? '$level ($specialty)'
          : title,
      'level': title,
      // The importer reads a missing agency as PADI, which would credit the
      // card to an agency the file never named.
      'agency': _agency(certElement) ?? CertificationAgency.other,
      'cardNumber': _text(certElement, 'certificatenumber'),
      'instructorName': _instructorName(certElement, diver),
      'issueDate': _date(certElement, 'issuedate'),
      'expiryDate': _date(certElement, 'validdate'),
      'notes': '',
    };
  }

  /// The issuing agency as written. The specification defines
  /// `<organization>`, but its own examples spell it `<organisation>`;
  /// `<agency>` is Submersion's name for it.
  static String? _agency(XmlElement certElement) =>
      _text(certElement, 'organization') ??
      _text(certElement, 'organisation') ??
      _text(certElement, 'agency');

  /// The instructor named in the card, or the person its `<link>` points to.
  static String? _instructorName(XmlElement certElement, XmlElement diver) {
    final instructor = certElement.getElement('instructor');
    if (instructor != null) {
      final name = instructor.childElements.isEmpty
          ? _nonBlank(instructor.innerText)
          : _personName(instructor);
      if (name != null) return name;
    }

    final ref = certElement.getElement('link')?.getAttribute('ref');
    if (ref == null || ref.isEmpty) return null;
    return diver.descendantElements
        .where((e) => e.getAttribute('id') == ref)
        .map(_personName)
        .nonNulls
        .firstOrNull;
  }

  static String? _personName(XmlElement person) {
    final personal = person.getElement('personal');
    if (personal == null) return null;
    return _nonBlank(
      [
        for (final part in const ['firstname', 'middlename', 'lastname'])
          ?_text(personal, part),
      ].join(' '),
    );
  }

  static final _isoDate = RegExp(r'^(\d{4})-(\d{2})-(\d{2})');

  /// The calendar day of a date element, or null when it holds none.
  ///
  /// UDDF 3 nests a `<datetime>`; UDDF 2, which Diving Log has written, spells
  /// a date as `<year>`, `<month>` and `<day>`, inside a `<date>` or not. Any
  /// time zone is ignored: converting it could move the card to another day.
  static DateTime? _date(XmlElement certElement, String elementName) {
    final element = certElement.getElement(elementName);
    if (element == null) return null;

    final parts = element.getElement('date') ?? element;
    if (parts.getElement('year') != null) {
      return _calendarDay(
        _text(parts, 'year'),
        _text(parts, 'month'),
        _text(parts, 'day'),
      );
    }

    final text = _text(element, 'datetime') ?? parts.innerText.trim();
    final match = _isoDate.firstMatch(text);
    if (match == null) return null;
    return _calendarDay(match[1], match[2], match[3]);
  }

  /// Null for a day that does not exist, which [DateTime] would roll over
  /// into another one.
  static DateTime? _calendarDay(String? year, String? month, String? day) {
    final y = int.tryParse(year ?? '');
    final m = int.tryParse(month ?? '');
    final d = int.tryParse(day ?? '');
    if (y == null || m == null || d == null) return null;
    final date = DateTime(y, m, d);
    return date.month == m && date.day == d ? date : null;
  }

  static String? _text(XmlElement parent, String elementName) =>
      UddfImportParsers.getElementText(parent, elementName);

  static String? _nonBlank(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
