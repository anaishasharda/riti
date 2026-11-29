// Feedback mapper (F1a, plan 1.5-lite; the teacher's seven rules, 2026-10-22).
//
// Pure function: a per-swara diagnosis in, one student-language card out.
// Deterministic — the same diagnosis always yields the same sentences, so
// the pilot's teacher-agreement metric can be scored against it. No
// numbers, no cents, no "flat"/"sharp" ever reach the student (rule 4).
//
// The teacher's rules, as implemented here:
//  1. A uniform whole-scale shift gets ONE Sa message, never per-note
//     errors. The app never plays a drone during recording, so the message
//     is always framed against the saved Sa, which is named as possibly
//     wrong. Strength scales: gentle up to 40c, stronger beyond it.
//     The shift fires when it explains the errors: the take's median
//     deviation sits outside the in-tune band, and removing the shift
//     leaves at most one note still outside the band. That one leftover
//     (e.g. the whole scale sat low and Ga was extra low) is not named
//     on the shift card — the retry names it if it is still off.
//  2. Priority: shift, then wrong note, then low/high, then length.
//     A note too short to judge gets "hold that note longer", never a
//     tuning verdict — even when it would otherwise be the fix.
//  3. The fix names ALL off notes (Vishal's decision, 2026-11-28 —
//     the teacher's one-fix-per-take is set aside for the fix list;
//     the shift branch still gives one Sa message). One thing that
//     went well, then retry.
//  4. "A little low / a little high" (never flat/sharp). The "a little"
//     tier runs to 50c; beyond that the plain form.
//  5. Wrong notes are mostly unnamed — the student copies the right note
//     from the Hear sound. Named only for a clear raga-rule break: the
//     note's median sits within 35c of a real degree outside the raga
//     (e.g. Ma in Bhopali).
//  6. The retry sound is Sa first, then the note (Sa… Ga), never the note
//     alone. [FeedbackCardContent.hearTokens] carries exactly that.
//  7. One actionable fix plus the sound to copy. If Sa itself was off,
//     that is the message.
//
// Tunable at §6 validation: [_strongShiftThresholdCents],
// [_littleTierCents], [_minPointsToJudge], [_wrongNoteNamingBandCents],
// [_minPointsToCover]. The shift itself has no separate threshold: it
// fires when the median deviation sits outside [inTuneBandCents] and
// removing it leaves at most one note outside the band (see rule 1).
import 'sa_pitch.dart';

/// What kind of card this is. F1b renders on it: the shift kind can offer
/// a "Re-check Sa" action to Profile, the other kinds a Hear button.
enum FeedbackKind {
  /// The whole scale moved together: one Sa message, not per-note errors.
  shift,

  /// A note landed on a different pitch class.
  wrongNote,

  /// One note low or high.
  tuning,

  /// The note was too short to judge.
  length,

  /// The note was not sung at all.
  notSung,

  /// Every note in tune: praise only, no fix.
  allInTune,
}

/// The content of one feedback card: the fix (all off notes, per the
/// 2026-11-28 decision) plus one thing that went well, plus the sound
/// to copy (rule 6).
class FeedbackCardContent {
  final FeedbackKind kind;

  /// The one fix, in student language. Null only when [kind] is
  /// [FeedbackKind.allInTune].
  final String? fix;

  /// The one thing that went well. Null when nothing specific went well.
  final String? reinforcement;

  /// Tokens for ToneSynthService.playPattern, always Sa first (rule 6).
  /// Empty when there is no sound to copy (shift, all-in-tune).
  final List<String> hearTokens;

  const FeedbackCardContent({
    required this.kind,
    required this.fix,
    required this.reinforcement,
    required this.hearTokens,
  });
}

/// Beyond this the Sa message takes its stronger form.
const double _strongShiftThresholdCents = 40.0;

/// A low/high fix at or below this is "a little low/high"; beyond it the
/// plain form ("was high", as in the teacher's worked example at +67c).
const double _littleTierCents = 50.0;

/// A sung note with fewer voiced points than this is too short to judge.
const int _minPointsToJudge = 8;

/// A wrong note is named only when its median sits within this of a real
/// degree outside the raga.
const double _wrongNoteNamingBandCents = 35.0;

