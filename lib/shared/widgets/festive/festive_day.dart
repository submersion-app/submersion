import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/core/festive/festive_calendar.dart';
import 'package:submersion/core/festive/festive_motif.dart';

/// Builds with the festival of the current day and again when the day changes,
/// so an app left open neither misses a festival nor stays in one.
class FestiveDay extends StatefulWidget {
  const FestiveDay({super.key, required this.builder});

  final Widget Function(BuildContext context, FestiveMotif? motif) builder;

  @override
  State<FestiveDay> createState() => _FestiveDayState();
}

class _FestiveDayState extends State<FestiveDay> with WidgetsBindingObserver {
  FestiveMotif? _motif;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _motif = FestiveCalendar.today();
    _waitForMidnight();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A timer does not run on time through a device's sleep.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _waitForMidnight() {
    _midnight?.cancel();
    if (!FestiveCalendar.enabled) return;
    final now = clock.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    // A second late, so that an early timer cannot find the old day again.
    _midnight = Timer(
      next.difference(now) + const Duration(seconds: 1),
      _refresh,
    );
  }

  void _refresh() {
    final motif = FestiveCalendar.today();
    if (motif != _motif) setState(() => _motif = motif);
    _waitForMidnight();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _motif);
}
