import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_card_photo.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_extra_number_lines.dart';
import 'package:submersion/features/certification_agencies/presentation/certification_entry_display.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';

/// The back face of the certification card.
///
/// Shows the uploaded rear photo when the diver captured one, otherwise a
/// generated design carrying the instructor details.
class CertificationEcardBack extends StatelessWidget {
  /// The certification to display.
  final Certification certification;

  const CertificationEcardBack({super.key, required this.certification});

  @override
  Widget build(BuildContext context) {
    final photo = certification.photoBack;
    if (photo != null) {
      // A generated front no longer carries the extra credentials' numbers
      // (issue #5734), so a photographed back lists them in its strip. A
      // photographed front lists them already.
      return CertificationCardPhoto(
        bytes: photo,
        infoLines: certification.photoFront == null
            ? extraCardNumberLines(
                certification,
                context.l10n,
                context.certificationCatalog,
              )
            : const [],
        emphasizeFirstLine: false,
      );
    }
    return _buildGeneratedBack(context);
  }

  static List<List<T>> _pairs<T>(List<T> items) => [
    for (var i = 0; i < items.length; i += 2)
      items.sublist(i, i + 2 > items.length ? items.length : i + 2),
  ];

  Widget _numberCell(
    BuildContext context,
    ({String agency, String number}) extra,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        context.l10n.certifications_ecard_label_credentialCardNumber(
          context.certificationCatalog
              .agency(extra.agency)
              .localizedName(context.l10n),
        ),
        style: const TextStyle(
          color: Color(0xFF757575),
          fontSize: 10,
          fontWeight: FontWeight.w500,
          letterSpacing: 1.0,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      const SizedBox(height: 2),
      Text(
        extra.number,
        style: const TextStyle(
          color: Color(0xFF424242),
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ],
  );

  Widget _buildGeneratedBack(BuildContext context) {
    final compact = certification.additionalCardNumbers.isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(
          CertificationCardPhoto.borderRadius,
        ),
        color: const Color(0xFFE0E0E0),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.2),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Magnetic stripe, narrower when the extra credentials' numbers
          // need the room (issue #5734).
          SizedBox(height: compact ? 16 : 24),
          Container(height: compact ? 28 : 40, color: const Color(0xFF424242)),
          SizedBox(height: compact ? 10 : 16),
          // Card content
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Instructor and the extra numbers, shrunk to fit rather
                  // than cut off when a card lists many numbers.
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.topStart,
                        child: SizedBox(
                          width: constraints.maxWidth,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Instructor info
                              if (certification.instructorName != null &&
                                  certification.instructorName!.isNotEmpty) ...[
                                Text(
                                  context
                                      .l10n
                                      .certifications_ecard_label_instructor,
                                  style: const TextStyle(
                                    color: Color(0xFF757575),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: 1.0,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  certification.instructorName!,
                                  style: const TextStyle(
                                    color: Color(0xFF424242),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                              if (certification.instructorNumber != null &&
                                  certification
                                      .instructorNumber!
                                      .isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  '#${certification.instructorNumber}',
                                  style: const TextStyle(
                                    color: Color(0xFF757575),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              // The extra credentials' own numbers (issue #5734). The
                              // front has no room for them beside its own number, so
                              // they sit here, two to a row.
                              for (final pair in _pairs(
                                certification.additionalCardNumbers,
                              ))
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (final extra in pair)
                                        Expanded(
                                          child: _numberCell(context, extra),
                                        ),
                                      if (pair.length == 1)
                                        const Expanded(
                                          child: SizedBox.shrink(),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Certified by agency
                  Center(
                    child: Text(
                      context.l10n.certifications_ecard_label_certifiedBy(
                        context.certificationCatalog
                            .agency(certification.agency)
                            .localizedName(context.l10n),
                      ),
                      style: const TextStyle(
                        color: Color(0xFF757575),
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