/// A swara counts as covered only with at least this many voiced points.
/// Ghost readings fill a bucket with only a handful of points (8, 11, 12
/// observed on real takes) while a genuinely sung note carries 23 or
/// more — a starting hypothesis, tunable at §6.
const int _minPointsToCover = 15;

/// The twelve chromatic degrees, in semitone order from Sa, with their
/// swara names. Used only to name a clear raga-rule break (rule 5).
const List<String> _chromaticSwaraNames = [
  'Sa', // 0
  'komal Re', // 100
  'Re', // 200
  'komal Ga', // 300
  'Ga', // 400
  'Ma', // 500
  'teevra Ma', // 600
  'Pa', // 700
  'komal Dha', // 800
  'Dha', // 900
  'komal Ni', // 1000
  'Ni', // 1100
];

/// Map a per-swara diagnosis to one feedback card, per the teacher's rules.
///
/// [diagnosis] is the list [diagnoseSwara] produces, in table order.
/// [table] is the raga's swara table, needed to place a wrong note on the
/// chromatic scale for rule-5 naming.
FeedbackCardContent mapDiagnosisToFeedback(
  List<SwaraDiagnosis> diagnosis,
  RagaSwaraTable table,
) {
  assert(diagnosis.isNotEmpty, 'mapDiagnosisToFeedback needs a diagnosis');

  final sung = diagnosis
      .where((d) => d.status != SwaraDiagnosis.statusNotSung)
      .toList();

  // 1. Uniform shift (rule 1): the take's median deviation, over all
  // sung notes. notSung is excluded — its 0.0 deviation is a
  // placeholder, not a measurement. Wrong notes are INCLUDED: a wrong
  // note is judged against the stored Sa, which is exactly what the
  // shift check questions — a take sung everything 80c low would
  // otherwise diagnose every note as wrong and never get its one Sa
  // message. The shift fires when it explains the errors: the median
  // itself sits outside the in-tune band, and removing the shift
  // leaves at most one note still outside the band. That one leftover
  // is not named here — the retry names it if it is still off.
  // (The old 30c threshold and 50c spread check are gone: the shift
  // is decided by the band alone, so the 25–30c gap cannot recur.)
  // And Sa itself must have moved (rule 7: "If Sa itself was off, that
  // is the message" — which implies the opposite too). If Sa was in
  // tune and only the other notes sagged, the saved Sa is fine and the
  // take is a per-note fix, not a shift: firing the shift card there
  // would send the student to re-check Sa and save a wrong one.
  if (sung.isNotEmpty) {
    final shift = takeShiftCents(diagnosis);
    final leftover = sung
        .where(
          (d) =>
              (d.medianDeviationCents - shift).abs() >
              inTuneBandCents + _bandEps,
        )
        .length;
    final sa = sung.where((d) => d.swara == 'Sa').toList();
    final saMoved = sa.isNotEmpty &&
        (sa.first.medianDeviationCents - shift).abs() <=
            inTuneBandCents + _bandEps;
    if (shift.abs() > inTuneBandCents + _bandEps &&
        leftover <= 1 &&
        saMoved) {
      final direction = shift > 0 ? 'high' : 'low';
      final strong = shift.abs() > _strongShiftThresholdCents;
      final fix = strong
          ? 'Everything sounds $direction against your saved Sa — your saved Sa is probably off. Re-check it from Profile before your next take.'
          : 'Everything sounds a little $direction against your saved Sa. Your saved Sa might be a touch off — re-check it from Profile and sing again.';
      // The shape line is the honest praise for a shift — the intervals
      // were right, only the Sa moved. It does not hold when a note also
      // went wrong, so then fall back to the usual reinforcement.
      final hasWrongNote = sung.any(
        (d) => d.status == SwaraDiagnosis.statusWrongNote,
      );
      final reinforcement = hasWrongNote
          ? _reinforcementFor(diagnosis, null)
          : 'The shape of your scale was right — every note moved together.';
      return FeedbackCardContent(
        kind: FeedbackKind.shift,
        fix: fix,
        reinforcement: reinforcement,
        hearTokens: const [],
      );
    }
  }

  // 2. Off notes (Vishal's decision, 2026-11-28): the fix names ALL
  // off notes, not only the worst. The teacher's one-fix-per-take
  // (rule 3) is set aside for the fix list; the shift branch above
  // still gives one Sa message, and the praise is still one thing.
  // In-tune and notSung notes are never in the list.
  final offNotes = sung
      .where(
        (d) =>
            d.status == SwaraDiagnosis.statusWrongNote ||
            d.status == SwaraDiagnosis.statusFlat ||
            d.status == SwaraDiagnosis.statusSharp,
      )
      .toList();

  if (offNotes.isNotEmpty) {
    // The Listen target, by the existing priority (rule 2): the worst
    // wrong note by |deviation|, else the worst low/high by |deviation|.
    final wrongNotes = offNotes
        .where((d) => d.status == SwaraDiagnosis.statusWrongNote)
        .toList();
    final worst = wrongNotes.isNotEmpty
        ? _worstByAbsDev(wrongNotes)
        : _worstByAbsDev(offNotes);

    // Too short to judge (rule 2 exception): never a tuning verdict on
    // a note with too few points — ask them to hold it longer instead.
    if (worst.pointCount < _minPointsToJudge) {
      return FeedbackCardContent(
        kind: FeedbackKind.length,
        fix:
            'Hold your ${worst.swara} a little longer — it was too short to judge.',
        reinforcement: _reinforcementFor(diagnosis, worst.swara),
        hearTokens: ['Sa', worst.swara],
      );
    }

    // One off note: the existing single-note fix, byte-identical.
    if (offNotes.length == 1) {
      final candidate = offNotes.first;
      if (candidate.status == SwaraDiagnosis.statusWrongNote) {
        final named = _ruleBreakName(candidate, table);
        final direction = candidate.medianDeviationCents < 0 ? 'down' : 'up';
        final fix = named != null
            ? 'That went $direction to $named — ${table.ragaName} doesn\'t use $named. Listen (Sa… ${candidate.swara}) and sing it again.'
            : 'One note landed outside the raga — listen (Sa… ${candidate.swara}) and sing it again.';
        return FeedbackCardContent(
          kind: FeedbackKind.wrongNote,
          fix: fix,
          reinforcement: _reinforcementFor(diagnosis, candidate.swara),
          hearTokens: ['Sa', candidate.swara],
        );
      }
      // Tuning fix (rule 4): "a little low/high" up to 50c, plain beyond.
      final direction = candidate.medianDeviationCents < 0 ? 'low' : 'high';
      final little = candidate.medianDeviationCents.abs() <= _littleTierCents;
      final fix = little
          ? 'Your ${candidate.swara} was a little $direction. Listen (Sa… ${candidate.swara}) and sing it again.'
          : 'Your ${candidate.swara} was $direction. Listen (Sa… ${candidate.swara}) and sing it again.';
      return FeedbackCardContent(
        kind: FeedbackKind.tuning,
        fix: fix,
        reinforcement: _reinforcementFor(diagnosis, candidate.swara),
        hearTokens: ['Sa', candidate.swara],
      );
    }

    // Several off notes: one clause per note, in table order, joined
    // with commas + "and" (clauses after the first are lowercased so
    // the list reads as one sentence), with a single Listen for the
    // worst note. The kind follows the worst note, as before.
    final clauses = <String>[];
    for (var i = 0; i < offNotes.length; i++) {
      var clause = _offNoteClause(offNotes[i], table);
      if (i > 0) {
        clause = clause[0].toLowerCase() + clause.substring(1);
      }
      clauses.add(clause);
    }
    return FeedbackCardContent(
      kind: wrongNotes.isNotEmpty
          ? FeedbackKind.wrongNote
          : FeedbackKind.tuning,
      fix:
          '${_joinNames(clauses)}. Listen (Sa… ${worst.swara}) and sing it again.',
      reinforcement: _reinforcementFor(diagnosis, worst.swara),
      hearTokens: ['Sa', worst.swara],
    );
  }

  // 3. No wrong note and nothing off-tune: a note sung too briefly.
  final shortNotes = sung
      .where((d) => d.pointCount < _minPointsToJudge)
      .toList();
  if (shortNotes.isNotEmpty) {
    shortNotes.sort((a, b) => a.pointCount.compareTo(b.pointCount));
    final shortest = shortNotes.first;
    return FeedbackCardContent(
      kind: FeedbackKind.length,
      fix:
          'Hold your ${shortest.swara} a little longer — it was too short to judge.',
      reinforcement: _reinforcementFor(diagnosis, shortest.swara),
      hearTokens: ['Sa', shortest.swara],
    );
  }

  // 4. A note not sung at all. Not in the teacher's priority list; ranked
  // lowest here because a skipped note is a line problem, not a tuning
  // one, and the retry covers it.
  final missing = diagnosis
      .where((d) => d.status == SwaraDiagnosis.statusNotSung)
      .toList();
  if (missing.isNotEmpty) {
    final first = missing.first;
    return FeedbackCardContent(
      kind: FeedbackKind.notSung,
      fix:
          'You didn\'t sing ${first.swara} this time — listen (Sa… ${first.swara}) and try it again.',
      reinforcement: _reinforcementFor(diagnosis, first.swara),
      hearTokens: ['Sa', first.swara],
    );
  }

  // 5. Everything in tune.
  return const FeedbackCardContent(
    kind: FeedbackKind.allInTune,
    fix: null,
    reinforcement:
        'Every note was in tune. Sing it once more to make it stick.',
    hearTokens: [],
  );
}

