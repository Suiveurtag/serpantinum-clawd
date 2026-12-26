// Clawd's dances to the music (ClawdPet's dance mode), pure: pick() chooses the next move for the beat.
// dance_in puts his headphones on, dance_out takes them off; every loop is 8 beats of 6 frames at 12 fps, so played at
// bpm / 120 (ClawdPet.beat, 0.6..1.6) its beats fall on the music's. They all start on the same downbeat, dance_in's last
// frame: the pet switches moves at the end of a loop, without a jump (scripts/clawd/activities/dance.py draws them).
export const IN = 'dance_in';
export const OUT = 'dance_out';
export const LOOPS = ['dance_bop', 'dance_shuffle', 'dance_disco', 'dance_hop', 'dance_spin', 'dance_rave', 'dance_break'];

// A slow song (under 100 BPM) is mostly nodding along; a fast one (over 140) jumping, glow sticks and breakdance.
const WEIGHT = {
  slow: { dance_bop: 5, dance_shuffle: 2, dance_disco: 2, dance_spin: 1, dance_hop: 0.5, dance_rave: 0.5, dance_break: 0.5 },
  mid: { dance_bop: 2, dance_shuffle: 2, dance_disco: 2, dance_hop: 2, dance_spin: 2, dance_rave: 2, dance_break: 1.5 },
  fast: { dance_bop: 0.5, dance_shuffle: 1.5, dance_disco: 1, dance_hop: 3, dance_spin: 1, dance_rave: 3, dance_break: 2 },
};

// The feel of a playback rate (1 = 120 BPM, or no beat found).
export function tempo(beat) {
  return beat < 0.83 ? 'slow' : beat > 1.17 ? 'fast' : 'mid';
}

// The next move for the beat (weighted), never `prev` again when there is another; `ok(name)` filters out those the manifest lacks.
// '' when there is none.
export function pick(beat, prev, rnd, ok) {
  const table = WEIGHT[tempo(beat)];
  const all = LOOPS.filter(n => !ok || ok(n)), names = all.length > 1 ? all.filter(n => n !== prev) : all;
  const total = names.reduce((a, n) => a + table[n], 0);
  let r = rnd() * total;
  for (const n of names) { r -= table[n]; if (r < 0) return n; }
  return names.length ? names[names.length - 1] : '';
}
