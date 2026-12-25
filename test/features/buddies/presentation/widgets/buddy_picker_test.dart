import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart'
    show BuddyWithDiveCount;
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_favorite_badge.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_picker.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../helpers/fake_buddy_list_notifier.dart';

final _now = DateTime(2024, 1, 1);

final _testRoles = [
  for (final (i, id) in DiveRole.builtInIds.indexed)
    DiveRole(
      id: id,
      name: id,
      isBuiltIn: true,
      sortOrder: i,
      createdAt: _now,
      updatedAt: _now,
    ),
];

final _testBuddies = [
  Buddy(id: '1', name: 'Alice Smith', createdAt: _now, updatedAt: _now),
  Buddy(
    id: '2',
    name: 'Bob Jones',
    certificationLevel: CertificationLevel.advancedOpenWater.name,
    createdAt: _now,
    updatedAt: _now,
  ),
  Buddy(id: '3', name: 'Charlie Brown', createdAt: _now, updatedAt: _now),
];

/// [_testBuddies] wrapped with a dive count of 0, matching what the picker
/// sheet's providers return (it sorts by dive count -- see issue #638).
final _testBuddiesWithCount = [
  for (final b in _testBuddies) BuddyWithDiveCount(buddy: b, diveCount: 0),
];

List<BuddyWithDiveCount> _withCount(Iterable<Buddy> buddies) => [
  for (final b in buddies) BuddyWithDiveCount(buddy: b, diveCount: 0),
];

Widget _buildPicker({
  List<BuddyWithRole> selectedBuddies = const [],
  ValueChanged<List<BuddyWithRole>>? onChanged,
  List<dynamic>? overrides,
}) {
  return ProviderScope(
    overrides: [
      allDiveRolesProvider.overrideWith((ref) async => _testRoles),
      ...?overrides?.cast(),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: BuddyPicker(
          selectedBuddies: selectedBuddies,
          onChanged: onChanged ?? (_) {},
        ),
      ),
    ),
  );
}

/// Opens the buddy selection bottom sheet via the add button.
Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.add));
  await tester.pumpAndSettle();
}

