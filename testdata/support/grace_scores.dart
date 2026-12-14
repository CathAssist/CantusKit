// The performance follows the written repeats. Counts distinguish printed grace notes
// from performed attacks and guard against silently dropping either.
const graceScores = {
  'ave-maria': (
    bars: 17,
    printed: 6,
    played: 18,
    clefs: 1,
    micros: 234545455,
    attacks: 2326,
  ),
  'wiegenlied': (
    bars: 19,
    printed: 3,
    played: 6,
    clefs: 0,
    micros: 86400000,
    attacks: 454,
  ),
  'staendchen': (
    bars: 59,
    printed: 10,
    played: 18,
    clefs: 0,
    micros: 238064516,
    attacks: 1551,
  ),
  'fuer-elise': (
    bars: 106,
    printed: 3,
    played: 3,
    clefs: 5,
    micros: 156250000,
    attacks: 951,
  ),
};
