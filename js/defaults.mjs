// Every setting and its default (ClawdSettings.qml shows them, Clawd.qml reads them).
export const SETTINGS = {
  awake: true, scale: 4, speed: 'normal', sleep: 5, lowMotion: false, catboy: false, christmas: false,
  world: true, follow: true, reactions: 'all',
  thoughts: 'full', effortColors: true, hooks: [],
  chat: false, chatProvider: 'codex', chatModel_api: '', chatUrl_api: '', chatModel_local: '', chatUrl_local: '',
};

// What the line above his head says while an agent works.
export const VERBS = ['Thinking', 'Pondering', 'Tinkering', 'Brewing', 'Puzzling', 'Wiggling', 'Stacking bits', 'Counting tokens', 'Juggling',
  'Scribbling', 'Doodling', 'Polishing', 'Kneading', 'Untangling', 'Rummaging', 'Percolating', 'Whittling', 'Sprouting', 'Simmering', 'Knitting',
  'Humming', 'Marinating', 'Assembling', 'Sorting pixels', 'Squinting', 'Pacing', 'Hopping along', 'Plotting', 'Fiddling', 'Warming up'];
