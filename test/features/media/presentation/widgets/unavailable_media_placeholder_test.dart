import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/widgets/unavailable_media_placeholder.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

Widget _wrap(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('renders message for notFound', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(kind: UnavailableKind.notFound),
        ),
      ),
    );
    expect(find.text('File not found'), findsOneWidget);
  });

  testWidgets('renders origin device label for fromOtherDevice', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(
            kind: UnavailableKind.fromOtherDevice,
            originDeviceLabel: "Eric's iPhone",
          ),
        ),
      ),
    );
    expect(find.textContaining("Eric's iPhone"), findsOneWidget);
  });

  testWidgets('renders fromOtherDevice without label', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(kind: UnavailableKind.fromOtherDevice),
        ),
      ),
    );
    expect(find.text('From another device'), findsOneWidget);
  });

  testWidgets('renders custom userMessage when provided', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(
            kind: UnavailableKind.unauthenticated,
            userMessage: 'Please sign in',
          ),
        ),
      ),
    );
    expect(find.text('Please sign in'), findsOneWidget);
  });

  testWidgets('renders signInRequired with default message', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(kind: UnavailableKind.signInRequired),
        ),
      ),
    );
    expect(find.text('Sign in to view'), findsOneWidget);
  });

  testWidgets('renders unauthenticated with default message', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(kind: UnavailableKind.unauthenticated),
        ),
      ),
    );
    expect(find.text('Sign in to view'), findsOneWidget);
  });

  testWidgets('renders networkError message', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(kind: UnavailableKind.networkError),
        ),
      ),
    );
    expect(find.text("Couldn't connect"), findsOneWidget);
  });

  // Issue #5815: only its thumbnail was to be kept, so nothing is missing.
  testWidgets('renders keptAsThumbnail as a photo not on this phone', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(kind: UnavailableKind.keptAsThumbnail),
        ),
      ),
    );
    expect(find.text('Not on this phone'), findsOneWidget);
    expect(find.byIcon(Icons.photo_size_select_small), findsOneWidget);
  });

  testWidgets('renders stillFetching as a retryable loading message', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(kind: UnavailableKind.stillFetching),
        ),
      ),
    );
    expect(find.text('Still loading. Tap to retry.'), findsOneWidget);
    expect(find.byIcon(Icons.hourglass_empty), findsOneWidget);
  });

  // The photo may be in the library, outside what the user allowed
  // (spec 6.3): not the same message as no access at all.
  testWidgets('renders a limited selection distinctly', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(
            kind: UnavailableKind.accessDenied,
            limitedAccess: true,
          ),
        ),
      ),
    );
    expect(find.text('Not in your allowed photos'), findsOneWidget);
    expect(find.byIcon(Icons.photo_library_outlined), findsOneWidget);
  });

  testWidgets('renders plain denied access as before', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(kind: UnavailableKind.accessDenied),
        ),
      ),
    );
    expect(find.text('No photo library access'), findsOneWidget);
  });

  // Relinking or a new grant puts this right, not a photo library setting.
  testWidgets('renders a file that refuses access as that', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const UnavailableMediaPlaceholder(
          data: UnavailableData(
            kind: UnavailableKind.accessDenied,
            deniedFile: true,
          ),
        ),
      ),
    );
    expect(find.text('No access to this file'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });
}
