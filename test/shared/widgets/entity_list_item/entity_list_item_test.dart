import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_style.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_stat.dart';
import 'package:submersion/shared/widgets/record_list_card.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';

/// A theme whose title roles use a different family from its body roles, as
/// the Console preset does, so a row that asks for the wrong role shows it.
ThemeData _splitTheme() {
  final base = ThemeData(extensions: const [FeatureAccentColors.light]);
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      titleMedium: t.titleMedium!.copyWith(fontFamily: 'TitleFace'),
      titleSmall: t.titleSmall!.copyWith(fontFamily: 'TitleFace'),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget item, {
  bool accents = true,
  double width = 390,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [accentListIconsProvider.overrideWithValue(accents)],
      child: MaterialApp(
        theme: _splitTheme(),
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 800),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(body: ListView(children: [item])),
        ),
      ),
    ),
  );
}

TextStyle _effective(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text)).text.style!;

ThemeData _theme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(EntityListItem)));

const _stats = [
  EntityListStat(icon: Icons.scuba_diving, text: '42 dives'),
  EntityListStat(icon: Icons.event, text: '3 Dec'),
  EntityListStat(icon: Icons.timer, text: '52 min'),
];

EntityListItem _item({
  ListViewMode mode = ListViewMode.detailed,
  String title = 'Blue Corner',
  bool isSelected = false,
  bool isChecked = false,
  bool isSelectionMode = false,
  bool showDivider = true,
  EntityListLeading? leading,
  List<EntityListStat> stats = const [],
  List<Widget> footer = const [],
  List<Widget> titleBadges = const [],
  Widget? trailing,
  Color? fill,
  String? semanticsLabel,
  VoidCallback? onTap,
  VoidCallback? onDoubleTap,
  VoidCallback? onLongPress,
}) => EntityListItem(
  featureId: 'buddies',
  title: title,
  mode: mode,
  isSelected: isSelected,
  isChecked: isChecked,
  isSelectionMode: isSelectionMode,
  showDivider: showDivider,
  leading: leading ?? const EntityListLeading(child: Text('AB')),
  subtitle: const Text('Palau'),
  stats: stats,
  footer: footer,
  titleBadges: titleBadges,
  trailing: trailing,
  fill: fill,
  semanticsLabel: semanticsLabel,
  onTap: onTap ?? () {},
  onDoubleTap: onDoubleTap,
  onLongPress: onLongPress,
);

Color? _rowFill(WidgetTester tester) => tester
    .widget<Material>(
      find.descendant(
        of: find.byType(EntityListItem),
        matching: find.byKey(EntityListItem.surfaceKey),
      ),
    )
    .color;

