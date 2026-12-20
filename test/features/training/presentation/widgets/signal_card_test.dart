import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/features/training/presentation/signal_strings.dart';
import 'package:submersion/features/training/presentation/widgets/signal_card.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A bundle whose every asset fails to load, as an unreadable illustration
/// would.
class _FailingBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) =>
      Future<ByteData>.error(FlutterError('no asset $key'));
}

void main() {
  testWidgets('an illustration that fails to load leaves a square in its '
      'place and the words in theirs', (tester) async {
    final entry = kSignalCatalogue.first;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: DefaultAssetBundle(
          bundle: _FailingBundle(),
          child: Center(
            child: SizedBox(width: 200, child: SignalCard(entry: entry)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final placeholder = find.descendant(
      of: find.byType(AspectRatio),
      matching: find.byType(ColoredBox),
    );
    expect(placeholder, findsOneWidget);
    final size = tester.getSize(placeholder);
    expect(size.width, 200);
    expect(size.height, 200);
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(signalText(en, entry).name), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
