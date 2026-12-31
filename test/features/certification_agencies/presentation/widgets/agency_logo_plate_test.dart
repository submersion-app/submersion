import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_logo_plate.dart';

/// The plate holds its final size before the logo decodes, so the text
/// beside it never shifts when the logo arrives (issue #5349).
void main() {
  testWidgets('the plate is the same size before and after the logo '
      'decodes', (tester) async {
    imageCache
      ..clear()
      ..clearLiveImages();
    addTearDown(
      () => imageCache
        ..clear()
        ..clearLiveImages(),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              AgencyLogoPlate(
                agency: CertificationAgency.dan,
                fallback: SizedBox.shrink(),
              ),
              Expanded(child: Text('DAN')),
            ],
          ),
        ),
      ),
    );
    final before = tester.getRect(find.byType(AgencyLogoPlate));
    final nameBefore = tester.getTopLeft(find.text('DAN'));

    await tester.runAsync(() async {
      final element = find.byType(Image).evaluate().single;
      await precacheImage((element.widget as Image).image, element);
    });
    await tester.pump();

    expect(find.byType(RawImage), findsOneWidget);
    expect(tester.getRect(find.byType(AgencyLogoPlate)), before);
    expect(tester.getTopLeft(find.text('DAN')), nameBefore);
  });
}