void main() {
  group('title', () {
    testWidgets('uses titleMedium w600 in detailed mode', (tester) async {
      await _pump(tester, _item());
      final style = _effective(tester, 'Blue Corner');
      final role = _theme(tester).textTheme.titleMedium!;
      expect(style.fontFamily, role.fontFamily);
      expect(style.fontSize, role.fontSize);
      expect(style.fontWeight, FontWeight.w600);
    });

    testWidgets('uses titleSmall w600 in compact mode', (tester) async {
      await _pump(tester, _item(mode: ListViewMode.compact));
      final style = _effective(tester, 'Blue Corner');
      final role = _theme(tester).textTheme.titleSmall!;
      expect(style.fontFamily, role.fontFamily);
      expect(style.fontSize, role.fontSize);
      expect(style.fontWeight, FontWeight.w600);
    });

    for (final mode in [ListViewMode.detailed, ListViewMode.compact]) {
      testWidgets('a long ${mode.name} title beside badges and trailing fits '
          'at 320 wide', (tester) async {
        await _pump(
          tester,
          _item(
            mode: mode,
            title: 'Ras Mohammed, Shark and Yolanda Reef via the Anemone City',
            titleBadges: const [
              Icon(Icons.star, size: 16),
              Icon(Icons.share, size: 16),
              Icon(Icons.public, size: 16),
            ],
            trailing: const Text('14 Nov 2026'),
          ),
          width: 320,
        );
        expect(tester.takeException(), isNull);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.textContaining('Ras Mohammed'),
        );
        // A detailed row wraps the whole name; a compact one ellipsizes.
        expect(paragraph.didExceedMaxLines, mode == ListViewMode.compact);
      });
    }
  });

  group('container', () {
    testWidgets('draws no Card and a 0.5 outlineVariant divider', (
      tester,
    ) async {
      await _pump(tester, _item());
      expect(find.byType(Card), findsNothing);
      final divider = tester.widget<DecoratedBox>(
        find.byKey(EntityListItem.dividerKey),
      );
      final border = (divider.decoration as BoxDecoration).border! as Border;
      expect(border.bottom.width, EntityListItemStyle.dividerThickness);
      expect(border.bottom.color, _theme(tester).colorScheme.outlineVariant);
    });

    testWidgets('showDivider false draws no divider', (tester) async {
      await _pump(tester, _item(showDivider: false));
      expect(find.byKey(EntityListItem.dividerKey), findsNothing);
    });

    testWidgets('pads detailed rows 16 by 12 and compact rows 16 by 8', (
      tester,
    ) async {
      await _pump(tester, _item());
      final detailed = tester.widget<Padding>(
        find.byKey(EntityListItem.contentPaddingKey),
      );
      expect(
        detailed.padding,
        const EdgeInsets.symmetric(
          horizontal: Spacing.s16,
          vertical: Spacing.s12,
        ),
      );
      await _pump(tester, _item(mode: ListViewMode.compact));
      final compact = tester.widget<Padding>(
        find.byKey(EntityListItem.contentPaddingKey),
      );
      expect(
        compact.padding,
        const EdgeInsets.symmetric(
          horizontal: Spacing.s16,
          vertical: Spacing.s8,
        ),
      );
    });
  });

  group('tint', () {
    testWidgets('a selected row is tinted with recordCardSelectionFill', (
      tester,
    ) async {
      await _pump(tester, _item(isSelected: true));
      expect(
        _rowFill(tester),
        recordCardSelectionFill(_theme(tester).colorScheme),
      );
    });

    testWidgets('a checked row in selection mode takes the same tint', (
      tester,
    ) async {
      await _pump(tester, _item(isChecked: true, isSelectionMode: true));
      expect(
        _rowFill(tester),
        recordCardSelectionFill(_theme(tester).colorScheme),
      );
    });

    testWidgets('a tinted row reads its text against the blended tint', (
      tester,
    ) async {
      await _pump(tester, _item(isSelected: true));
      final scheme = _theme(tester).colorScheme;
      final expected = RecordCardColors.forFill(
        scheme,
        Color.alphaBlend(recordCardSelectionFill(scheme), scheme.surface),
      );
      expect(_effective(tester, 'Blue Corner').color, expected.primaryText);
    });

    testWidgets('a selected row in selection mode is not tinted', (
      tester,
    ) async {
      await _pump(tester, _item(isSelected: true, isSelectionMode: true));
      expect(_rowFill(tester), Colors.transparent);
    });
  });

  group('chevron', () {
    testWidgets('shows outside selection mode', (tester) async {
      await _pump(tester, _item());
      expect(find.byType(RecordListChevron), findsOneWidget);
      expect(
        tester.widget<RecordListChevron>(find.byType(RecordListChevron)).size,
        RecordListChevron.detailedSize,
      );
    });

    testWidgets('is compact size in compact mode', (tester) async {
      await _pump(tester, _item(mode: ListViewMode.compact));
      expect(
        tester.widget<RecordListChevron>(find.byType(RecordListChevron)).size,
        RecordListChevron.compactSize,
      );
    });

    testWidgets('hides in selection mode, where a checkbox appears', (
      tester,
    ) async {
      await _pump(tester, _item(isSelectionMode: true));
      expect(find.byType(RecordListChevron), findsNothing);
      expect(find.byType(Checkbox), findsOneWidget);
    });
  });

  group('leading', () {
    testWidgets('a circle is 40 in detailed and 32 in compact', (tester) async {
      await _pump(tester, _item());
      expect(
        tester.getSize(find.byKey(EntityListLeading.boxKey)),
        const Size.square(EntityListItemStyle.detailedLeadingSize),
      );
      await _pump(tester, _item(mode: ListViewMode.compact));
      expect(
        tester.getSize(find.byKey(EntityListLeading.boxKey)),
        const Size.square(EntityListItemStyle.compactLeadingSize),
      );
    });

    testWidgets('a circle clips to a circle', (tester) async {
      await _pump(tester, _item());
      final box = tester.widget<Container>(
        find.byKey(EntityListLeading.boxKey),
      );
      expect((box.decoration! as BoxDecoration).shape, BoxShape.circle);
    });

    testWidgets('a rounded square clips with Radii.r8', (tester) async {
      await _pump(
        tester,
        _item(
          leading: const EntityListLeading(
            shape: EntityListLeadingShape.roundedSquare,
            child: Text('PADI'),
          ),
        ),
      );
      final box = tester.widget<Container>(
        find.byKey(EntityListLeading.boxKey),
      );
      final decoration = box.decoration! as BoxDecoration;
      expect(decoration.shape, BoxShape.rectangle);
      expect(decoration.borderRadius, BorderRadius.circular(Radii.r8));
    });
  });

  testWidgets('a leading badge sits on the lower end corner, unclipped', (
    tester,
  ) async {
    await _pump(
      tester,
      _item(
        leading: const EntityListLeading(
          badge: SizedBox(key: ValueKey('badge'), width: 12, height: 8),
          child: Text('AB'),
        ),
      ),
    );
    final box = tester.getRect(find.byKey(EntityListLeading.boxKey));
    final badge = tester.getRect(find.byKey(const ValueKey('badge')));
    expect(badge.right, greaterThan(box.right));
    expect(badge.bottom, greaterThan(box.bottom - 8));
  });

  group('stats', () {
    testWidgets('use the feature accent', (tester) async {
      await _pump(tester, _item(stats: _stats));
      expect(
        _effective(tester, '42 dives').color,
        FeatureAccentColors.light.of('buddies'),
      );
    });

    testWidgets('a muted stat takes the secondary colour', (tester) async {
      await _pump(
        tester,
        _item(stats: const [EntityListStat(text: '--', muted: true)]),
      );
      expect(
        _effective(tester, '--').color,
        _theme(tester).colorScheme.onSurfaceVariant,
      );
    });

    testWidgets('use primary when accents are off', (tester) async {
      await _pump(tester, _item(stats: _stats), accents: false);
      expect(
        _effective(tester, '42 dives').color,
        _theme(tester).colorScheme.primary,
      );
    });

    testWidgets('compact shows at most two stats and no footer', (
      tester,
    ) async {
      await _pump(
        tester,
        _item(
          mode: ListViewMode.compact,
          stats: _stats,
          footer: const [Text('wreck')],
        ),
      );
      expect(find.text('42 dives'), findsOneWidget);
      expect(find.text('3 Dec'), findsOneWidget);
      expect(find.text('52 min'), findsNothing);
      expect(find.text('wreck'), findsNothing);
    });

    testWidgets('detailed shows every stat and the footer', (tester) async {
      await _pump(tester, _item(stats: _stats, footer: const [Text('wreck')]));
      expect(find.text('52 min'), findsOneWidget);
      expect(find.text('wreck'), findsOneWidget);
    });

    testWidgets('compact at text scale 2.0 does not overflow', (tester) async {
      await _pump(
        tester,
        _item(mode: ListViewMode.compact, stats: _stats),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('semantics and gestures', () {
    testWidgets('one node: button, label, selected', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        _item(
          title: 'Anna Berg',
          isSelected: true,
          semanticsLabel: 'Anna Berg',
        ),
      );
      expect(
        tester.getSemantics(find.byType(EntityListItem)),
        matchesSemantics(
          isButton: true,
          label: 'Anna Berg\nPalau',
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('a title the label does not name is still read', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        _item(title: '24.3m', semanticsLabel: 'Dive 214, Blue Corner'),
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Dive 214, Blue Corner\n24\.3m')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('tap, double tap and long press reach their callbacks', (
      tester,
    ) async {
      final calls = <String>[];
      await _pump(
        tester,
        _item(
          onTap: () => calls.add('tap'),
          onDoubleTap: () => calls.add('double'),
          onLongPress: () => calls.add('long'),
        ),
      );
      await tester.tap(find.text('Blue Corner'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.longPress(find.text('Blue Corner'));
      await tester.pump(const Duration(milliseconds: 400));
      final center = tester.getCenter(find.text('Blue Corner'));
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(calls, ['tap', 'long', 'double']);
    });
  });

  group('fill', () {
    testWidgets('a dark fill gives white text', (tester) async {
      await _pump(tester, _item(fill: const Color(0xFF1A1A2E)));
      expect(_effective(tester, 'Blue Corner').color, Colors.white);
      expect(_rowFill(tester), const Color(0xFF1A1A2E));
    });

    testWidgets('a light fill gives black87 text', (tester) async {
      await _pump(tester, _item(fill: Colors.white));
      expect(_effective(tester, 'Blue Corner').color, Colors.black87);
    });
  });
}
