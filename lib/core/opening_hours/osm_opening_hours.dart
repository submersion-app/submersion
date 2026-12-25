import 'package:submersion/core/opening_hours/opening_hours.dart';

/// Reads OpenStreetMap's `opening_hours` text, such as
/// `Mo-Fr 10:00-18:00; Sa 10:00-13:00` (issue #4663). Null for blank text.
///
/// Reads the plain weeks most places have: days, one or more ranges a day,
/// `off`, and `24/7`. A holiday rule has no place in a week, so the text is
/// kept in the note beside it; beside `24/7` it is the note alone, since
/// "always open" would deny it. Anything else (seasons, sunrise, "by
/// appointment", hours past midnight, ranges that overlap) is not guessed
/// at: the text is the note, and no week is given.
OpeningHours? openingHoursFromOsm(String? text) {
  final trimmed = text?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  final tokens = _tokenize(trimmed);
  final read = tokens == null ? null : _WeekReader(tokens).read();
  if (read == null) return OpeningHours(note: trimmed);
  return OpeningHours(
    alwaysOpen: read.alwaysOpen,
    schedules: [
      if (!read.alwaysOpen) OpeningSchedule(days: _dayHours(read.week)),
    ],
    note: read.namesHolidays ? trimmed : null,
  );
}

/// The ranges of each weekday a rule named; an empty list is a closed day.
typedef _Week = Map<int, List<TimeRange>>;

Map<int, DayHours> _dayHours(_Week week) => {
  for (final MapEntry(key: day, value: ranges) in week.entries)
    day:
        ranges.length == 1 && ranges.single == const TimeRange(0, minutesPerDay)
        ? const DayHours.open24h()
        : DayHours.ranges(ranges),
};

const _weekdays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];

sealed class _Token {
  const _Token();
}

/// A weekday, `DateTime.monday` to `DateTime.sunday`.
class _Day extends _Token {
  const _Day(this.weekday);
  final int weekday;
}

/// Public or school holidays (`PH`, `SH`).
class _Holiday extends _Token {
  const _Holiday();
}

/// Minutes after midnight, up to 1440.
class _Time extends _Token {
  const _Time(this.minutes);
  final int minutes;
}

/// `off` or `closed`.
class _Off extends _Token {
  const _Off();
}

class _Always extends _Token {
  const _Always();
}

/// `-`, `,` or `;`.
class _Mark extends _Token {
  const _Mark(this.mark);
  final String mark;
}

final RegExp _tokenPattern = RegExp(
  r'\s*(?:(24/7)|(\d{1,2}):(\d{2})|(Mo|Tu|We|Th|Fr|Sa|Su)\b|(PH|SH)\b'
  r'|(off|closed)\b|([-,;]))\s*',
);

/// [text] as tokens, or null when some of it is none of them.
List<_Token>? _tokenize(String text) {
  final tokens = <_Token>[];
  var at = 0;
  while (at < text.length) {
    final match = _tokenPattern.matchAsPrefix(text, at);
    if (match == null) return null;
    if (match[1] != null) {
      tokens.add(const _Always());
    } else if (match[2] case final hours?) {
      final minutes = int.parse(match[3]!);
      final time = int.parse(hours) * 60 + minutes;
      if (minutes > 59 || time > minutesPerDay) return null;
      tokens.add(_Time(time));
    } else if (match[4] case final day?) {
      tokens.add(_Day(_weekdays.indexOf(day) + DateTime.monday));
    } else if (match[5] != null) {
      tokens.add(const _Holiday());
    } else if (match[6] != null) {
      tokens.add(const _Off());
    } else {
      tokens.add(_Mark(match[7]!));
    }
    at = match.end;
  }
  return tokens;
}

/// Reads tokens as a week, giving up (null) at the first thing it cannot
/// place.
class _WeekReader {
  _WeekReader(this._tokens);

  final List<_Token> _tokens;
  int _at = 0;

