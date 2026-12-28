# Navigation

Submersion uses go_router for declarative navigation with persistent bottom navigation.

## Overview

| Concept | Implementation |
|---------|----------------|
| **Package** | go_router 14.x |
| **Pattern** | ShellRoute for persistent navigation |
| **State** | Riverpod Provider |
| **Transitions** | NoTransitionPage for tab switches |

## Router Provider

The router is provided via Riverpod:

```dart
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/dashboard',
    redirect: (context, state) async {
      final hasDivers = await ref.read(hasAnyDiversProvider.future);
      final isOnWelcome = state.matchedLocation == '/welcome';

      // First-run: redirect to welcome if no divers
      if (!hasDivers && !isOnWelcome) {
        return '/welcome';
      }

      // After onboarding: redirect to dashboard
      if (hasDivers && isOnWelcome) {
        return '/dashboard';
      }

      return null; // No redirect
    },
    routes: [
      // Route definitions...
    ],
  );
});
```text
## ShellRoute Pattern

The ShellRoute wraps all main screens with persistent navigation:

```dart
ShellRoute(
  builder: (context, state, child) => MainScaffold(child: child),
  routes: [
    // All main routes here
  ],
),
```text
### MainScaffold

The `MainScaffold` widget provides:

- Bottom navigation bar (mobile)
- Navigation rail (desktop)
- Consistent layout across screens

## Route Structure

### Primary Routes

| Route | Screen | Description |
|-------|--------|-------------|
| `/dashboard` | DashboardPage | Home dashboard |
| `/dives` | DiveListPage | Dive log list |
| `/sites` | SiteListPage | Dive sites |
| `/equipment` | EquipmentListPage | Gear inventory |
| `/buddies` | BuddyListPage | Dive buddies |
| `/planning` | PlanningPage | Planning hub |
| `/insights` | InsightsPage | Insights |
| `/records` | RecordsPage | Personal records |
| `/transfer` | TransferPage | Import/Export hub |
| `/settings` | SettingsPage | Configuration |

### Nested Routes

Each primary route has nested routes for CRUD:

```

/dives
├── /dives/new           → New dive (the dive page, unlocked)
├── /dives/:diveId       → View dive detail (?mode=edit opens it unlocked)
└── /dives/:diveId/edit  → Redirects to /dives/:diveId?mode=edit

```text
### Route Example

```dart
GoRoute(
  path: '/dives',
  name: 'dives',
  pageBuilder: (context, state) => const NoTransitionPage(
    child: DiveListPage(),
  ),
  routes: [
    GoRoute(
      path: 'new',
      name: 'newDive',
      builder: (context, state) => newDivePage(state),
    ),
    GoRoute(
      path: ':diveId',
      name: 'diveDetail',
      builder: (context, state) => DiveDetailPage(
        diveId: state.pathParameters['diveId']!,
        openUnlocked: state.uri.queryParameters['mode'] == 'edit',
      ),
      routes: [
        // The old edit address opens the record page unlocked.
        GoRoute(
          path: 'edit',
          name: 'editDive',
          redirect: (context, state) =>
              '/dives/${state.pathParameters['diveId']}?mode=edit',
        ),
      ],
    ),
  ],
),
```text
## All Routes Reference

### Dashboard

| Path | Name | Screen |
|------|------|--------|
| `/dashboard` | dashboard | DashboardPage |

### Dives

| Path | Name | Screen |
|------|------|--------|
| `/dives` | dives | DiveListPage |
| `/dives/activity` | diveActivity | DiveActivityMapPage |
| `/dives/new` | newDive | DiveDetailPage.newDive |
| `/dives/search` | diveSearch | DiveSearchPage |
| `/dives/:diveId` | diveDetail | DiveDetailPage |
| `/dives/:diveId/edit` | editDive | Redirect to `/dives/:diveId?mode=edit` |
| `/dives/:diveId/edit-profile` | editProfile | ProfileEditorPage |

### Sites

| Path | Name | Screen |
|------|------|--------|
| `/sites` | sites | SiteListPage |
| `/sites/map` | sitesMap | SiteMapPage |
| `/sites/catalogue` | siteCatalogue | SiteCatalogueBrowserPage (`section`, `country`, `region` and `q` say what it shows) |
| `/sites/catalogue/:catalogueId` | catalogueSite | CatalogueSitePage |
| `/sites/import` | importSite | Redirects to `/sites/catalogue`, keeping `q` |
| `/sites/lakes` | lakeList | Redirects to `/sites/catalogue?section=lakes` |
| `/sites/lakes/:waterId` | lakeMap | LakeMapPage |
| `/sites/new` | newSite | SiteDetailPage (a new site, unlocked) |
| `/sites/merge` | mergeSite | SiteMergePage |
| `/sites/:siteId` | siteDetail | SiteDetailPage |
| `/sites/:siteId/edit` | editSite | Redirects to `/sites/:siteId?mode=edit` (the page unlocked) |

