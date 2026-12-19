import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_row_label.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_avatar.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_list_tile.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The detailed equipment card lays out like the dive, site and buddy cards
/// (issue #5542): a semibold title, the type at the end of the name line and
/// any badge at the end of the line under it, with the same padding and gaps.
void main() {
  const plain = EquipmentItem(
    id: 'reg',
    name: 'Apeks XTX50',
    type: EquipmentType.regulator,
  );
  const retired = EquipmentItem(
    id: 'suit',
    name: 'Hollis drysuit',
    type: EquipmentType.drysuit,
    brand: 'Hollis',
    model: 'BTR2',
    status: EquipmentStatus.retired,
  );

  Future<void> pump(
    WidgetTester tester,
    EquipmentItem item, {
    bool isSelected = false,
    EquipmentRowLabel? label,
    double width = 400,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          equipmentRollupClockProvider.overrideWith((ref) async => const {}),
          equipmentComponentsIndexProvider.overrideWith(
            (ref) async => ComponentsIndex.empty,
          ),
          activeEquipmentProvider.overrideWith((ref) async => [item]),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: EquipmentListTile(
                item: item,
                label: label,
                isSelected: isSelected,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('styles the name like the dive and site card titles', (
    tester,
  ) async {
    await pump(tester, plain);
    expect(find.byType(ListTile), findsNothing);
    final context = tester.element(find.byType(EquipmentListTile));
    final titleMedium = Theme.of(context).textTheme.titleMedium!;
    final style = tester.widget<Text>(find.text('Apeks XTX50')).style!;
    expect(style.fontWeight, FontWeight.w600);
    expect(style.fontSize, titleMedium.fontSize);
  });

  testWidgets('spaces the avatar and name like the other cards', (
    tester,
  ) async {
    await pump(tester, plain);
    final card = tester.getRect(find.byType(Card));
    final avatar = tester.getRect(find.byType(EquipmentAvatar));
    final title = tester.getRect(find.text('Apeks XTX50'));
    expect(avatar.left - card.left, 12);
    expect(avatar.width, 40);
    expect(title.left - avatar.right, 12);
  });

  testWidgets('puts the type at the end of the name line', (tester) async {
    await pump(tester, plain);
    final title = tester.getRect(find.text('Apeks XTX50'));
    final type = tester.getRect(find.text('Regulator'));
    expect(type.left, greaterThan(title.right));
    expect(type.center.dy, inInclusiveRange(title.top, title.bottom));
  });

  testWidgets('puts a badge at the end of the line under the name', (
    tester,
  ) async {
    await pump(tester, retired);
    final detail = tester.getRect(find.text('Hollis BTR2'));
    final type = tester.getRect(find.text('Drysuit'));
    final badge = tester.getRect(find.text('Retired'));
    expect(badge.left, greaterThan(detail.right));
    expect(badge.center.dy, inInclusiveRange(detail.top, detail.bottom));
    expect(badge.top, greaterThanOrEqualTo(type.bottom));
  });

  testWidgets('reads as one node with every line in it', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, retired);
    expect(
      find.bySemanticsLabel(
        // Line by line: the name and its type, then the detail and badge.
        RegExp(
          'Hollis drysuit[\\s\\S]*Drysuit[\\s\\S]*Hollis BTR2'
          '[\\s\\S]*Retired',
        ),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('announces the open item as selected, as a site card does', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, retired, isSelected: true);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Hollis drysuit'))),
      isSemantics(isButton: true, isSelected: true, hasSelectedState: true),
    );
    semantics.dispose();
  });

  testWidgets('reads as a button, as the ListTile it replaced did', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, retired);
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Hollis drysuit'))),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
  });

  testWidgets('wraps a long detail so its tie-break still shows (#1549)', (
    tester,
  ) async {
    const detail =
        'Scubapro MK25 EVO \u00b7 S/N 4471924 \u00b7 Purchased 12 Mar 2023';
    await pump(
      tester,
      retired,
      width: 360,
      label: const EquipmentRowLabel(
        title: 'Hollis drysuit',
        subtitleParts: [
          'Scubapro MK25 EVO',
          'S/N 4471924',
          'Purchased 12 Mar 2023',
        ],
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(detail), matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
  });
}
