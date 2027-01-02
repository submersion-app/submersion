import 'dart:async';

import 'package:submersion/features/watch_companion/data/services/watch_link_service.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_mark.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_phone_state.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_site_catalog.dart';

/// An in-memory watch: what was pushed to it, and the marks it holds.
class FakeWatchLinkService implements WatchLinkService {
  WatchLinkStatus current = const WatchLinkStatus(
    supported: true,
    paired: true,
    appInstalled: true,
  );

  final states = <WatchPhoneState>[];
  final siteLists = <WatchSiteCatalog>[];
  final inbox = <WatchMark>[];
  final acked = <String>[];
  bool sitesRequested = false;

  /// Thrown by the next [pushState], once.
  Object? pushFailure;

  /// Thrown by the next [sendSites], once.
  Object? sitesFailure;

  final _status = StreamController<WatchLinkStatus>.broadcast();
  final _inbox = StreamController<void>.broadcast();

  /// While set, [status] holds its answer back until this completes: the
  /// answer is what the status was when it was asked for.
  Completer<void>? statusGate;

  @override
  Future<WatchLinkStatus> status() async {
    final answer = current;
    await statusGate?.future;
    return answer;
  }

  @override
  Stream<WatchLinkStatus> get statusChanges => _status.stream;

  @override
  Stream<void> get inboxChanges => _inbox.stream;

  /// The watch delivers [mark].
  void deliver(WatchMark mark) {
    inbox.add(mark);
    _inbox.add(null);
  }

  void changeStatus(WatchLinkStatus status) {
    current = status;
    _status.add(status);
  }

  @override
  Future<void> pushState(WatchPhoneState state) async {
    final failure = pushFailure;
    if (failure != null) {
      pushFailure = null;
      throw failure;
    }
    states.add(state);
  }

  @override
  Future<void> sendSites(WatchSiteCatalog catalog) async {
    final failure = sitesFailure;
    if (failure != null) {
      sitesFailure = null;
      throw failure;
    }
    siteLists.add(catalog);
  }

  /// How many times the marks were asked for.
  int markQuestions = 0;

  @override
  Future<List<WatchMark>> pendingMarks() async {
    markQuestions++;
    return [...inbox];
  }

  @override
  Future<void> ackMarks(List<String> ids) async {
    acked.addAll(ids);
    inbox.removeWhere((mark) => ids.contains(mark.id));
  }

  @override
  Future<bool> takeSitesRequest() async {
    final asked = sitesRequested;
    sitesRequested = false;
    return asked;
  }

  @override
  void dispose() {
    _status.close();
    _inbox.close();
  }
}