### Equipment

| Path | Name | Screen |
|------|------|--------|
| `/equipment` | equipment | EquipmentListPage |
| `/equipment/new` | newEquipment | EquipmentDetailPage (a new item, unlocked) |
| `/equipment/sets` | equipmentSets | EquipmentSetListPage |
| `/equipment/sets/new` | newEquipmentSet | EquipmentSetDetailPage (a new set, unlocked) |
| `/equipment/sets/:setId` | equipmentSetDetail | EquipmentSetDetailPage |
| `/equipment/sets/:setId/edit` | editEquipmentSet | Redirects to `/equipment/sets/:setId?mode=edit` (the page unlocked) |
| `/equipment/:equipmentId` | equipmentDetail | EquipmentDetailPage |
| `/equipment/:equipmentId/edit` | editEquipment | Redirects to `/equipment/:equipmentId?mode=edit` (the page unlocked) |

### Buddies

| Path | Name | Screen |
|------|------|--------|
| `/buddies` | buddies | BuddyListPage |
| `/buddies/new` | newBuddy | BuddyDetailPage (a new buddy, unlocked) |
| `/buddies/:buddyId` | buddyDetail | BuddyDetailPage |
| `/buddies/:buddyId/edit` | editBuddy | Redirects to `/buddies/:buddyId?mode=edit` (the page unlocked) |

### Divers

| Path | Name | Screen |
|------|------|--------|
| `/divers` | divers | DiverListPage |
| `/divers/new` | newDiver | DiverEditPage |
| `/divers/:diverId` | diverDetail | DiverDetailPage |
| `/divers/:diverId/edit` | editDiver | DiverEditPage |

### Certifications

| Path | Name | Screen |
|------|------|--------|
| `/certifications` | certifications | CertificationListPage |
| `/certifications/wallet` | certificationWallet | CertificationWalletPage |
| `/certifications/new` | newCertification | CertificationDetailPage (a new certification, unlocked) |
| `/certifications/:certificationId` | certificationDetail | CertificationDetailPage |
| `/certifications/:certificationId/edit` | editCertification | Redirects to `/certifications/:certificationId?mode=edit` (the page unlocked) |

### Courses

| Path | Name | Screen |
|------|------|--------|
| `/courses` | courses | CourseListPage |
| `/courses/new` | newCourse | CourseDetailPage (a new course, unlocked) |
| `/courses/:courseId` | courseDetail | CourseDetailPage |
| `/courses/:courseId/edit` | editCourse | Redirects to `/courses/:courseId?mode=edit` (the page unlocked) |

### Dive Centers

| Path | Name | Screen |
|------|------|--------|
| `/dive-centers` | diveCenters | DiveCenterListPage |
| `/dive-centers/map` | diveCentersMap | DiveCenterMapPage |
| `/dive-centers/import` | importDiveCenter | DiveCenterImportPage |
| `/dive-centers/new` | newDiveCenter | DiveCenterDetailPage (a new dive centre, unlocked) |
| `/dive-centers/:centerId` | diveCenterDetail | DiveCenterDetailPage |
| `/dive-centers/:centerId/edit` | editDiveCenter | Redirects to `/dive-centers/:centerId?mode=edit` (the page unlocked) |

### Trips

| Path | Name | Screen |
|------|------|--------|
| `/trips` | trips | TripListPage |
| `/trips/new` | newTrip | TripDetailPage (a new trip, unlocked) |
| `/trips/:tripId` | tripDetail | TripDetailPage |
| `/trips/:tripId/edit` | editTrip | Redirects to `/trips/:tripId?mode=edit`, keeping `section` and `noteDay` (the page unlocked at that card) |
| `/trips/:tripId/gallery` | tripGallery | TripGalleryPage |

### Planning

