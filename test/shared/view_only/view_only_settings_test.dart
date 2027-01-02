import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/settings/presentation/widgets/set_up_device/set_up_device_card.dart';

import '../../helpers/view_only_app.dart';

/// Every settings page of a view-only browser, and the controls on it that
/// still answer (issue #4165): the choices this browser keeps for itself, or
/// only a choice of what the page shows. Every other setting is shown and
/// locked.
const _pages = <String, Set<String>>{
  // Visibility scale and Currencies open a page of their own.
  '/settings/section/units': {
    'Metric',
    'Depth',
    'Temperature',
    'Pressure',
    'Volume',
    'Weight',
    'Altitude',
    'Distance',
    'Gas consumption',
    'Visibility scale',
    'Coordinate format',
    'Currencies',
    'Time Format',
    'Date Format',
    'First day of week',
  },
  '/settings/section/notifications': {'help', 'Haptic feedback'},
  '/settings/data-quality': {},
  // The slider is the zoom of this device.
  '/settings/appearance': {'System default', 'Light', 'Dark', 'slider'},
  // Home is laid out per device, in no library.
  '/settings/appearance/home': {
    'Key numbers',
    'drag handle',
    'switch',
    'Reset to default',
    'Gear service',
    'Insurance',
    'No-fly timer',
    'Dive currency',
    'Certification currency',
    'Upcoming trip',
    'Active checklist',
    'Course progress',
    'Media uploads',
    'Backup age',
    'Sync status',
    'Data quality',
    'Flight dive window',
    'Documents',
    'Nearby devices',
    'Medical clearance',
  },
  '/settings/appearance/home/key-numbers': {
    'Dives',
    'Time under',
    'Last dive',
    'Avg RMV',
    'Species',
    'Next trip',
    'Deepest this year',
    'Avg depth',
  },
  // Which list the page shows.
  '/settings/appearance/navigation': {'Phone'},
  // Which list the page shows.
  '/settings/appearance/column-config': {'Dives', 'Table'},
  '/settings/appearance/dives': {},
  '/settings/appearance/sites': {},
  '/settings/appearance/buddies': {},
  '/settings/appearance/trips': {},
  '/settings/appearance/equipment': {},
  '/settings/appearance/dive-centers': {},
  '/settings/appearance/certifications': {},
  '/settings/appearance/courses': {},
  '/settings/currencies': {'Search by code or name'},
  '/settings/dive-detail-sections': {},
  '/settings/site-detail-sections': {},
  '/settings/equipment-detail-sections': {},
  '/settings/equipment-detail-sections/types': {},
  '/settings/safety/review': {'help'},
  '/settings/safety/decompression': {'help'},
  '/settings/safety/planner-defaults': {'help'},
  '/settings/safety/equipment-condition': {'help'},
  '/settings/visibility-scales': {},
  '/settings/equipment-default-view': {},
  // A row here opens a preset, to see what it holds.
  '/settings/chart-presets': {},
  '/settings/chart-presets/default': {},
  '/settings/metric-colors': {},
  '/settings/trimix-mixer': {},
};

void main() {
  testWidgets(
    'a settings page answers only for this browser',
    (tester) => withViewOnlyApp(tester, const Size(600, 6000), (app) async {
      final answering = <String, Set<String>>{};
      for (final page in _pages.keys) {
        await app.open(page);
        answering[page] = _answering(tester).toSet();
        expect(app.takeRefused(), isEmpty, reason: page);
      }
      expect(answering, _pages);
    }),
  );

  testWidgets(
    'a browser that is connected offers no more setting up',
    (tester) => withViewOnlyApp(tester, const Size(600, 6000), (app) async {
      for (final page in ['/settings', '/settings/section/data']) {
        await app.open(page);
        expect(find.byType(SetUpDeviceCard), findsNothing, reason: page);
      }
    }),
  );
}

/// The controls on screen that can be reached and used, by what they say. A
/// row that only opens another page is left out.
Iterable<String> _answering(WidgetTester tester) sync* {
  final controls = find.byWidgetPredicate(_isControl);
  for (final element in controls.hitTestable().evaluate()) {
    if (_isPartOfControl(element)) continue;
    final widget = element.widget;
    final says = switch (widget) {
      IconButton(:final tooltip) => tooltip ?? 'help',
      PopupMenuButton() => 'menu',
      Slider() => 'slider',
      Switch() => 'switch',
      ReorderableDragStartListener() => 'drag handle',
      _ => _label(element),
    };
    if (!_alwaysThere.contains(says)) {
      yield says;
    }
  }
}

/// The bar's update button, and the ways out of a page.
const _alwaysThere = {'Update now', 'Back', 'Back to settings'};

bool _isControl(Widget widget) => switch (widget) {
  SwitchListTile(:final onChanged) => onChanged != null,
  CheckboxListTile(:final onChanged) => onChanged != null,
  Switch(:final onChanged) => onChanged != null,
  Slider(:final onChanged) => onChanged != null,
  FilterChip(:final onSelected) => onSelected != null,
  DropdownButton(:final items) => items?.isNotEmpty ?? false,
  // Not read: its type depends on the button's.
  SegmentedButton() => true,
  TextField(:final enabled) => enabled ?? true,
  ReorderableDragStartListener(:final enabled) => enabled,
  ButtonStyleButton(:final enabled) => enabled,
  IconButton(:final onPressed) => onPressed != null,
  PopupMenuButton(:final enabled) => enabled,
  ListTile(:final onTap, :final trailing) =>
    onTap != null &&
        !(trailing is Icon && trailing.icon == Icons.chevron_right),
  _ => false,
};

/// Whether [element] is the inside of a control already counted, as the
/// switch of a [SwitchListTile] is.
bool _isPartOfControl(Element element) {
  var inside = false;
  element.visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    inside =
        _isControl(widget) && widget is! ListTile ||
        widget is SwitchListTile ||
        widget is CheckboxListTile;
    return !inside && widget is! Scaffold;
  });
  return inside;
}

String _label(Element element) {
  String? text;
  void visit(Element child) {
    final widget = child.widget;
    if (widget is Text) text ??= widget.data;
    if (text == null) child.visitChildren(visit);
  }

  element.visitChildren(visit);
  return text ?? '';
}
