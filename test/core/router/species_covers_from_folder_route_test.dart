import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_cover_folder_page.dart';

/// Species covers from a folder (issue #5694) need a computer's folders. The
/// menu offers the page only there; a typed link elsewhere goes to the list.
void main() {
  const location = '/species/covers-from-folder';

  Future<({String? redirect, Widget page})> visit(
    WidgetTester tester, {
    String? folder,
  }) async {
    final container = ProviderContainer(
      overrides: [hasAnyDiversProvider.overrideWith((ref) async => true)],
    );
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox.shrink();
        },
      ),
    );
    final route =
        router.configuration.findMatch(Uri.parse(location)).last.route
            as GoRoute;
    final state = GoRouterState(
      router.configuration,
      uri: Uri.parse(location),
      matchedLocation: location,
      fullPath: location,
      pathParameters: const {},
      extra: folder,
      pageKey: const ValueKey(location),
    );
    return (
      redirect: await route.redirect?.call(context, state),
      page: route.builder!(context, state),
    );
  }

  testWidgets(
    'opens the review of the folder on a computer',
    (tester) async {
      final visited = await visit(tester, folder: 'my pictures');
      expect(visited.redirect, isNull);
      expect(
        visited.page,
        isA<SpeciesCoverFolderPage>().having(
          (page) => page.folder,
          'folder',
          'my pictures',
        ),
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'goes to the species list on a phone',
    (tester) async => expect((await visit(tester)).redirect, '/species'),
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
