import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_answers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_details_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_edit_cards.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_environment_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';

final _entry = DateTime.utc(2026, 12, 22, 9);

Dive _dive({
  String id = 'd',
  DateTime? exit,
  bool isDraft = true,
  double? visibilityMeters,
  double? visibilityMinMeters,
  double? visibilityMaxMeters,
  Visibility? visibility,
  CurrentStrength? currentStrength,
  double? swellHeight,
  double? swellMinMeters,
  double? swellMaxMeters,
  int? rating,
  String notes = '',
  DateTime? entry,
}) => Dive(
  id: id,
  dateTime: entry ?? _entry,
  entryTime: entry ?? _entry,
  exitTime: exit,
  isDraft: isDraft,
  visibilityMeters: visibilityMeters,
  visibilityMinMeters: visibilityMinMeters,
  visibilityMaxMeters: visibilityMaxMeters,
  visibility: visibility,
  currentStrength: currentStrength,
  swellHeight: swellHeight,
  swellMinMeters: swellMinMeters,
  swellMaxMeters: swellMaxMeters,
  rating: rating,
  notes: notes,
);

/// The after-dive debrief's answers, read from and written to a dive (#6052).
void main() {
  const tropical = VisibilityScale.tropical;

  group('visibility', () {
    test('a band writes its metre range and clears a precise distance', () {
      final dive = _dive(visibilityMeters: 3);
      final after = withVisibilityBand(dive, tropical, VisibilityBand.good);
      expect(after.visibilityMinMeters, 15);
      expect(after.visibilityMaxMeters, 30);
      expect(after.visibilityMeters, isNull);
    });

    test('the open-ended bands write one end only', () {
      final poor = withVisibilityBand(_dive(), tropical, VisibilityBand.poor);
      expect(poor.visibilityMinMeters, isNull);
      expect(poor.visibilityMaxMeters, 5);
      final best = withVisibilityBand(
        _dive(),
        tropical,
        VisibilityBand.excellent,
      );
      expect(best.visibilityMinMeters, 30);
      expect(best.visibilityMaxMeters, isNull);
    });

    test('the same word is other metres on another scale', () {
      final after = withVisibilityBand(
        _dive(),
        VisibilityScale.coldWater,
        VisibilityBand.good,
      );
      expect(after.visibilityMinMeters, 6);
      expect(after.visibilityMaxMeters, 12);
    });

    test('a precise 18 m shows Good, and tapping Good changes nothing', () {
      final dive = _dive(visibilityMeters: 18);
      expect(shownVisibilityBand(dive, tropical), VisibilityBand.good);
      expect(
        identical(
          withVisibilityBand(dive, tropical, VisibilityBand.good),
          dive,
        ),
        isTrue,
      );
    });

    test('tapping another band replaces a precise distance', () {
      final dive = _dive(visibilityMeters: 18);
      final after = withVisibilityBand(dive, tropical, VisibilityBand.moderate);
      expect(after.visibilityMeters, isNull);
      expect(after.visibilityMinMeters, 5);
      expect(after.visibilityMaxMeters, 15);
    });

    test('a range from another scale shows the band it falls in, and tapping '
        'that band writes nothing', () {
      // 16 to 25 m is no band of the tropical scale, but lies wholly in
      // its Good (15 to 30 m).
      final dive = _dive(visibilityMinMeters: 16, visibilityMaxMeters: 25);
      expect(
        tropical.bandMatching(const MetreRange(minM: 16, maxM: 25)),
        isNull,
      );
      expect(shownVisibilityBand(dive, tropical), VisibilityBand.good);
      final after = withVisibilityBand(dive, tropical, VisibilityBand.good);
      expect(identical(after, dive), isTrue);
    });

    test('a range that crosses a band edge shows no band', () {
      // 10 to 20 m is Good on the temperate scale and spans two tropical
      // bands.
      final dive = _dive(visibilityMinMeters: 10, visibilityMaxMeters: 20);
      expect(shownVisibilityBand(dive, tropical), isNull);
    });

    test('a pre-v144 bucket shows the band of the same name', () {
      final dive = _dive(visibility: Visibility.moderate);
      expect(shownVisibilityBand(dive, tropical), VisibilityBand.moderate);
      expect(
        shownVisibilityBand(_dive(visibility: Visibility.unknown), tropical),
        isNull,
      );
    });

    test('no visibility shows no band', () {
      expect(shownVisibilityBand(_dive(), tropical), isNull);
    });
  });

  group('swell', () {
    test('a band writes its range and clears a height', () {
      final after = withSwellBand(
        _dive(swellHeight: 2),
        SwellBand.small,
        DepthUnit.meters,
      );
      expect(after.swellHeight, isNull);
      expect(after.swellMinMeters, 0.1);
      expect(after.swellMaxMeters, 0.5);
    });

    test('a height shows its band, and tapping it changes nothing', () {
      final dive = _dive(swellHeight: 0.8);
      expect(shownSwellBand(dive, DepthUnit.meters), SwellBand.medium);
      expect(
        identical(
          withSwellBand(dive, SwellBand.medium, DepthUnit.meters),
          dive,
        ),
        isTrue,
      );
    });

    test('a stored band range shows that band', () {
      final dive = _dive(swellMinMeters: 1.25);
      expect(shownSwellBand(dive, DepthUnit.meters), SwellBand.high);
    });

    test('no swell shows no band', () {
      expect(shownSwellBand(_dive(), DepthUnit.meters), isNull);
    });
  });

  group('current and rating', () {
    test('current writes its strength', () {
      final after = withCurrent(_dive(), CurrentStrength.moderate);
      expect(after.currentStrength, CurrentStrength.moderate);
    });

    test('the current already stored changes nothing', () {
      final dive = _dive(currentStrength: CurrentStrength.none);
      expect(identical(withCurrent(dive, CurrentStrength.none), dive), isTrue);
    });

    test('rating writes its stars', () {
      expect(withRating(_dive(), 4).rating, 4);
    });

    test('the rating already stored changes nothing', () {
      final dive = _dive(rating: 4);
      expect(identical(withRating(dive, 4), dive), isTrue);
    });
  });

  group('note', () {
    test('a note on a dive with none becomes its notes', () {
      expect(withNoteAdded(_dive(), '  Saw a turtle ').notes, 'Saw a turtle');
    });

    test('a note is added after a blank line, keeping what was there', () {
      final dive = _dive(notes: 'Plan: wall dive');
      expect(
        withNoteAdded(dive, 'Saw a turtle').notes,
        'Plan: wall dive\n\nSaw a turtle',
      );
    });

    test('a blank note changes nothing', () {
      final dive = _dive(notes: 'Plan: wall dive');
      expect(identical(withNoteAdded(dive, '   \n '), dive), isTrue);
    });
  });

  group('answered', () {
    test('an untouched dive has answered nothing', () {
      final dive = _dive();
      expect(debriefAnsweredCount(dive), 0);
      expect(debriefHasTapAnswer(dive), isFalse);
      for (final q in DebriefQuestion.values) {
        expect(debriefAnswered(dive, q), isFalse, reason: q.name);
      }
    });

    test('each stored value answers its question', () {
      final dive = _dive(
        visibilityMeters: 12,
        currentStrength: CurrentStrength.light,
        swellMaxMeters: 0.1,
        rating: 5,
        notes: 'Good one',
      );
      expect(debriefAnsweredCount(dive), 5);
      expect(debriefHasTapAnswer(dive), isTrue);
    });

    test('a note alone counts one and is not a tap answer', () {
      final dive = _dive(notes: 'Plan: wall dive');
      expect(debriefAnsweredCount(dive), 1);
      expect(debriefHasTapAnswer(dive), isFalse);
    });

    test('whitespace notes and a zero rating are no answer', () {
      final dive = _dive(notes: '  \n', rating: 0);
      expect(debriefAnsweredCount(dive), 0);
    });
  });

  test('each question names the editor card its answer is filed under', () {
    expect(
      debriefCardId(DebriefQuestion.visibility),
      diveVisibilityField.cardId,
    );
    expect(
      debriefCardId(DebriefQuestion.current),
      diveCurrentStrengthField.cardId,
    );
    expect(debriefCardId(DebriefQuestion.swell), diveSwellField.cardId);
    expect(debriefCardId(DebriefQuestion.rating), diveRatingField.cardId);
    expect(debriefCardId(DebriefQuestion.note), diveNotesField.cardId);
  });

  group('diveOwedDebrief', () {
    final exit = DateTime.utc(2026, 12, 22, 10);

    test('the last surfaced draft with no tap answers is owed', () {
      final first = _dive(id: 'first', exit: exit, rating: 3);
      final second = _dive(
        id: 'second',
        entry: DateTime.utc(2026, 12, 22, 11),
        exit: DateTime.utc(2026, 12, 22, 12),
      );
      expect(diveOwedDebrief([first, second], offered: const {}), second);
    });

    test('not once it was offered', () {
      final dive = _dive(exit: exit);
      expect(diveOwedDebrief([dive], offered: const {'d'}), isNull);
    });

    test('not a dive that was downloaded or logged by hand', () {
      final dive = _dive(exit: exit, isDraft: false);
      expect(diveOwedDebrief([dive], offered: const {}), isNull);
    });

    test('not a dive with a tap answer', () {
      final dive = _dive(exit: exit, rating: 4);
      expect(diveOwedDebrief([dive], offered: const {}), isNull);
    });

    test('not a dive still open, and not an earlier one behind it', () {
      final earlier = _dive(id: 'earlier', exit: exit);
      final answered = _dive(
        id: 'last',
        entry: DateTime.utc(2026, 12, 22, 11),
        exit: DateTime.utc(2026, 12, 22, 12),
        rating: 2,
      );
      expect(diveOwedDebrief([_dive()], offered: const {}), isNull);
      // Only the last surfaced dive is ever opened by itself.
      expect(diveOwedDebrief([earlier, answered], offered: const {}), isNull);
    });

    test('nothing is owed while a dive of the day is still in the water: a '
        'day that shows one has not caught up with its Surfaced', () {
      final earlier = _dive(id: 'earlier', exit: exit);
      final inWater = _dive(id: 'open', entry: DateTime.utc(2026, 12, 22, 11));
      expect(diveOwedDebrief([earlier, inWater], offered: const {}), isNull);
    });

    test('nothing is owed when a dive logged by hand surfaced after the '
        'draft, though it carries a runtime and no exit time', () {
      final earlier = _dive(id: 'earlier', exit: exit);
      final byHand = _dive(
        id: 'by hand',
        entry: DateTime.utc(2026, 12, 22, 11),
        isDraft: false,
      ).copyWith(runtime: const Duration(minutes: 40));
      expect(diveOwedDebrief([earlier, byHand], offered: const {}), isNull);
    });

    test('a draft that kept the notes of its plan is still owed', () {
      final dive = _dive(exit: exit, notes: 'Plan: wall dive');
      expect(diveOwedDebrief([dive], offered: const {}), dive);
    });
  });
}
