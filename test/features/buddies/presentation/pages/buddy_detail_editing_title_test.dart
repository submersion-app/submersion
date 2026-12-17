import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'buddy_detail_page_unlock_harness.dart';

/// While a buddy is being edited, the title names it with its name suffix,
/// as the page does when locked, so the diver can see which of two
/// namesakes they are changing (issue #5795).
void main() {
  final l = AppLocalizationsEn();

  testWidgets('the editing title carries the suffix', (tester) async {
    await pumpBuddyPage(
      tester,
      buddy: alex.copyWith(nameSuffix: 'Egypt'),
      openUnlocked: true,
    );

    expect(find.text(l.recordEdit_editingTitle('Alex (Egypt)')), findsWidgets);
    expect(find.text(l.recordEdit_editingTitle('Alex')), findsNothing);
  });
}
