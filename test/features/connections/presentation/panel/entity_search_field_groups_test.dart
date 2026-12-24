import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/connections/domain/entities/connection_node.dart';
import 'package:submersion/features/connections/presentation/panel/entity_search_field.dart';
import 'package:submersion/features/connections/presentation/providers/connections_providers.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// Issue #5692: a translated name looks species up by id, past the search
/// that leaves groups out, so it has to leave them out as well.
void main() {
  testWidgets('a translated name asks for the species, never the group', (
    tester,
  ) async {
    final asked = <String>[];
    final base = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base,
          connectionsSearchProvider.overrideWith((ref, text) async => const []),
          connectionsNodesByWireProvider.overrideWith((ref, wires) async {
            asked.add(wires);
            return const <ConnectionNode>[];
          }),
          allSpeciesProvider.overrideWith(
            (ref) async => const [
              Species(
                id: 'sp_group_turtle',
                commonName: 'Turtle',
                category: SpeciesCategory.turtle,
                isBuiltIn: true,
                isGroup: true,
              ),
              Species(
                id: 'sp_green_sea_turtle',
                commonName: 'Green Sea Turtle',
                category: SpeciesCategory.turtle,
                isBuiltIn: true,
              ),
            ],
          ),
          diveTypesProvider.overrideWith((ref) async => const []),
        ].cast(),
        child: const MaterialApp(
          locale: Locale('de'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: EntitySearchField()),
          ),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('entity-search')),
      'schildkr',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(asked, ['species:sp_green_sea_turtle']);
  });
}