/// The one thing that went well (rule 3): the in-tune notes by name, or —
/// when nothing is fully in tune — the closest sung note. Null when there
/// is no other sung note to praise.
String? _reinforcementFor(
  List<SwaraDiagnosis> diagnosis,
  String? excludeSwara,
) {
  final inTune = diagnosis
      .where(
        (d) =>
            d.status == SwaraDiagnosis.statusInTune &&
            d.swara != excludeSwara,
      )
      .map((d) => d.swara)
      .toList();
  if (inTune.isNotEmpty) {
    final names = _joinNames(inTune);
    return '$names ${inTune.length == 1 ? 'was' : 'were'} right in tune.';
  }
  final sung = diagnosis
      .where(
        (d) =>
            d.status != SwaraDiagnosis.statusNotSung &&
            d.swara != excludeSwara,
      )
      .toList();
  if (sung.isEmpty) return null;
  sung.sort(
    (a, b) => a.medianDeviationCents
        .abs()
        .compareTo(b.medianDeviationCents.abs()),
  );
  return 'Your ${sung.first.swara} was closest — nearly there.';
}

/// One clause of the multi-note fix, reusing the single-note wording:
/// a named wrong note as "That went {up/down} to {name} — {raga} doesn't use
/// {name}", an unnamed wrong note as "Your {swara} landed outside the
/// raga" (the existing unnamed sentence, with the swara named so the
/// list says which note), a low/high note as "Your {swara} was
/// [a little] low/high" (the 50c "a little" tier, as in the single-note
/// fix).
String _offNoteClause(SwaraDiagnosis d, RagaSwaraTable table) {
  if (d.status == SwaraDiagnosis.statusWrongNote) {
    final named = _ruleBreakName(d, table);
    if (named != null) {
      final direction = d.medianDeviationCents < 0 ? 'down' : 'up';
      return 'That went $direction to $named — ${table.ragaName} doesn\'t use $named';
    }
    return 'Your ${d.swara} landed outside the raga';
  }
  final direction = d.medianDeviationCents < 0 ? 'low' : 'high';
  final little = d.medianDeviationCents.abs() <= _littleTierCents;
  return little
      ? 'Your ${d.swara} was a little $direction'
      : 'Your ${d.swara} was $direction';
}

