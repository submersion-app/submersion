import 'package:equatable/equatable.dart';

/// Which dives a "Media from dives" card reads (issues #4502, #1744): the
/// dives logged at a site, or with a dive center.
///
/// [diveColumn] is a closed set of column names, so interpolating it into
/// SQL is safe; [id] is always bound as a variable.
final class DiveMediaScope extends Equatable {
  /// The dives logged at site [id].
  const DiveMediaScope.site(this.id) : diveColumn = 'site_id';

  /// The dives logged with dive center [id].
  const DiveMediaScope.diveCenter(this.id) : diveColumn = 'dive_center_id';

  /// The site's or the center's id.
  final String id;

  /// The `dives` column that names [id].
  final String diveColumn;

  bool get isSite => diveColumn == 'site_id';

  @override
  List<Object?> get props => [diveColumn, id];
}
