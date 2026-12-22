import 'package:submersion/core/text/fuzzy_match.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

/// How many trips a picker lists before it offers a search.
const int kTripSearchThreshold = 8;

/// Whether a picker over [tripCount] trips offers a search.
bool tripSearchOffered(int tripCount) => tripCount >= kTripSearchThreshold;

/// The trips a picker lists, in two parts: those whose dates cover the
/// dive's day, then the rest.
class TripChoiceSections {
  const TripChoiceSections({required this.covering, required this.others});

  /// The trips the dive's day falls in.
  final List<Trip> covering;

  /// Every other trip.
  final List<Trip> others;

  bool get isEmpty => covering.isEmpty && others.isEmpty;
}

/// Splits [trips] for a picker: the trips whose dates cover [day] first,
/// then the rest, each part keeping the order [trips] came in. With no
/// [day] every trip is in [TripChoiceSections.others].
///
/// A non-blank [query] keeps only the trips whose name or place holds it,
/// ignoring case and accents.
TripChoiceSections tripChoiceSections(
  List<Trip> trips, {
  DateTime? day,
  String query = '',
}) {
  final needle = foldForSearch(query.trim());
  final covering = <Trip>[];
  final others = <Trip>[];
  for (final trip in trips) {
    if (needle.isNotEmpty && !_matches(trip, needle)) continue;
    if (day != null && trip.containsDate(day)) {
      covering.add(trip);
    } else {
      others.add(trip);
    }
  }
  return TripChoiceSections(covering: covering, others: others);
}

bool _matches(Trip trip, String needle) => [
  trip.name,
  trip.location,
  trip.resortName,
  trip.liveaboardName,
].any((text) => text != null && foldForSearch(text).contains(needle));