/// Name a wrong note only when it is a clear raga-rule break (rule 5):
/// its median sits within [_wrongNoteNamingBandCents] of a real degree
/// that is outside the raga. Otherwise null (unnamed — the Hear sound
/// carries the correction).
String? _ruleBreakName(SwaraDiagnosis wrongNote, RagaSwaraTable table) {
  final center = _centerOrNull(table, wrongNote.swara);
  if (center == null) return null;
  final absolute =
      ((center + wrongNote.medianDeviationCents) % 1200 + 1200) % 1200;
  var bestIndex = 0;
  var bestDist = double.infinity;
  for (var i = 0; i < 12; i++) {
    final degreeCents = i * 100.0;
    var dist = (absolute - degreeCents).abs();
    if (dist > 600) dist = 1200 - dist;
    if (dist < bestDist) {
      bestDist = dist;
      bestIndex = i;
    }
  }
  if (bestDist > _wrongNoteNamingBandCents) return null;
  final degreeCents = bestIndex * 100.0;
  if (table.swaras.any((s) => s.cents == degreeCents)) return null;
  return _chromaticSwaraNames[bestIndex];
}

double? _centerOrNull(RagaSwaraTable table, String swara) {
  for (final s in table.swaras) {
    if (s.name == swara) return s.cents;
  }
  return null;
}

