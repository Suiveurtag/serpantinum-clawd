// What happens while Clawd sleeps, pure: he turns over, talks in his sleep, or walks a few steps.
// Plain loops only: Qt's JS engine lacks some Array statics.
export const NAMES = ['blanket', 'sleepwalk'];   // what `play` can ask for

export const MUMBLES = ['five more minutes…', 'no, not the rate limit…', 'ctx 99%…', 'mmh… tokens…', 'just one more commit…', 'it compiled… zzz', 'regenerate… regenerate…', 'sudo make me a sandwich…', 'git blame… me?'];
export const BLANKET_MUMBLES = ['…where\'s my blanket', 'cold… blanket…', 'who took my blanket…'];

const TICK_MIN = 14000, TICK_MAX = 28000, TICK_LOW = 60000;

// 'roll' | 'talk' | 'walk' | '' (nothing). ctx = { sleptMs, now, last: {roll, talk, walk} ms, lowMotion, canWalk, hasRoll }
export function nextSleepEvent(rnd, ctx) {
  const c = ctx || {}, last = c.last || {}, now = c.now || 0;
  const ready = (key, cooldown) => now - (last[key] || 0) >= cooldown;
  const cands = [];
  if (c.hasRoll && ready('roll', 60000)) cands.push(['roll', 0.2]);
  if (ready('talk', 90000)) cands.push(['talk', 0.12]);
  if ((c.sleptMs || 0) >= 180000 && c.canWalk && !c.lowMotion && ready('walk', 900000)) cands.push(['walk', 0.03]);
  for (let i = 0; i < cands.length; i++) if (rnd() < cands[i][1]) return cands[i][0];
  return '';
}

export function tickMs(lowMotion, rnd) { return lowMotion ? TICK_LOW : Math.round(TICK_MIN + rnd() * (TICK_MAX - TICK_MIN)); }
