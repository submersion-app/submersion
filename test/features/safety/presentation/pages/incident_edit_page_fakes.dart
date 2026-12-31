import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/safety/data/repositories/incident_repository.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/domain/entities/incident_changes.dart';

/// Records the create/update/delete calls the edit form makes and loads a
/// fixed result (or throws) for `getIncidentById`, so every page path can be
/// exercised without a database.
class FakeIncidentRepository extends IncidentRepository {
  FakeIncidentRepository({this.result, this.error, this.writeError});

  /// What the next read finds: a test may change it after the page loads.
  Incident? result;
  final Object? error;
  final Object? writeError;

  Incident? created;
  IncidentChanges? changes;
  String? deletedId;

  /// How many deletes the page asked for, refused ones included.
  int deleteCalls = 0;

  /// The owner the delete finds, when it differs from what the page read:
  /// a sync between the two.
  String? ownerAtDelete;

  /// The owner Save's write finds, when it differs from what Save read:
  /// a sync between the two.
  String? ownerAtWrite;

  /// Whether the delete finds the report already deleted (by a sync, say)
  /// although the page's read just before found it.
  bool goneAtDelete = false;

  @override
  Future<Incident?> getIncidentById(String id) async {
    if (error != null) throw error!;
    return result;
  }

  @override
  Future<Incident> createIncident({
    String? id,
    required DateTime occurredAt,
    required IncidentCategory category,
    required IncidentSeverity severity,
    required String narrative,
    String? contributingFactors,
    String? lessonsLearned,
    String? diveId,
    String? diverId,
    String? equipmentId,
    String? observationId,
  }) async {
    if (writeError != null) throw writeError!;
    final incident = Incident(
      id: id ?? 'created-id',
      diverId: diverId,
      diveId: diveId,
      equipmentId: equipmentId,
      observationId: observationId,
      occurredAt: occurredAt,
      category: category,
      severity: severity,
      narrative: narrative,
      contributingFactors: contributingFactors,
      lessonsLearned: lessonsLearned,
      createdAt: occurredAt,
      updatedAt: occurredAt,
    );
    created = incident;
    return incident;
  }

  @override
  Future<bool> applyIncidentChanges(
    String id,
    IncidentChanges changes, {
    ({String? diverId})? whileOwnedBy,
  }) async {
    if (writeError != null) throw writeError!;
    if (result == null) return false;
    if (whileOwnedBy case (
      :final diverId,
    ) when (ownerAtWrite ?? result?.diverId) != diverId) {
      return false;
    }
    this.changes = changes;
    return true;
  }

  @override
  Future<bool> deleteIncident(
    String id, {
    ({String? diverId})? whileOwnedBy,
  }) async {
    deleteCalls++;
    if (goneAtDelete && whileOwnedBy != null) {
      result = null;
      return false;
    }
    if (whileOwnedBy case (
      :final diverId,
    ) when (ownerAtDelete ?? result?.diverId) != diverId) {
      return false;
    }
    deletedId = id;
    return true;
  }
}

Incident existingIncident({String? diverId}) => Incident(
  id: 'i1',
  diverId: diverId,
  occurredAt: DateTime.utc(2026, 7, 10),
  category: IncidentCategory.gasSupply,
  severity: IncidentSeverity.moderate,
  narrative: 'Free-flow at 18 m; switched to buddy octo.',
  contributingFactors: 'Cold water.',
  lessonsLearned: 'Service the reg.',
  createdAt: DateTime.utc(2026, 7, 10),
  updatedAt: DateTime.utc(2026, 7, 10),
);

// A GoRouter that lands directly on the edit page but keeps a list page
// beneath it, so the page's post-save `context.pop()` has somewhere to go.
// The route location is irrelevant to the page (it reads the widget's
// constructor args, not the path params), so both new and edit variants
// reuse the same '/incidents/new' leaf.
GoRouter routerFor(Widget editPage) => GoRouter(
  initialLocation: '/incidents/new',
  routes: [
    GoRoute(
      path: '/incidents',
      builder: (context, state) =>
          const Scaffold(body: Center(child: Text('LIST'))),
      routes: [GoRoute(path: 'new', builder: (context, state) => editPage)],
    ),
  ],
);

/// Delete is in the bar's menu (issue #4527, phase 4).
Future<void> openDeleteFromMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('recordEditorMenu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('incident_delete')));
  await tester.pumpAndSettle();
}

void useTallSurface(WidgetTester tester) {
  // Tall surface so the whole form (incl. the Save button below the fold in a
  // default viewport) is laid out and hittable without scrolling.
  tester.view.physicalSize = const Size(1000, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