SwaraDiagnosis _worstByAbsDev(List<SwaraDiagnosis> ds) {
  var worst = ds.first;
  for (final d in ds.skip(1)) {
    if (d.medianDeviationCents.abs() >
        worst.medianDeviationCents.abs()) {
      worst = d;
    }
  }
  return worst;
}

/// Epsilon for the in-tune band edges, matching diagnoseSwara's: a
/// deviation constructed at exactly the band edge comes back from the
/// Hz roundtrip a hair over or under, and the classification must not
/// hinge on the ninth decimal.
const double _bandEps = 1e-6;

/// The take's shift: the median deviation over all sung notes (notSung
/// excluded — its 0.0 is a placeholder; wrong notes included, see rule 1).
/// 0.0 when nothing was sung. One definition, used by the shift branch
/// and by [_bucketIdentities], so the coverage gate, foreign-note
/// naming and the shift card all agree on what the shift is.
double takeShiftCents(List<SwaraDiagnosis> diagnosis) {
  final sung = diagnosis
      .where((d) => d.status != SwaraDiagnosis.statusNotSung)
      .toList();
  return sung.isEmpty
      ? 0.0
      : _median(sung.map((d) => d.medianDeviationCents).toList());
}

double _median(List<double> values) {
  final sorted = List<double>.from(values)..sort();
  final mid = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[mid];
  return (sorted[mid - 1] + sorted[mid]) / 2;
}

String _joinNames(List<String> names) {
  if (names.length == 1) return names.first;
  if (names.length == 2) return '${names[0]} and ${names[1]}';
  return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// The shift-corrected identity of one diagnosis bucket: which
/// chromatic degree its pitch actually lands nearest, after removing
/// the take's overall shift. Shared by [isLineCovered] and
/// [foreignNoteNames] so the two never disagree about whether a bucket
/// is really its swara: a bucket whose pitch lands nearest a degree
/// outside the raga is a different note, not the line swara it was
/// bucketed as. (A wrong note sung properly fills a line bucket with
/// as many points as the right note — Ma sung fills Ga's bucket with
/// 101 points — so no point count can tell them apart; only the pitch
/// can.)
class _BucketIdentity {
  final SwaraDiagnosis diagnosis;

  /// Index into [_chromaticSwaraNames] (0..11) of the nearest degree,
  /// or null when the swara has no centre in the table.
  final int? nearestDegreeIndex;

  const _BucketIdentity(this.diagnosis, this.nearestDegreeIndex);
}

/// Classify every bucket of a take by its shift-corrected pitch.
/// The shift is [takeShiftCents] (the mapper's shift definition), so a
/// uniformly shifted take is judged against its own level, not against
/// absolute Sa. The nearest-degree loop is the [_ruleBreakName] shape:
/// octave-wrap distance, strict `<` in ascending order, ties to the
/// lowest degree.
List<_BucketIdentity> _bucketIdentities(
  List<SwaraDiagnosis> diagnosis,
  RagaSwaraTable table,
) {
  final shift = takeShiftCents(diagnosis);
  return diagnosis.map((d) {
    final center = _centerOrNull(table, d.swara);
    if (center == null) return _BucketIdentity(d, null);
    final absolute =
        ((center + (d.medianDeviationCents - shift)) % 1200 + 1200) % 1200;
    var bestIndex = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < 12; i++) {
      final degreeCents = i * 100.0;
      var dist = (absolute - degreeCents).abs();
      if (dist > 600) dist = 1200 - dist;
      if (dist < bestDist) {
        bestDist = dist;
        bestIndex = i;
      }
    }
    return _BucketIdentity(d, bestIndex);
  }).toList();
}

