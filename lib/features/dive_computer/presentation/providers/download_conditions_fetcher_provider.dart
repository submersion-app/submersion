import 'package:submersion/features/dive_computer/data/services/download_conditions_fetcher.dart';
import 'package:submersion/features/settings/presentation/providers/settings_of_diver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';

/// How long one weather request of a download may take. Nobody watches this
/// run, so a stalled connection must end on its own.
const kDownloadConditionsTimeout = Duration(seconds: 30);

/// A [DownloadConditionsFetcher] over the app's providers. [read] must
/// outlive the wizard: the fetch goes on after the diver leaves it.
DownloadConditionsFetcher downloadConditionsFetcherFor(ProviderReader read) =>
    DownloadConditionsFetcher(
      isEnabledFor: (diverId) async {
        await read(settingsProvider.notifier).settingsLoaded;
        final settings = await settingsOfDiver(
          read,
          diverId,
          fallbackNote: 'not fetching the weather of its dives',
        );
        return settings?.autoAssignSiteOnDownload ?? false;
      },
      fill: (diveIds, operationId, isWanted) =>
          read(bulkConditionsServiceProvider).run(
            diveIds: diveIds,
            requestTimeout: kDownloadConditionsTimeout,
            operationId: operationId,
            isWanted: isWanted,
          ),
    );
