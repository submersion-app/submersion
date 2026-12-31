# Testing Guide

Submersion has unit, widget, integration and performance tests. See
[Coverage](#coverage) for what the coverage numbers measure and what they do
not ask for.

## Test Structure

```dart
test/
├── unit/                          # Unit tests
├── widget/                        # Widget tests
├── integration/                   # Integration tests
│   ├── dive_logging_integration_test.dart
│   └── trip_management_integration_test.dart
├── performance/                   # Performance tests
│   └── large_dataset_performance_test.dart
├── helpers/                       # Test utilities
│   └── test_database.dart
└── features/                      # Feature-specific tests
    ├── dive_log/
    ├── dive_sites/
    ├── equipment/
    ├── trips/
    ├── buddies/
    ├── certifications/
    └── settings/
```

## Running Tests

Local runs are limited by disk throughput rather than CPU. See
[Local Test Performance](local-test-performance.md) for the machine setup that
speeds them up by 1.3x to 2x, with the larger gains when several worktrees run
tests at once.

### All Tests

The quickest full run bundles the suite (see
[Shared Isolates in CI](#shared-isolates-in-ci)):

```bash
scripts/testing/run_all_tests.sh
```

It runs from the repository root wherever you start it, excludes performance
tests, and passes options to `flutter test`, such as
`scripts/testing/run_all_tests.sh --coverage`. The whole suite goes to one
`flutter test` call, so a coverage report covers all of it. It takes options
only: to run particular files, use `flutter test <paths>`. `TEST_CONCURRENCY=N`
sets the number of parallel test isolates (default: the core count, at most
16). If anything fails, it names the test files that failed, did not compile or
could not load, so one can be rerun on its own with `flutter test <path>`, and
exits non-zero. `RUN_ALL_TESTS=1 git push` runs the same script before pushing.

Measured on an 18-core Mac at `--concurrency=16` (issue #2512), the whole suite
took 10 min 11 s as separate files and 2 min 52 s as bundles of up to 40 test
files. Each run keeps its bundles in its own directory under `test/.bundles`,
so it leaves bundles made by another run alone. Under Git Bash on Windows, where
a command line is limited to 8,191 characters, the script rebuilds the bundles
with more files each until their paths fit. Without `python3` it runs the files
one by one, as plain `flutter test` does:

```bash
flutter test
```

### Specific Test Suite

```bash
# Unit tests only
flutter test test/features/

# Widget tests only
flutter test test/widget/

# Integration tests
flutter test test/integration/

# Performance tests
flutter test test/performance/
```text
### With Coverage

```bash
flutter test --coverage
genhtml coverage/lcov.info -o coverage/html
open coverage/html/index.html
```text
### Performance Tests

```bash
# Performance tests have extended timeouts
flutter test test/performance/ --reporter expanded
```text
## Unit Tests

### Repository Tests

Each repository has comprehensive tests:

**Dive Repository** (`dive_repository_test.dart`)

- CRUD operations for dives
- Query filtering and sorting
- Dive numbering logic
- Surface interval calculations

**Site Repository** (`site_repository_test.dart`)

- Site management
- GPS coordinate handling
- Dive count aggregation

**Equipment Repository** (`equipment_repository_test.dart`)

- Equipment CRUD operations
- Service tracking
- Status management

**Trip Repository** (`trip_repository_test.dart`)

- Trip creation and management
- Date range validation
- Dive associations

**Buddy Repository** (`buddy_repository_test.dart`)

- Buddy management
- Contact information handling

**Dive Center Repository** (`dive_center_repository_test.dart`)

- Dive center CRUD operations
- Location data management

**Certification Repository** (`certification_repository_test.dart`)

- Certification tracking
- Expiration date handling

### Example Unit Test

```dart
group('DiveRepository', () {
  late TestDatabase testDb;
  late DiveRepository diveRepo;

  setUp(() async {
    testDb = await TestDatabase.create();
    diveRepo = DiveRepository();
  });

  tearDown(() async {
    await testDb.dispose();
  });

  test('creates dive with correct number', () async {
    final dive = Dive(
      id: 'test-dive',
      dateTime: DateTime.now(),
      maxDepth: 18.5,
      duration: 45,
    );

    final created = await diveRepo.createDive(dive);

    expect(created.diveNumber, 1);
  });

  test('retrieves dives sorted by date', () async {
    await diveRepo.createDive(dive1);
    await diveRepo.createDive(dive2);

    final dives = await diveRepo.getAllDives();

    expect(dives.first.dateTime.isAfter(dives.last.dateTime), true);
  });
});
```dart
## Widget Tests

### UI Component Tests

**Settings Page** (`settings_page_test.dart`)

- Unit selection and conversion
- Theme switching
- Data management options

**Records Page** (`records_page_test.dart`)

- Deepest dive display
- Longest dive display
- Temperature extremes
- Provider mocking

**Trip Pages** (`trip_list_page_test.dart`, etc.)

- Trip list rendering
- Trip detail display
- Trip creation and editing forms
- Navigation flows

### Example Widget Test

```dart
testWidgets('displays dive statistics', (tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        diveStatisticsProvider.overrideWith(
          (ref) async => DiveStatistics(
            totalDives: 100,
            totalTime: Duration(hours: 75),
            maxDepth: 40.0,
          ),
        ),
      ],
      child: const MaterialApp(home: InsightsPage()),
    ),
  );

  await tester.pumpAndSettle();

  expect(find.text('100'), findsOneWidget);
  expect(find.text('75h'), findsOneWidget);
  expect(find.text('40.0m'), findsOneWidget);
});
```text
## Integration Tests

Integration tests verify complete user workflows:

### Dive Logging Workflow

Tests the complete process of logging a dive:

1. Create prerequisite data (sites, centers, buddies, equipment)
2. Log a dive with all associated data
3. Verify data relationships
4. Test updates and deletions
5. Verify cascading effects

**Key Scenarios:**

- Complete dive logging with all metadata
- Multiple dives at the same site
- Complex gas mixes and multiple tanks
- Update dive and verify changes
- Delete dive and verify cleanup

### Trip Management Workflow

Tests trip creation and dive associations:

1. Create trips with date ranges
2. Log multiple dives for a trip
3. Verify dive-trip relationships
4. Calculate trip statistics
5. Handle trip updates and deletions

**Key Scenarios:**

- Trip with 10+ dives across multiple sites
- Trip statistics aggregation
- Update trip while maintaining dive associations
- Delete trip and handle orphaned dives
- Multiple trips in chronological order

## Performance Tests

Performance tests ensure the app scales with large datasets.

### Performance Targets

| Operation | Target |
|-----------|--------|
| Create 1000 dives | <30s |
| Retrieve 1000 dives | <2s |
| Find specific dive | <100ms |
| Site dive counts | <500ms |
| Recent dives (50) | <200ms |
| Statistics calc | <1000ms |
| Pagination (50/page) | <200ms |
| Equipment queries | <500ms |
| Complex stats (1500 dives) | <2s |

### Test Scenarios

**1. Large Dataset Creation**

- Create 50 sites
- Create 1000 dives with varying attributes
- Measure creation time
- Measure retrieval time

**2. Query Performance**

- Search by dive number
- Site dive count aggregation
- Recent dives retrieval
- Statistics calculation

**3. Pagination Performance**

- Create 2000 dives
- Test paginated retrieval (50 items per page)
- Verify consistent performance across pages

**4. Equipment Usage Tracking**

- Create 20 equipment items
- Log 500 dives with equipment associations
- Measure equipment query performance

**5. Complex Statistics**

- Create 1500 dives with diverse attributes
- Calculate comprehensive statistics
- Test multiple aggregations simultaneously

**6. Concurrent Operations Stress Test**

- Perform multiple operations simultaneously
- Verify data integrity
- Measure total operation time

### Current Benchmarks

| Operation | Target | Actual | Status |
|-----------|--------|--------|--------|
| Create 1000 dives | <30s | ~25s | Pass |
| Retrieve 1000 dives | <2s | ~1.5s | Pass |
| Find specific dive | <100ms | ~50ms | Pass |
| Site dive counts | <500ms | ~300ms | Pass |
| Recent dives (50) | <200ms | ~100ms | Pass |
| Statistics calc | <1000ms | ~800ms | Pass |
| Pagination (50/page) | <200ms | ~150ms | Pass |
| Equipment queries | <500ms | ~350ms | Pass |
| Complex stats (1500 dives) | <2s | ~1.6s | Pass |

## Test Database Helper

Repository tests open an in-memory database through
`test/helpers/test_database.dart`:

```dart
AppDatabase createTestDatabase() {
  return AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
}
```

The `setup:` matters. The app registers its own SQL functions on every
connection it opens (`unicode_lower`, which folds case for every script where
SQLite's `LOWER()` folds ASCII only, issue #3032), and a test that builds its
own `NativeDatabase` must register them too, or any query that folds case
fails with `no such function: unicode_lower`. Pass `registerAppSqlFunctions`
from `lib/core/database/app_sql_functions.dart`, or call it first inside a
fixture's own `setup:` callback.

```text
### Usage

```dart
late TestDatabase testDb;
late DiveRepository diveRepo;

setUp(() async {
  testDb = await TestDatabase.create();
  diveRepo = DiveRepository();
});

tearDown(() async {
  await testDb.dispose();
});
```dart
Features:

- Creates an in-memory Drift database
- Automatically tears down after tests
- Provides isolated test environments
- No persistent data between test runs

## Mocking Providers

### Override Providers

```dart
testWidgets('shows dives', (tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        diveRepositoryProvider.overrideWithValue(MockDiveRepository()),
        divesProvider.overrideWith((ref) async => [testDive]),
      ],
      child: const MyApp(),
    ),
  );
});
```text
### Mock Repository

```dart
class MockDiveRepository extends Mock implements DiveRepository {
  @override
  Future<List<Dive>> getAllDives({String? diverId}) async {
    return [testDive1, testDive2];
  }
}
```

## Network, Time Limits and Fonts

Every test runs with the same limits, whether it runs on its own, in a
CI bundle, or through `flutter test` locally.

- **No network.** An HTTP or HTTPS request through `HttpClient` (which
  `package:http`, images and most plugins use), or a plain `Socket`, to any
  host but this machine fails with `A test reached the network: <URL>`. A TLS
  socket opened directly with `SecureSocket.connect` connects below the hook
  and is not covered; nothing in `lib/` opens one. The overrides live in
  `test/helpers/blocked_network.dart`, and `HttpOverrides.runZoned` still wins
  inside its zone. A refusal fails the test even when the code under test
  catches it: the harness records it and fails the test in a tear-down, naming
  the URL. A test that is refused on purpose calls `expectNetworkRefusals()`.
  A refusal caught outside any test (in a `setUpAll`, while a file declares
  its tests, or in work an earlier test left running) fails the next test.
- **Answering a public service.** When the code under test calls a service
  such as Nominatim, Open-Meteo, the OSM tile server or the PDF font host,
  declare it in `setUp`:

  ```dart
  setUp(() {
    // The code under test calls Open-Meteo; it answers as offline.
    serveFakeHost('api.open-meteo.com');
  });
  ```

  The harness's `HttpClient` then answers that host from memory
  (`test/helpers/fake_hosts.dart`): a 503 "offline" by default, which is what
  the code meets on a device without a network, or a given response such as
  `FakeResponse.json({...})`, or `FakeResponse.bytes(...)` for a body that is
  not text, such as a map tile. `fakeHostRequests` lists what was asked. The
  answer arrives inside a widget test's fake clock, and declarations last one
  test. `FakeResponse.redirect(location)` answers with a redirect: the
  harness's client follows redirects itself, as dart:io would, between fake
  hosts and loopback servers in either direction, and refuses a hop to any
  other host. Where the code takes a client, injecting one (`MockClient` from
  `package:http/testing.dart`) works too; `loadPdfRoboto()` loads real fonts
  for a PDF test that needs them.
- **A temp directory per process.** `Directory.systemTemp` is a new directory
  for each test process (`test/helpers/private_system_temp.dart`), deleted when
  its tests are done. Test files that run in parallel therefore never meet each
  other's files, including those the app writes under fixed names, such as the
  sync base exports. The files of a bundle share one, so a test still deletes
  what it creates.
- **A time limit per test.** A test fails after `testTimeLimit`
  (`test/helpers/test_timeouts.dart`, two minutes), set for plain tests in
  `dart_test.yaml` and for widget tests on the binding in
  `test/flutter_test_config.dart`. A test that is slow on purpose declares its
  own `timeout:` with a comment saying why. The `performance` and `real-data`
  tags, which run only on request, allow 30 minutes. That tag setting, like a
  file-level `@Timeout`, reaches plain tests only: `testWidgets` passes the
  binding's limit to each test explicitly, so a widget test that needs longer
  passes its own `timeout:` argument.
- **No font downloads.** Google Fonts runtime fetching is off for every test.
  The family name is still on each `TextStyle`; the font bytes never load.

## Time Zones

A test must pass in every time zone on every date. CI runs the whole suite
with `TZ=Australia/Sydney` rather than the runner's UTC (issue #3659), because
UTC's offset is zero all year and hides two common mistakes:

- **Building a dive time as a local `DateTime`.** Dive times are wall clocks
  flagged as UTC (`dives.dive_date_time`), so a test builds them with
  `DateTime.utc(...)`. A local `DateTime(2024, 2, 29, 10)` is 23:00 on
  28 February in UTC when run in Sydney, and a query that reads the month and
  day misses it.
- **Taking today's offset for another date.** `DateTime.now().timeZoneOffset`
  differs from the offset in force at a fixed date for half the year in any
  zone with DST. Take the offset at the date in question
  (`date.timeZoneOffset`) instead (#3656).

To reproduce a CI failure that names a time, run the file in the same zone:

```bash
TZ=Australia/Sydney flutter test <path>
```

The Timezone Tests job also replays a hand-maintained list of files in
`America/New_York` and `Australia/Adelaide`, a western zone and a half-hour
zone. Add a test to that list in `.github/workflows/ci.yaml` when its result
depends on the direction or size of the offset.

## Shared Isolates in CI

`flutter test` compiles and loads every test file as its own entrypoint. In CI
that made the cost of a run follow the number of test files, so the test job
runs bundles instead: generated entrypoints that import many test files and
call each one's `main()` inside a group named after the file
(`scripts/testing/bundle_tests.py`, issue #2500). A full local run with
`scripts/testing/run_all_tests.sh` (or `RUN_ALL_TESTS=1` on a push) uses bundles too, of
up to 40 files so they spread evenly over the local workers (issue #2512).

The pre-push hook's run of the affected test files stays unbundled below 100
files: a few dozen files finish no sooner in a bundle, since a bundle runs its
files one after another. From 100 files up the hook writes its selection to a
list file and runs the script with `TEST_FILES_FROM=<list>`, which bundles only
those files, in at least one bundle per worker (issue #4117). The gain depends
on the mix, since database and migration tests stay slow however they load. At
`-j 16`, an even sample of 522 files went from about 6 minutes to about 2, a real
424-file push from 293 to 268 seconds, and 86 files took the same either way,
but about 3 minutes in 40-file bundles, which is why the size follows the worker
count. `scripts/testing/run_all_tests.sh` raises the limit for plain tests from 2 to 5
minutes, because on a very busy machine a slow test can reach 2 minutes in a
bundle. The same variable works by hand, with the list named by an absolute path:

```bash
list="$(mktemp)"
printf '%s\n' test/a_test.dart test/b_test.dart > "$list"
TEST_FILES_FROM="$list" scripts/testing/run_all_tests.sh
```

### The rule: put back what you replace

The files in a bundle share process-wide state. A test that replaces a global
restores it, so the next file starts from the same place.

| You change | Put it back with |
|---|---|
| The path provider | `useFakePathProvider(fake)` from `test/helpers/fake_path_provider.dart`, in `setUp` or the test. It restores the previous provider when the test ends |
| Any other `*Platform.instance`, `HttpOverrides.global` or `IOOverrides.global` | Read the previous value into a variable, and assign that variable back in `tearDown` or `addTearDown` |
| `debugPrint`, `FlutterError.onError` or `debugDefaultTargetPlatformOverride` | Put the saved value (or `null` for the platform override) back before the test ends. flutter_test requires this in the body of a `testWidgets` |
| `QualityScanScheduler.enabled`, `SensorSummaryScheduler.enabled`, `debugCanShareFiles` or `GoogleFonts.config.allowRuntimeFetching` | `applyGlobalTestDefaults()` from `test/helpers/global_test_defaults.dart`, in `tearDown` |
| A mock handler on the path provider or share channel | `clearPathAndShareChannelMocks()` from `test/helpers/mock_channels.dart`, or `setMockMethodCallHandler(channel, null)`, in a `tearDown` or `tearDownAll` |
| `tester.view.physicalSize` or `tester.view.devicePixelRatio` | `addTearDown(tester.view.reset)`, which puts back both. `resetPhysicalSize` alone leaves a changed pixel ratio for the next file, which then lays out at the wrong width (issue #4436) |
| The share sheet | Assign your fake to `SharePlatform.instance` and restore it. The harness pins a forwarder, so the fake is looked up on every share |
| PDF fonts | `loadPdfRoboto()` in `setUpAll` and `unloadPdfRoboto()` in `tearDownAll`, from `test/helpers/pdf_roboto.dart` |

A restore belongs in a teardown, so that it runs when a test fails too. A
`tearDown` answers for the group it is declared in, and an `addTearDown` for the
test that registers it, so restoring in one group does not cover a replacement
in another. The foundation hooks above are the exception.

Two checks enforce the rule:

- `test/architecture/test_global_state_restored_test.dart` reads the source and
  fails on an assignment that nothing in its scope restores. It names the file
  and line, and it runs locally like any other test.
- In CI and in a bundled full local run, each generated bundle records the
  process-wide state before a file's tests
  (`test/helpers/global_state_snapshot.dart`) and fails that file's group
  if anything is left changed afterwards, whatever shape the code took.

The bundle also checks each file's `main()`, which runs while the bundle is
declared, before any test. Each file is declared from the harness defaults. A
file that throws while declaring fails in a test named `declares its tests`,
and one that leaves a global changed fails in `declares its tests without
changing global state`. The other files in the bundle still run.

A shared isolate exposes four more things:

- Code in the body of `main()` or `group()` runs while the file is declared,
  before any test. By then an earlier file has set up the test binding. Build
  anything that touches the network or a platform channel inside `setUp` or the
  test, or make it `late final`.
- A warm isolate is faster than a cold one. An assertion that two timestamps
  differ needs the difference built in, not left to the clock.
- Work a test starts and does not await keeps running after the test ends,
  into the next test's database. Wait for it before the test returns: for a
  sync, until `SyncCoordinator.busy` is false. `SyncCoordinator.reset()` in
  `tearDown` only stops a leftover turn from counting toward `busy`; the turn
  itself runs on (issue #4900).
- The theme presets are built once per isolate, by the first test that reads
  them, and building them starts google_fonts loads. A `testWidgets` body that
  is first strands those loads on its fake clock, and they never complete, so
  never wait on `GoogleFonts.pendingFonts()` directly: use `settleGoogleFonts()`
  from `test/helpers/google_fonts_settle.dart`, which bounds the wait. A
  stranded load costs time only in a bundle where a later file waits with
  `settleGoogleFonts()`: that file then sits out the whole limit. Today the
  only files that wait are the theme tests under `test/core/theme/`, so a
  widget test elsewhere under `test/core/` that reads the registry, directly
  or through a widget such as `StartupPage`, calls
  `setUpAll(warmUpThemePresets)` from `test/helpers/theme_presets_warm_up.dart`
  to build the presets outside the fake clock. A new file that waits on the
  loads makes the same true of the files ahead of it in its bundle.

### Reproducing a CI failure locally

```bash
# The bundle that runs a given test file:
flutter test $(python3 scripts/testing/bundle_tests.py --containing test/path/to/my_test.dart)

# A whole CI shard. The shard count is TOTAL_SHARDS in .github/workflows/ci.yaml:
flutter test --exclude-tags performance $(python3 scripts/testing/bundle_tests.py --shard 2 --total-shards 6)

# Exactly these files, in this order, in one isolate:
flutter test $(python3 scripts/testing/bundle_tests.py --files test/a_test.dart test/b_test.dart)
```

A failure names the file it came from: every test in a bundle sits in a group
named after its file's path. To find the earlier file a failing test depends
on, take the files imported before it in the bundle and halve the list with
`--files` until one is left.

### Files that run as their own entrypoint

A file is left out of the bundles when it has a library-level `@Tags`,
`@TestOn`, `@Timeout`, `@Skip`, `@Retry` or `@OnPlatform` annotation (the test
runner reads those from an entrypoint only), calls `matchesGoldenFile`, or has
a `main` that is `async` or takes parameters.

The comment `// test-bundle: run-alone <reason>`, on a line of its own, does the
same for any file. It is there to unblock main while a conflict is fixed, not
to leave one in place.

## Pre-push Hook and Inherited Failures

The pre-push hook (`hooks/pre-push`) runs a ranked selection of the tests your
push affects, chosen by what imports the changed files. Repo-wide guards read
a whole tree from disk instead of importing it, so no import can show that a
new file breaks one (issue #2611). The hook runs them by the trees they read:

- everything in `test/architecture/` runs when the push changes any file
  under `lib/`;
- a guard elsewhere declares the path prefixes it reads with a comment line,
  such as `// pre-push: scans lib/` or `// pre-push: scans lib/l10n/arb/`
  (several prefixes are separated by spaces), and runs when the push changes
  a file under one of them. The widget adoption guards in
  `test/shared/widgets/` scan `lib/`; every test that reads the ARB files
  scans `lib/l10n/arb/`, so it runs for an ARB edit and not for other
  changes.

Mark a new test that reads source files from disk the same way, or put a
guard that scans all of `lib/` in `test/architecture/`. CI still runs the full suite on every pull request that
changes code; a docs-only or CI-only change skips it unless `[full-ci]` is in
the title or a commit message.

### The time budget

The selection has no natural ceiling: after a merge from `main`, or a change
to a file that hundreds of tests import, it has run for over an hour. The hook
therefore estimates the bundled run from the number of selected files, the
per-file cost and the concurrency, and caps it at `TEST_BUDGET` seconds
(default 600). The estimate is a rough guide, since the same push can take twice
as long on a busy machine. Over the budget it drops whole tiers from the lowest
signal up, the hub sample, the generated-l10n sample, the tests importing two or
more changed files, then the same-area importers, until the estimate fits, and
prints what it dropped. Changed tests, mirrored tests and the repo-wide guards
always run. When the selection is at least half of the suite and the whole
suite fits the budget, the whole suite runs instead, since bundled it costs
about the same and covers everything (issue #4117).

| Variable | Effect |
|---|---|
| `TEST_BUDGET=N` | cap the local run at about N seconds; `0` turns the cap off |
| `TEST_FILE_SECONDS=X` | the bundled cost of one test file in CPU-seconds that the estimate uses |
| `RUN_ALL_AFFECTED=1` | run every importer, ignoring the ranking and the budget |
| `TEST_BUNDLE_MIN=N` | bundle a selection of at least N files (default 100) |
| `RUN_ALL_TESTS_ARG_LIMIT=N` | the longest path list one `flutter test` call may carry, in characters (default 8000) |
| `DRY_RUN=1` | print the selection and the budget decision without running anything |
| `SKIP_TESTS=1` | skip the local test run; format, analyze and the l10n check still run |

`DRY_RUN=1 git push` is the way to see what a push would run before it runs
it. After a merge from `main` the push range includes everything the merge
brought in, so the budget is what keeps that push short; `SKIP_TESTS=1` is
still there when the trimmed selection is not worth waiting for.

A pull request's CI tests the merge of the branch into `main`, so a failure on
`main` turns every open pull request red too. When a required job fails on a
pull request, `CI Success` compares each failed job with the same job in
`main`'s CI/CD run (`scripts/testing/report_inherited_failures.py`) and annotates it:

| Annotation | Meaning |
|---|---|
| Also failing on main (warning) | `main` fails the same job. The failure is probably inherited; the annotation links `main`'s run |
| Not failing on main (notice) | `main` passes that job, so the failure is new on this pull request |
| No result on main (notice) | `main` skipped, cancelled or never ran that job, so there is nothing to compare |

The baseline is `main`'s run at the commit the merge was built on, or else
the newest runs that actually ran the failed jobs (a docs-only commit skips
them). The pull request stays red either way. Test shards are compared as one
job, since a branch that changes the test files moves them between shards. A
failing shard can still hide a second failure your branch added on top of
`main`'s, so read the log before assuming the failure is not yours.
Re-running the old job does not pick up a fix on `main`; push a commit or
merge `main` instead.

## Best Practices

1. **Isolation** - Each test is independent and doesn't rely on other tests
2. **Cleanup** - Always dispose of resources in tearDown
3. **Naming** - Use descriptive test names that explain what is being tested
4. **Performance** - Keep tests fast (<1s for unit tests, <5s for integration tests)
5. **Documentation** - Complex tests include comments explaining the scenario
6. **Assertions** - Each test has clear, specific assertions

## Troubleshooting

### Tests Fail Randomly

- Ensure proper async/await usage
- Check for race conditions
- Verify test database cleanup

### Performance Tests Timeout

- Increase timeout in test configuration
- Run on more powerful hardware
- Check for memory leaks

### Import Errors

- Run `flutter pub get`
- Verify all dependencies are installed
- Check pubspec.yaml

## Contributing Tests

When adding new features:

1. Write unit tests for new repositories/services
2. Add widget tests for new UI components
3. Update integration tests if workflow changes
4. Run performance tests if data model changes
5. Update this documentation

## Coverage

Codecov reports two numbers on every PR:

| Status | Target | Measures |
|---|---|---|
| `codecov/patch` | 80% | The lines the PR adds or changes |
| `codecov/project` | 70%, within 5 points | All of `lib/`, plus the Python scripts the Script Tests job covers |

Codecov builds both from seven uploads: one per test shard for `lib/`, and one
from the Script Tests job for the scripts in its `guards` list
(`coverage/scripts.xml`, flag `scripts`). Neither status blocks a merge: only
`CI Success` is required. They are there to show when new logic went untested.

### What counts

Before each test shard uploads its report, CI removes the lines of trivial
members (`scripts/testing/filter_trivial_coverage.py`):

- `copyWith`, when its body only copies fields into a constructor
  (`name: name ?? this.name`, `name: this.name`);
- Equatable `props`;
- `operator ==`, `hashCode` and `toString`, when the body is one plain
  expression (`=> Object.hash(a, b)`, or a single `return`, optionally after
  `if (identical(this, other)) return true;`).

A `copyWith` with any other logic, such as a clear flag or a computed value,
still counts. So does an `==`, `hashCode` or `toString` with a condition, a
loop, a local variable or a closure, and so do `toJson` and `fromJson`.
Generated files and `lib/l10n/` are not counted at all.

Test behaviour, not lines. A test that only checks that a field copies, or
that two equal objects are equal, would almost never catch a bug, and the
target no longer asks for one.

### Checking patch coverage locally

```bash
flutter test --coverage test/path/to/the/tests/you/changed
python3 scripts/testing/filter_trivial_coverage.py coverage/lcov.info
```

Then compare the lines your change adds (`git diff --unified=0 origin/main...HEAD -- lib/`)
with the `DA:` records in `coverage/lcov.info`, the way Codecov does.
