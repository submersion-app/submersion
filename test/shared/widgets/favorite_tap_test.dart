import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/favorite_tap.dart';

import '../../helpers/test_app.dart';

class _Heart extends StatefulWidget {
  const _Heart({required this.stored, required this.save});

  final bool stored;
  final Future<void> Function(bool) save;

  @override
  State<_Heart> createState() => _HeartState();
}

class _HeartState extends State<_Heart> with FavoriteTap {
  @override
  bool get storedFavorite => widget.stored;

  @override
  void didUpdateWidget(_Heart oldWidget) {
    super.didUpdateWidget(oldWidget);
    followStoredFavorite(oldWidget.stored);
  }

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Icon(shownFavorite(widget.stored) ? Icons.star : Icons.star_border),
    onPressed: () => tapFavorite(widget.save, _Heart),
  );
}

void main() {
  Widget host(bool stored, Future<void> Function(bool) save) => testApp(
    child: Scaffold(
      body: _Heart(stored: stored, save: save),
    ),
  );

  testWidgets('shows the tap until the stored value changes, then follows '
      'the store', (tester) async {
    await tester.pumpWidget(host(false, (_) async {}));
    await tester.tap(find.byIcon(Icons.star_border));
    await tester.pumpAndSettle();

    // The write landed; the store has not caught up yet.
    expect(find.byIcon(Icons.star), findsOneWidget);

    await tester.pumpWidget(host(true, (_) async {}));
    expect(find.byIcon(Icons.star), findsOneWidget);

    // A later change from elsewhere is followed.
    await tester.pumpWidget(host(false, (_) async {}));
    expect(find.byIcon(Icons.star_border), findsOneWidget);
  });

  testWidgets('a failed write shows the stored value and says so', (
    tester,
  ) async {
    await tester.pumpWidget(host(false, (_) async => throw StateError('x')));
    await tester.tap(find.byIcon(Icons.star_border));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.star_border), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
