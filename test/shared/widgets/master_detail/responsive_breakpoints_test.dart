import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';

/// Counts how often its dependencies change.
class _Probe extends StatefulWidget {
  const _Probe({required this.onContext});

  final void Function(BuildContext context) onContext;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  int dependencyChanges = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    dependencyChanges++;
  }

  @override
  Widget build(BuildContext context) {
    widget.onContext(context);
    return const SizedBox();
  }
}

void main() {
  Future<BuildContext> pumpAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext captured;
    await tester.pumpWidget(
      MediaQuery.fromView(
        view: tester.view,
        child: _Probe(onContext: (context) => captured = context),
      ),
    );
    return captured;
  }

  group('isMasterDetailOnce (#5497)', () {
    testWidgets('reads the window as isMasterDetail does', (tester) async {
      var context = await pumpAt(tester, const Size(1400, 900));
      expect(ResponsiveBreakpoints.isMasterDetailOnce(context), isTrue);

      context = await pumpAt(tester, const Size(400, 900));
      expect(ResponsiveBreakpoints.isMasterDetailOnce(context), isFalse);
    });

    testWidgets('leaves the context with no dependency on the window, so '
        'the keyboard moving changes nothing for it', (tester) async {
      final context = await pumpAt(tester, const Size(400, 900));
      final probe = tester.state<_ProbeState>(find.byType(_Probe));
      final before = probe.dependencyChanges;

      ResponsiveBreakpoints.isMasterDetailOnce(context);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();

      expect(probe.dependencyChanges, before);
    });

    testWidgets('isMasterDetail, by contrast, follows the window', (
      tester,
    ) async {
      final context = await pumpAt(tester, const Size(400, 900));
      final probe = tester.state<_ProbeState>(find.byType(_Probe));
      final before = probe.dependencyChanges;

      ResponsiveBreakpoints.isMasterDetail(context);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();

      expect(probe.dependencyChanges, greaterThan(before));
    });

    testWidgets('with no MediaQuery above it, a window is not master-detail', (
      tester,
    ) async {
      late BuildContext captured;
      await tester.pumpWidget(
        _Probe(onContext: (context) => captured = context),
      );
      expect(ResponsiveBreakpoints.isMasterDetailOnce(captured), isFalse);
    });
  });
}
