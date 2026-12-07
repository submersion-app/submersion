import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';

/// Counts how often its dependencies change.
class _Probe extends StatefulWidget {
  const _Probe({super.key});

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
  Widget build(BuildContext context) => const SizedBox();
}

/// Each route of the app with a redirect, and the full path it sits at.
List<(String, RouteBase)> _redirecting(List<RouteBase> routes, String base) {
  final found = <(String, RouteBase)>[];
  for (final route in routes) {
    var path = base;
    if (route is GoRoute) {
      path = route.path.startsWith('/')
          ? route.path
          : '${base == '/' ? '' : base}/${route.path}';
    }
    if (route.redirect != null) found.add((path, route));
    found.addAll(_redirecting(route.routes, path));
  }
  return found;
}

final _param = RegExp(r':(\w+)(\([^)]*\))?');

/// A route redirect runs in the Router's context. Whatever it makes that
/// context depend on, the Router parses its route again when it changes, and
/// go_router then takes the page pushed on top for one being left: its
/// `onExit` asks to discard an editor's changes, or the page is built anew.
/// The window changes each time the on-screen keyboard opens or closes, so no
/// redirect may depend on MediaQuery (#5497).
void main() {
  testWidgets('no route redirect makes the Router follow the window', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [hasAnyDiversProvider.overrideWith((ref) async => true)],
    );
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);
    final redirecting = _redirecting(router.configuration.routes, '/');
    expect(
      redirecting.map((r) => r.$1),
      contains('/settings/section/:sectionId'),
    );

    final offenders = <String>[];
    for (final (fullPath, route) in redirecting) {
      final key = UniqueKey();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: _Probe(key: key)),
        ),
      );
      final probe = tester.state<_ProbeState>(find.byKey(key));
      final before = probe.dependencyChanges;
      final parameters = {
        for (final m in _param.allMatches(fullPath)) m.group(1)!: 'x',
      };
      final location = fullPath.replaceAllMapped(_param, (_) => 'x');
      try {
        final result = route.redirect!(
          tester.element(find.byKey(key)),
          GoRouterState(
            router.configuration,
            uri: Uri.parse(location),
            matchedLocation: location,
            fullPath: fullPath,
            pathParameters: parameters,
            pageKey: ValueKey(location),
          ),
        );
        if (result is Future<String?>) result.ignore();
      } on Object {
        // A redirect that needs more than a bare state still shows whether
        // it read the window before it gave up.
      }

      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      tester.view.resetViewInsets();
      await tester.pump();

      if (probe.dependencyChanges != before) offenders.add(fullPath);
    }

    expect(offenders, isEmpty, reason: 'these redirects read MediaQuery');
  });
}
