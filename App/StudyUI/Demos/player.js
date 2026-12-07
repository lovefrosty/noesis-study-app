'use strict';
const byId = id => document.getElementById(id);
const film = byId('film');
const motion = window.matchMedia('(prefers-reduced-motion: reduce)');
const lessons = window.demoLessons;
let lesson, step = 0, phase = 0, frames = true;
let busy = false;
const progress = new Map();
const native = window.webkit?.messageHandlers?.demoProgress;
function show(id, visible) { byId(id).hidden = !visible; }
function updateFrame() {
  const beat = lesson.beats[step];
  const stillPath = lesson.id + '/' + beat.still;
  if (byId('still').getAttribute('src') !== stillPath) byId('still').src = stillPath;
  byId('still').alt = ''; // The adjacent caption describes the diagram.
  byId('caption').textContent = (step + 1) + ' of ' + lesson.beats.length + ' · ' + beat.caption;
  byId('prev').disabled = step === 0;
  byId('next').disabled = step === lesson.beats.length - 1;
}
function display() {
  show('predict', phase === 0);
  show('explore', phase > 0);
  show('transfer', phase >= 2);
  show('compare', phase === 2);
  byId('answer').textContent = phase === 3 ? lesson.answer : '';
  show('answer', phase === 3);
  show('finish', phase === 1);
  const stills = frames || phase === 0;
  show('still', stills);
  show('film', !stills);
  show('prev', stills);
  show('next', stills);
  byId('mode').textContent = stills ? 'Use video' : 'Use still frames';
  updateFrame();
}
async function advance(to) {
  if (busy || to !== phase + 1) return;
  busy = true;
  byId('lessons').disabled = true;
  try {
    if (native) await native.postMessage({ action: 'save', id: lesson.id, phase: to });
    progress.set(lesson.id, to);
    phase = to;
    if (phase >= 2) film.pause();
    byId('message').textContent = '';
    display();
    (phase === 1 ? byId('mode') : phase === 2 ? byId('compare') : byId('answer')).scrollIntoView({block:'nearest'});
  } catch {
    byId('message').textContent = 'Your progress could not be saved. Tap again to retry.';
  } finally {
    busy = false;
    byId('lessons').disabled = false;
  }
}
function select(index) {
  film.pause();
  lesson = lessons[index];
  phase = progress.get(lesson.id) || 0;
  frames = motion.matches;
  step = 0;
  byId('title').textContent = lesson.title;
  byId('question').textContent = lesson.prediction;
  byId('followup').textContent = lesson.transfer;
  byId('message').textContent = '';
  film.poster = lesson.id + '/' + lesson.beats[0].still;
  film.src = lesson.id + '/animation.mp4';
  display();
}
byId('attempt').onclick = () => advance(1);
byId('finish').onclick = () => advance(2);
byId('compare').onclick = () => advance(3);
byId('mode').onclick = () => {
  film.pause();
  frames = !frames;
  if (!frames) film.currentTime = lesson.beats[step].start;
  display();
};
byId('prev').onclick = () => { if (step > 0) step--; updateFrame(); };
byId('next').onclick = () => { if (step < lesson.beats.length - 1) step++; updateFrame(); };
film.ontimeupdate = () => {
  if (frames || !lesson) return;
  step = lesson.beats.reduce((current, beat, i) => beat.start <= film.currentTime ? i : current, 0);
  updateFrame();
};
film.onended = () => { if (phase === 1) advance(2); };
film.onerror = () => {
  frames = true;
  display();
  byId('message').textContent = 'Video unavailable. You can follow the lesson frame by frame.';
};
motion.addEventListener('change', () => { if (motion.matches) { film.pause(); frames = true; display(); } });
document.addEventListener('visibilitychange', () => { if (document.hidden) film.pause(); });
async function start() {
  if (!lessons.length) { byId('message').textContent = 'No lessons in this build.'; return; }
  if (native) {
    try {
      const saved = await native.postMessage({action:'load'});
      for (const [id, phase] of Object.entries(saved)) progress.set(id, phase);
    } catch { byId('message').textContent = 'Could not open lesson progress. Reopen this page to retry.'; return; }
  }
  for (const [i, item] of lessons.entries()) byId('lessons').add(new Option(item.title, i));
  byId('lessons').onchange = event => select(Number(event.target.value));
  show('picker', lessons.length > 1);
  show('lessons', lessons.length > 1);
  select(0);
}
start();