| Path | Name | Screen |
|------|------|--------|
| `/planning` | planning | PlanningPage |
| `/planning/dive-planner` | divePlanner | DivePlannerPage |
| `/planning/dive-planner/:planId` | editPlan | DivePlannerPage |
| `/planning/deco-calculator` | (none) | Redirects to `/planning/dive-planner` (the Deco Calculator was removed, issue #6135) |
| `/planning/gas-calculators` | gasCalculators | GasCalculatorsPage |
| `/planning/weight-calculator` | weightCalculator | WeightCalculatorPage |
| `/planning/surface-interval` | surfaceInterval | SurfaceIntervalToolPage |

### Insights

| Path | Name | Screen |
|------|------|--------|
| `/insights` | insights | InsightsPage |
| `/insights/gas` | insightsGas | InsightsGasPage |
| `/insights/progression` | insightsProgression | InsightsProgressionPage |
| `/insights/conditions` | insightsConditions | InsightsConditionsPage |
| `/insights/social` | insightsSocial | InsightsSocialPage |
| `/insights/geographic` | insightsGeographic | InsightsGeographicPage |
| `/insights/marine-life` | insightsMarineLife | InsightsMarineLifePage |
| `/insights/time-patterns` | insightsTimePatterns | InsightsTimePatternsPage |
| `/insights/equipment` | insightsEquipment | InsightsEquipmentPage |
| `/insights/profile` | insightsProfile | InsightsProfilePage |

### Records

| Path | Name | Screen |
|------|------|--------|
| `/records` | records | RecordsPage |

### Transfer

| Path | Name | Screen |
|------|------|--------|
| `/transfer` | transfer | TransferPage |
| `/transfer/import-wizard` | universalImport | UniversalImportPage |

### Settings

| Path | Name | Screen |
|------|------|--------|
| `/settings` | settings | SettingsPage |
| `/settings/cloud-sync` | cloudSync | CloudSyncPage |
| `/settings/storage` | storageSettings | StorageSettingsPage |
| `/settings/appearance` | appearance | AppearancePage |
| `/settings/chart-presets` | chartPresets | ChartPresetsPage |
| `/settings/chart-presets/:presetId` | chartPresetEditor | ChartPresetEditorPage (`default` is the Default preset) |
| `/settings/default-metrics` | (redirect) | to `/settings/chart-presets` |
| `/settings/themes` | themes | ThemeGalleryPage |
| `/settings/language` | language | LanguageSettingsPage |
| `/settings/offline-maps` | offlineMaps | OfflineMapsPage |
| `/settings/wearable-import` | wearableImport | HealthKitImportPage |
| `/settings/backup` | backupSettings | BackupSettingsPage |
| `/settings/diver-profile` | diverProfile | DiverProfileHubPage |
| `/settings/diver-profile/new` | newDiverProfile | PersonalInfoEditPage |
| `/settings/diver-profile/personal` | editPersonalInfo | PersonalInfoEditPage |
| `/settings/diver-profile/emergency` | editEmergencyContacts | EmergencyContactsEditPage |
| `/settings/diver-profile/medical` | editMedicalInfo | MedicalInfoEditPage |
| `/settings/diver-profile/insurance` | editInsurance | InsuranceEditPage |
| `/settings/diver-profile/notes` | editNotes | NotesEditPage |

### Dive Types

| Path | Name | Screen |
|------|------|--------|
| `/dive-types` | diveTypes | DiveTypesPage |

### Tank Presets

| Path | Name | Screen |
|------|------|--------|
| `/tank-presets` | tankPresets | TankPresetsPage |
| `/tank-presets/new` | newTankPreset | TankPresetEditPage |
| `/tank-presets/:presetId/edit` | editTankPreset | TankPresetEditPage |

### Species

| Path | Name | Screen |
|------|------|--------|
| `/species` | speciesManage | SpeciesManagePage |
| `/species/new` | newSpecies | SpeciesDetailPage (a new species, unlocked) |
| `/species/:speciesId` | speciesDetail | SpeciesDetailPage |
| `/species/:speciesId/edit` | editSpecies | Redirects to `/species/:speciesId?mode=edit` (the page unlocked) |

### Tags

| Path | Name | Screen |
|------|------|--------|
| `/tags` | tagManage | TagManagePage |

### Dive Computers

| Path | Name | Screen |
|------|------|--------|
| `/dive-computers` | diveComputers | DeviceListPage |
| `/dive-computers/discover` | discoverDevice | DeviceDiscoveryPage |
| `/dive-computers/:computerId` | computerDetail | DeviceDetailPage |
| `/dive-computers/:computerId/download` | computerDownload | DeviceDownloadPage |

### Dive Day

A page of the shell, so the dive, the dive computers and the new-site page
it opens stack on it and Back returns. Offered in the installed iOS and
Android apps; on a desktop app the route redirects to `/tracks`, and in a
browser to the unavailable page.

| Path | Name | Screen |
|------|------|--------|
| `/dive-day` | diveDay | DiveDayPage |

### Onboarding

| Path | Name | Screen |
|------|------|--------|
| `/welcome` | welcome | SetupWizardPage (first-run mode) |
| `/settings/setup-assistant` | setupAssistant | SetupWizardPage (re-entry mode) |

## Navigation Patterns

### Programmatic Navigation

```dart
// Switch top-level section (RESETS the stack - see below)
context.go('/dives');

// Open a detail page from wherever the user is (KEEPS the stack)
context.push('/dives/${dive.id}');
context.pushNamed('diveDetail', pathParameters: {'diveId': dive.id});

// Pop (go back)
context.pop();
```text
### `go` vs `push` - pick deliberately

`go` is **declarative**: it discards the current stack and rebuilds it from
the target location. Because most detail routes are *children* (`/dives/:diveId`
is nested under `/dives`), `go` also materializes the ancestor, so the stack
becomes `[dive list, dive detail]` and Back lands the user on a list they never
visited - with the section they came from, and its filters and scroll position,
gone.

| Use | When |
|-----|------|
| `context.go(...)` | Switching top-level sections (bottom nav / rail, numbered shortcuts). Resetting the stack is the point. |
| `context.push(...)` | Opening a detail or sub-page from anywhere. The originating section must stay underneath. |
| `context.pushReplacement(...)` | The current page should be replaced, not returned to - e.g. landing on a newly created dive from `/dives/new`. |
| `context.pop()` | Finishing a pushed page (Save, Delete). Do NOT `go` to a list instead. |

`push` is not idempotent the way `go` is: a repeated tap or a navigation loop
can stack duplicate copies of the same page. For jump-off points that a user
can hit twice, use `context.pushOrReturnTo(...)` from
`lib/core/router/section_navigation.dart`, which pushes only when the target is
not already on the stack and otherwise walks back to it.

The pattern below is the specific bug to avoid - it discards the caller's
section every time:

```dart
// WRONG - rebuilds the stack from /dives
Navigator.of(context).pop();
context.go('/dives/search');

// RIGHT - capture the router first, then push over the caller
final router = GoRouter.of(context);
Navigator.of(context).pop();
router.push('/dives/search');
```text
### Passing Data

```dart
// Via path parameters
context.goNamed('diveDetail', pathParameters: {'diveId': '123'});

// Via extra
context.goNamed('newBuddy', extra: {
  'name': 'John',
  'email': 'john@example.com',
});

// Receiving extra
final extra = state.extra as Map<String, dynamic>?;
final name = extra?['name'] as String?;
```text
### Result Handling

For edit screens that need to return data:

```dart
// In edit page
context.pop(savedBuddy);

// In calling page
final result = await context.push<Buddy>('/buddies/new');
if (result != null) {
  // Handle saved buddy
}
```text
## NoTransitionPage

Tab switches use `NoTransitionPage` to prevent animation:

```dart
pageBuilder: (context, state) => const NoTransitionPage(
  child: DiveListPage(),
),
```text
This provides instant transitions between main tabs, matching platform conventions.

## Route Guards

### First-Run Guard

The router redirects to the setup wizard if no divers exist. The wizard
offers a fresh-start path (profile, units, appearance, backup and sync) and
an existing-data path (restore a backup, connect cloud sync, or open an
existing storage folder):

```dart
redirect: (context, state) async {
  final hasDivers = await ref.read(hasAnyDiversProvider.future);
  if (!hasDivers && state.matchedLocation != '/welcome') {
    return '/welcome';
  }
  return null;
},
```text
### Auth Guards (Future)

When authentication is added:

```dart
redirect: (context, state) async {
  final isAuthenticated = await ref.read(authProvider.future);
  final isAuthRoute = state.matchedLocation.startsWith('/auth');

  if (!isAuthenticated && !isAuthRoute) {
    return '/auth/login';
  }
  return null;
},
```text
## Deep Linking

go_router supports deep linking out of the box:

- iOS: Universal Links
- Android: App Links
- Web: Standard URLs

Configure in platform-specific files for production use.

## Testing Navigation

```dart
testWidgets('navigates to dive detail', (tester) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp.router(
        routerConfig: testRouter,
      ),
    ),
  );

  // Find and tap a dive
  await tester.tap(find.text('Test Dive'));
  await tester.pumpAndSettle();

  // Verify navigation
  expect(find.byType(DiveDetailPage), findsOneWidget);
});
```

## Best Practices

1. **Use named routes** - Easier refactoring than path strings
2. **NoTransitionPage for tabs** - Instant tab switching
3. **Path parameters for IDs** - `/dives/:diveId` not query params
4. **Extra for complex data** - When path params aren't enough
5. **Guard at router level** - Centralized auth/onboarding logic
6. **Test navigation paths** - Ensure all routes work correctly
