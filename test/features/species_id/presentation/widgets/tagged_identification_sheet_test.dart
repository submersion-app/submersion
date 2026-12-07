import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/tagged_identification_sheet.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../media/presentation/support/media_widget_harness.dart';
import '../../domain/identification_rules_fixtures.dart' show ruleId;
import '../species_id_fakes.dart';

/// The sheet a tagged animal's pill opens (issue #5165).
void main() {
  testWidgets('Species page closes the sheet and opens the page over what '
      'opened it', (tester) async {
    final item = testMediaItem(id: 'm1');
    final session = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [], people: const []),
    );
    addTearDown(session.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => TaggedIdentificationSheet(
                  item: item,
                  found: ruleId('a'),
                  name: 'Queen Parrotfish',
                  speciesId: 'sp_queen_parrotfish',
                  sitting: session,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        GoRoute(
          path: '/species/:id',
          builder: (_, state) => Text('page ${state.pathParameters['id']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          identificationCropProvider.overrideWith((ref, key) async => null),
          mediaIdentificationServiceProvider.overrideWithValue(
            RecordingIdentificationService(),
          ),
        ],
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Queen Parrotfish'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tagged_label_species_page')));
    await tester.pumpAndSettle();
    expect(find.text('page sp_queen_parrotfish'), findsOneWidget);
    expect(find.byType(TaggedIdentificationSheet), findsNothing);

    // Back returns to what opened the sheet, not to the sheet.
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(find.byType(TaggedIdentificationSheet), findsNothing);
  });

  testWidgets('on a video it says the species is tagged on the video', (
    tester,
  ) async {
    final item = testMediaItem(id: 'v1', mediaType: MediaType.video);
    final session = EditSession<PhotoRecord>(
      PhotoRecord(item: item, species: const [], people: const []),
    );
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          identificationCropProvider.overrideWith((ref, key) async => null),
        ],
        child: TaggedIdentificationSheet(
          item: item,
          found: ruleId('a'),
          name: 'Queen Parrotfish',
          sitting: session,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tagged on this video'), findsOneWidget);
    expect(find.text('Tagged on this photo'), findsNothing);
  });
}
