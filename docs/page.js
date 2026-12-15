const el = id => document.getElementById(id);
const wave = el('wave');
for (const [index, height] of [4,7,11,9,18,25,13,7,16,11,21,29,16,9,7,11,18,23,14,10,16,8,13,21,17,9,5,10,7,4].entries()) {
  const bar = document.createElement('i');
  bar.style.setProperty('--h', height + 'px');
  bar.style.setProperty('--delay', -(index * 0.17) + 's');
  wave.append(bar);
}

// A local illustration only. The page never captures audio or sends a prompt.
const play = el('play');
const sample = el('sample');
const phrase = sample.textContent;
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
let interval;
function finish(completed) {
  clearInterval(interval);
  interval = undefined;
  document.body.classList.remove('playing');
  sample.textContent = phrase;
  el('timer').textContent = '0:04';
  el('hint').textContent = 'Hold';
  el('suffix').textContent = 'to dictate';
  el('play-label').textContent = completed ? 'Replay demo' : 'Play demo';
  el('status').textContent = completed ? 'Demo complete. The prompt is pasted and ready to review.' : 'Demo stopped.';
}
play.hidden = false;
play.addEventListener('click', () => {
  if (interval) return finish(false);
  const start = performance.now();
  document.body.classList.add('playing');
  el('play-label').textContent = 'Stop demo';
  el('status').textContent = 'Simulated dictation. No microphone access.';
  function tick() {
    const seconds = (performance.now() - start) / 1000;
    if (seconds >= 6) return finish(true);
    const pasted = seconds >= 4.2;
    const words = phrase.split(' ');
    sample.textContent = pasted ? phrase : reduced.matches ? '' : words.slice(0, Math.floor(seconds * words.length / 4)).join(' ');
    el('timer').textContent = '0:0' + Math.floor(Math.min(seconds,4));
    el('hint').textContent = pasted ? 'Released' : 'Holding';
    el('suffix').textContent = pasted ? '· Pasted' : '· Speaking';
    document.body.classList.toggle('playing', !pasted);
  }
  tick();
  interval = setInterval(tick,100);
});

const copy = el('copy');
copy.hidden = false;
copy.addEventListener('click', async () => {
  const label = copy.querySelector('span');
  try {
    await navigator.clipboard.writeText(el('commands').textContent);
    label.textContent = 'Copied!';
  } catch {
    const selection = window.getSelection();
    selection.selectAllChildren(el('commands'));
    label.textContent = 'Press ⌘C';
  }
  setTimeout(() => { label.textContent = 'Copy'; }, 2200);
});
