import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/data/report_relay_client.dart';
import 'package:submersion/features/problem_report/presentation/providers/problem_report_providers.dart';

/// The wiring every other test replaces with fakes.
void main() {
  ProviderContainer container(Uri? relay) {
    final container = ProviderContainer(
      overrides: [reportRelayUriProvider.overrideWithValue(relay)],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the app ships with the address of the live relay', () {
    final shipped = ProviderContainer();
    addTearDown(shipped.dispose);

    expect(
      shipped.read(reportRelayUriProvider),
      Uri.parse('https://report.submersion.app'),
    );
  });

  test('a relay address gives a client and a store', () {
    final live = container(Uri.parse('https://relay.test'));

    expect(live.read(reportRelayClientProvider), isA<ReportRelayClient>());
    expect(live.read(problemReportStoreProvider), isA<ProblemReportStore>());
  });

  test('without a relay address nothing can be sent', () {
    expect(
      () => container(null).read(reportRelayClientProvider),
      throwsA(
        predicate((e) => '$e'.contains('The report relay has no address')),
      ),
    );
  });
}