/// Line-coverage check (f-gap fix): did the take actually cover the
/// line's swaras?
///
/// A take of stray frames can leave a swara "sung" on a handful of
/// points (the notSung floor is only max(3, ceil(2% of voiced))), so a
/// non-line take can come back with a confident in-tune verdict. And a
/// wrong note sung properly fills a line bucket with as many points as
/// the right note — no point count can tell them apart. So a swara
/// counts only when its pitch, after removing the take's overall
/// shift, lands nearest one of the raga's own degrees: a bucket whose
/// pitch is really a different note does not count, however many
/// points it holds. Requires at least half the line's swaras (rounded
/// up): for the 5-note Bhopali line that is 3. An empty diagnosis is
/// not covered (never asserted — callers check coverage before mapping).
bool isLineCovered(List<SwaraDiagnosis> diagnosis, RagaSwaraTable table) {
  if (diagnosis.isEmpty) return false;
  final inTable = table.swaras.map((s) => s.name).toSet();
  final inRagaDegrees = table.swaras.map((s) => s.cents).toSet();
  var covered = 0;
  for (final identity in _bucketIdentities(diagnosis, table)) {
    final d = identity.diagnosis;
    final degree = identity.nearestDegreeIndex;
    if (inTable.contains(d.swara) &&
        d.status != SwaraDiagnosis.statusNotSung &&
        d.pointCount >= _minPointsToCover &&
        degree != null &&
        inRagaDegrees.contains(degree * 100.0)) {
      covered++;
    }
  }
  return covered >= (table.swaras.length + 1) ~/ 2;
}

/// Did the take sing every swara of the line, with enough points to
/// count? Unlike [isLineCovered], this does not ask whether each bucket
/// is really its swara — only whether it was sung at all, for at least
/// [_minPointsToCover] points. A table swara with no diagnosis entry
/// counts as not sung. Used with [isLineCovered] by the screen: a
/// genuine take has all five notes present with real points AND passes
/// coverage, so it still gets the mapper card even when some of its
/// buckets read as foreign notes (R1: Ga as Ma, Dha as komal Ni).
bool allLineNotesSung(List<SwaraDiagnosis> diagnosis, RagaSwaraTable table) {
  for (final swara in table.swaras) {
    final sung = diagnosis.any(
      (d) =>
          d.swara == swara.name &&
          d.status != SwaraDiagnosis.statusNotSung &&
          d.pointCount >= _minPointsToCover,
    );
    if (!sung) return false;
  }
  return true;
}

/// The foreign notes in a take, by name: buckets whose shift-corrected
/// pitch lands nearest a degree outside the raga, with enough points
/// to count. Ordered by pointCount descending (the most-sung foreign
/// note first), deduplicated — two buckets landing on the same degree
/// name it once. Empty when the take holds no substantial foreign
/// note. Uses the same classification as [isLineCovered], so the two
/// never disagree about whether a bucket is really its swara. A
/// notSung bucket holds no measured pitch (its 0.0 deviation is a
/// placeholder), so it can never be foreign.
List<String> foreignNoteNames(
  List<SwaraDiagnosis> diagnosis,
  RagaSwaraTable table,
) {
  final inRagaDegrees = table.swaras.map((s) => s.cents).toSet();
  final byName = <String, int>{};
  for (final identity in _bucketIdentities(diagnosis, table)) {
    final d = identity.diagnosis;
    final degree = identity.nearestDegreeIndex;
    if (d.status == SwaraDiagnosis.statusNotSung) continue;
    if (d.pointCount < _minPointsToCover) continue;
    if (degree == null) continue;
    if (inRagaDegrees.contains(degree * 100.0)) continue;
    final name = _chromaticSwaraNames[degree];
    final held = byName[name];
    if (held == null || d.pointCount > held) byName[name] = d.pointCount;
  }
  final ranked = byName.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return ranked.map((e) => e.key).toList();
}