  final _Week _week = {};
  bool _alwaysOpen = false;
  bool _namesHolidays = false;

  _Token? get _next => _at < _tokens.length ? _tokens[_at] : null;

  bool _nextIsMark(String mark) => switch (_next) {
    _Mark(mark: final found) => found == mark,
    _ => false,
  };

  /// Steps over [mark] when it is next; whether it was.
  bool _takeMark(String mark) {
    if (!_nextIsMark(mark)) return false;
    _at++;
    return true;
  }

  ({_Week week, bool alwaysOpen, bool namesHolidays})? read() {
    // A rule after a comma adds to the days before it; one after a
    // semicolon replaces them.
    var adds = false;
    while (_next != null) {
      if (_takeMark(';')) {
        adds = false;
        continue;
      }
      if (!_readRule(adds: adds)) return null;
      adds = _takeMark(',');
      if (adds ? _next == null : _next != null && !_nextIsMark(';')) {
        return null;
      }
    }
    // Open around the clock and a week of hours contradict each other, and
    // holiday rules alone say nothing of the week.
    if (_alwaysOpen == _week.isNotEmpty) return null;
    if (_alwaysOpen && _namesHolidays) return null;
    return (
      week: _week,
      alwaysOpen: _alwaysOpen,
      namesHolidays: _namesHolidays,
    );
  }

  /// Reads one rule into the week; whether it could.
  bool _readRule({required bool adds}) {
    if (_next is _Always) {
      _at++;
      _alwaysOpen = true;
      return true;
    }
    final days = _readDays();
    if (days == null) return false;
    final ranges = _readHours();
    if (ranges == null) return false;
    for (final day in days) {
      final kept = adds && ranges.isNotEmpty ? _week[day] : null;
      final all = [...?kept, ...ranges]
        ..sort((a, b) => a.opensAt.compareTo(b.opensAt));
      for (var i = 1; i < all.length; i++) {
        if (all[i].opensAt < all[i - 1].closesAt) return false;
      }
      _week[day] = all;
    }
    return true;
  }

  /// The weekdays a rule is for, all of them when it names none. Empty for
  /// a holiday rule, null when unreadable.
  Set<int>? _readDays() {
    if (_next is! _Day && _next is! _Holiday) {
      return {for (var i = 0; i < 7; i++) DateTime.monday + i};
    }
    final days = <int>{};
    do {
      switch (_next) {
        case _Holiday():
          _at++;
          _namesHolidays = true;
        case _Day(weekday: final first):
          _at++;
          var last = first;
          if (_takeMark('-')) {
            if (_next case _Day(:final weekday)) {
              _at++;
              last = weekday;
            } else {
              return null;
            }
          }
          // A range may run past Sunday, as Sa-Mo does.
          final length = (last - first) % 7;
          for (var i = 0; i <= length; i++) {
            days.add((first - 1 + i) % 7 + 1);
          }
        default:
          return null;
      }
    } while (_takeMark(','));
    return days;
  }

  /// A rule's ranges, none for a closed day, or null when unreadable.
  List<TimeRange>? _readHours() {
    if (_next is _Off) {
      _at++;
      return const [];
    }
    final ranges = <TimeRange>[];
    do {
      final range = _readRange();
      if (range == null) return null;
      ranges.add(range);
    } while (_timeFollowsComma() && _takeMark(','));
    return ranges;
  }

  /// Whether the comma that is next goes on to another range of this rule,
  /// rather than to a rule of its own.
  bool _timeFollowsComma() =>
      _nextIsMark(',') && _at + 1 < _tokens.length && _tokens[_at + 1] is _Time;

  TimeRange? _readRange() {
    final opens = _next;
    if (opens is! _Time) return null;
    _at++;
    if (!_takeMark('-')) return null;
    final closes = _next;
    if (closes is! _Time) return null;
    _at++;
    final range = TimeRange(opens.minutes, closes.minutes);
    return range.isValid ? range : null;
  }
}