/// Sets a tall screen so that bottom sheets and role selectors fit without
/// overflow.
void _useTallScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(640, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('BuddyPicker - BuddySelectionSheet', () {
    testWidgets('opens sheet and shows all buddies', (tester) async {
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
            buddySearchWithDiveCountProvider.overrideWith((ref, q) async => []),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      expect(find.text('Alice Smith'), findsOneWidget);
      expect(find.text('Bob Jones'), findsOneWidget);
      expect(find.text('Charlie Brown'), findsOneWidget);
    });

    testWidgets('shows certification level as subtitle', (tester) async {
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Bob has Advanced Open Water certification
      expect(find.text('Advanced Open Water'), findsOneWidget);
    });

    testWidgets('a star shows on favourites only and sets nothing '
        '(issue #6081)', (tester) async {
      final notifier = FakeBuddyListNotifier();
      await tester.pumpWidget(
        _buildPicker(
          onChanged: (_) {},
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => [
                BuddyWithDiveCount(
                  buddy: _testBuddiesWithCount.first.buddy.copyWith(
                    isFavorite: true,
                  ),
                  diveCount: 0,
                ),
                ..._testBuddiesWithCount.skip(1),
              ],
            ),
            buddyListNotifierProvider.overrideWith((ref) => notifier),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(find.byIcon(Icons.star_border), findsNothing);

      // A tap there picks the buddy, as anywhere on the row.
      await tester.tap(find.byIcon(Icons.star));
      await tester.pumpAndSettle();
      expect(notifier.favoriteWrites, isEmpty);
      expect(
        find.text('Select Role for ${_testBuddiesWithCount.first.buddy.name}'),
        findsOneWidget,
      );
    });

    testWidgets('debounces search input by 300ms', (tester) async {
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
            buddySearchWithDiveCountProvider.overrideWith((ref, query) async {
              return _withCount(
                _testBuddies.where(
                  (b) => b.name.toLowerCase().contains(query.toLowerCase()),
                ),
              );
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Type in search field
      await tester.enterText(find.byType(TextField), 'Alice');
      await tester.pump();

      // Before debounce fires -- still showing all buddies
      expect(find.text('Bob Jones'), findsOneWidget);
      expect(find.text('Charlie Brown'), findsOneWidget);

      // Advance past the 300ms debounce
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Now filtered to Alice only
      expect(find.text('Alice Smith'), findsOneWidget);
      expect(find.text('Bob Jones'), findsNothing);
      expect(find.text('Charlie Brown'), findsNothing);
    });

    testWidgets('clear button resets search immediately', (tester) async {
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
            buddySearchWithDiveCountProvider.overrideWith((ref, query) async {
              return _withCount(
                _testBuddies.where(
                  (b) => b.name.toLowerCase().contains(query.toLowerCase()),
                ),
              );
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Search and wait for debounce
      await tester.enterText(find.byType(TextField), 'Alice');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Bob Jones'), findsNothing);

      // Tap clear button -- should reset instantly (no debounce)
      await tester.tap(find.byIcon(Icons.clear));
      await tester.pumpAndSettle();

      // All buddies visible again
      expect(find.text('Alice Smith'), findsOneWidget);
      expect(find.text('Bob Jones'), findsOneWidget);
      expect(find.text('Charlie Brown'), findsOneWidget);
    });

    testWidgets('empty query immediately clears debounced state', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
            buddySearchWithDiveCountProvider.overrideWith((ref, query) async {
              return _withCount(
                _testBuddies.where(
                  (b) => b.name.toLowerCase().contains(query.toLowerCase()),
                ),
              );
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Type something, wait for debounce, then clear via text
      await tester.enterText(find.byType(TextField), 'Al');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Now enter empty text (simulates user deleting all text)
      await tester.enterText(find.byType(TextField), '');
      await tester.pump(); // Single frame -- no debounce for empty

      // Should switch back to all buddies immediately
      await tester.pumpAndSettle();
      expect(find.text('Alice Smith'), findsOneWidget);
      expect(find.text('Bob Jones'), findsOneWidget);
    });

    testWidgets('shows selected state for pre-selected buddies', (
      tester,
    ) async {
      final selectedBuddy = BuddyWithRole(
        buddy: _testBuddies[0],
        roles: [DiveRole.builtInBuddy()],
      );

      await tester.pumpWidget(
        _buildPicker(
          selectedBuddies: [selectedBuddy],
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Alice should be selected (check icon + role chip)
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('tapping unselected buddy opens role selector', (tester) async {
      _useTallScreen(tester);
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Tap Alice to open role selector
      await tester.tap(find.text('Alice Smith'));
      await tester.pumpAndSettle();

      // Role selector should show all roles
      expect(find.text('Dive Guide'), findsOneWidget);
      expect(find.text('Instructor'), findsOneWidget);
      expect(find.text('Divemaster'), findsOneWidget);
    });

    testWidgets('selecting a role adds buddy to selection', (tester) async {
      _useTallScreen(tester);
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Tap Alice -> role selector
      await tester.tap(find.text('Alice Smith'));
      await tester.pumpAndSettle();

      // Tick "Instructor" and confirm the role sheet
      await tester.tap(find.text('Instructor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();

      // Alice should now be selected (check icon visible)
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('tapping selected buddy deselects them', (tester) async {
      _useTallScreen(tester);
      final selectedBuddy = BuddyWithRole(
        buddy: _testBuddies[0],
        roles: [DiveRole.builtInBuddy()],
      );

      await tester.pumpWidget(
        _buildPicker(
          selectedBuddies: [selectedBuddy],
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Alice is selected
      expect(find.byIcon(Icons.check), findsOneWidget);

      // Tap Alice in the sheet list (not the chip) to deselect
      final aliceInSheet = find.descendant(
        of: find.byType(ListTile),
        matching: find.text('Alice Smith'),
      );
      await tester.tap(aliceInSheet.first);
      await tester.pumpAndSettle();

      // Check icon should be gone
      expect(find.byIcon(Icons.check), findsNothing);
    });

    testWidgets('shows empty state when no buddies exist', (tester) async {
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => <BuddyWithDiveCount>[],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Should show empty state with people icon
      expect(find.byIcon(Icons.people_outline), findsWidgets);
    });

    testWidgets('shows search empty state when no results', (tester) async {
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
            buddySearchWithDiveCountProvider.overrideWith(
              (ref, query) async => <BuddyWithDiveCount>[],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Search for something with no results
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Should show search_off icon (empty search state)
      expect(find.byIcon(Icons.search_off), findsOneWidget);
    });

    testWidgets('shows loading spinner when provider is loading', (
      tester,
    ) async {
      final completer = Completer<List<BuddyWithDiveCount>>();
      addTearDown(() {
        if (!completer.isCompleted) completer.complete([]);
      });

      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) => completer.future,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      // Open sheet -- use pump() not pumpAndSettle() since provider never
      // completes
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('caches search results and shows LinearProgressIndicator '
        'during subsequent loading', (tester) async {
      var callCount = 0;
      final secondSearchCompleter = Completer<List<BuddyWithDiveCount>>();
      addTearDown(() {
        if (!secondSearchCompleter.isCompleted) {
          secondSearchCompleter.complete([]);
        }
      });

      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
            buddySearchWithDiveCountProvider.overrideWith((ref, query) {
              callCount++;
              if (callCount <= 1) {
                // First search completes immediately
                return Future.value(
                  _withCount(
                    _testBuddies.where(
                      (b) => b.name.toLowerCase().contains(query.toLowerCase()),
                    ),
                  ),
                );
              }
              // Second search hangs in loading
              return secondSearchCompleter.future;
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // First search -- completes immediately, caches results
      await tester.enterText(find.byType(TextField), 'Al');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Alice Smith'), findsOneWidget);

      // Second search -- provider returns loading
      await tester.enterText(find.byType(TextField), 'Alice');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(); // Rebuild with loading state

      // Cached results should still be visible
      expect(find.text('Alice Smith'), findsOneWidget);
      // LinearProgressIndicator should appear
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('done button returns selected buddies via onChanged', (
      tester,
    ) async {
      _useTallScreen(tester);
      List<BuddyWithRole>? result;

      await tester.pumpWidget(
        _buildPicker(
          onChanged: (buddies) => result = buddies,
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => _testBuddiesWithCount,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);

      // Select Alice with "Instructor" role
      await tester.tap(find.text('Alice Smith'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Instructor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();

      // Tap "Done" -- it's the TextButton in the sheet header. The sheet
      // also has a sort TextButton (issue #638), so disambiguate by
      // label rather than by type alone.
      final doneButton = find.descendant(
        of: find.byType(DraggableScrollableSheet),
        matching: find.widgetWithText(TextButton, 'Done'),
      );
      await tester.tap(doneButton);
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.length, equals(1));
      expect(result![0].buddy.name, equals('Alice Smith'));
      expect(result![0].primaryRole.id, equals(DiveRole.instructorId));
    });
  });

  group('BuddyPicker - sort menu (issues #638, #6026)', () {
    // Dive counts deliberately disagree with alphabetical order so the two
    // sorts are distinguishable: by count it reads Charlie, Bob, Alice.
    final rankedBuddies = [
      BuddyWithDiveCount(buddy: _testBuddies[0], diveCount: 1), // Alice
      BuddyWithDiveCount(buddy: _testBuddies[1], diveCount: 5), // Bob
      BuddyWithDiveCount(buddy: _testBuddies[2], diveCount: 9), // Charlie
    ];

    /// The buddy names as the sheet actually renders them, top to bottom.
    List<String> renderedNames(WidgetTester tester) => [
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
        (tile.title! as BuddyNameWithBadge).buddy.name,
    ];

    Future<void> pumpSheet(WidgetTester tester) async {
      _useTallScreen(tester);
      await tester.pumpWidget(
        _buildPicker(
          overrides: [
            allBuddiesWithDiveCountProvider.overrideWith(
              (ref) async => rankedBuddies,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await _openSheet(tester);
    }

    testWidgets('defaults to dive count, most dives first', (tester) async {
      await pumpSheet(tester);

      expect(renderedNames(tester), [
        'Charlie Brown',
        'Bob Jones',
        'Alice Smith',
      ]);
    });

    Future<void> pick(WidgetTester tester, String from, String to) async {
      await tester.tap(find.widgetWithText(TextButton, 'Sort: $from'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, to));
      await tester.pumpAndSettle();
    }

    testWidgets('picking name sorts A to Z, not Z to A', (tester) async {
      await pumpSheet(tester);

      await pick(tester, 'Dive Count', 'Name');

      expect(find.widgetWithText(TextButton, 'Sort: Name'), findsOneWidget);
      expect(renderedNames(tester), [
        'Alice Smith',
        'Bob Jones',
        'Charlie Brown',
      ]);
    });

    testWidgets('going back restores the dive count order', (tester) async {
      await pumpSheet(tester);

      await pick(tester, 'Dive Count', 'Name');
      await pick(tester, 'Name', 'Dive Count');

      expect(renderedNames(tester), [
        'Charlie Brown',
        'Bob Jones',
        'Alice Smith',
      ]);
    });
  });
}
