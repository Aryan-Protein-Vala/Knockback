(() => {
  'use strict';

  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const pad = document.querySelector('#pad');
  if (!pad) return;

  const get = id => document.getElementById(id);
  const replay = get('replay');
  const example = get('example');
  const clear = get('clear');
  const share = get('share');
  const shareLink = get('share-link');
  const hits = get('hits');
  const timeline = get('timeline');
  const help = get('tap-help');
  const sample = [0, 130, 440, 610];
  const maxTaps = 24;
  const maxTime = 8000;
  let offsets = [...sample];
  let began = null;
  let playing = false;
  let context;
  let playback = 0;
  let resumePending;
  let warnedAboutAudio = false;
  let lightTimer;
  let lastPulse = -Infinity;
  const tasks = new Set();
  const voices = new Set();

  const announce = text => { help.textContent = text; };

  function later(action, delay) {
    const task = setTimeout(() => {
      tasks.delete(task);
      action();
    }, delay);
    tasks.add(task);
  }

  function render() {
    const last = offsets.at(-1) ?? 0;
    const length = Math.max(1100, last + 125);
    const marks = offsets.map(offset => {
      const tick = document.createElement('i');
      tick.style.setProperty('--offset', `${offset / length * 100}%`);
      return tick;
    });
    hits.replaceChildren(...marks);
    const count = `${offsets.length} ${offsets.length === 1 ? 'tap' : 'taps'}`;
    get('tap-count').textContent = count;
    get('tap-time').textContent = `${last} ms`;
    timeline.setAttribute('aria-label', offsets.length > 0
      ? `${count}. Hits at ${offsets.join(', ')} milliseconds.`
      : 'No hits recorded.');
    replay.disabled = offsets.length === 0;
    clear.disabled = offsets.length === 0;
    share.disabled = offsets.length === 0;
    shareLink.hidden = true;
    replay.textContent = playing ? 'Stop replay' : 'Replay rhythm';
  }

  function pulse(index, x = 50, y = 46) {
    const tick = hits.children[index];
    tick?.classList.add('is-hit');
    setTimeout(() => tick?.classList.remove('is-hit'), 300);
    const now = performance.now();
    if (now - lastPulse < 345) return;
    lastPulse = now;
    if (!motion.matches) {
      const wave = document.createElement('span');
      wave.className = 'wave';
      wave.setAttribute('aria-hidden', 'true');
      wave.style.setProperty('--x', `${x}%`);
      wave.style.setProperty('--y', `${y}%`);
      pad.append(wave);
      wave.addEventListener('animationend', () => wave.remove(), { once: true });
      setTimeout(() => wave.remove(), 720);
    }
    pad.classList.add('is-pulse');
    clearTimeout(lightTimer);
    lightTimer = setTimeout(() => pad.classList.remove('is-pulse'), 300);
  }

  function readyAudio() {
    if (context?.state === 'running') return Promise.resolve(context);
    if (resumePending) return resumePending;

    const Audio = window.AudioContext || window.webkitAudioContext;
    if (!Audio) return Promise.resolve(null);

    try {
      context ??= new Audio();
      // Create or resume inside the pad/replay gesture. This also unlocks iOS browsers.
      const ready = context.resume().then(() => context.state === 'running' ? context : null, () => null);
      resumePending = new Promise(resolve => {
        const limit = setTimeout(() => resolve(null), 150);
        ready.then(device => {
          clearTimeout(limit);
          resolve(device);
        });
      }).finally(() => { resumePending = null; });
      return resumePending;
    } catch {
      return Promise.resolve(null);
    }
  }

  function noteMuted(text) {
    if (warnedAboutAudio) return;
    warnedAboutAudio = true;
    announce(`${text} Browser audio is unavailable.`);
  }

  function audioHit(output, at = output.currentTime) {
    const voice = output.createOscillator();
    const attack = output.createGain();
    const round = output.createOscillator();
    const low = output.createGain();
    voice.type = 'sine';
    voice.frequency.setValueAtTime(1180, at);
    voice.frequency.exponentialRampToValueAtTime(380, at + .055);
    round.frequency.setValueAtTime(155, at);
    round.frequency.exponentialRampToValueAtTime(96, at + .073);
    attack.gain.setValueAtTime(.0001, at);
    attack.gain.exponentialRampToValueAtTime(.11, at + .009);
    attack.gain.exponentialRampToValueAtTime(.0001, at + .075);
    low.gain.setValueAtTime(.0001, at);
    low.gain.exponentialRampToValueAtTime(.16, at + .013);
    low.gain.exponentialRampToValueAtTime(.0001, at + .082);
    for (const [tone, gain] of [[voice, attack], [round, low]]) {
      tone.connect(gain).connect(output.destination);
      voices.add(tone);
      tone.addEventListener('ended', () => {
        voices.delete(tone);
        tone.disconnect();
        gain.disconnect();
      }, { once: true });
      tone.start(at);
      tone.stop(at + .09);
    }
  }

  function silence() {
    for (const voice of voices) {
      try { voice.stop(); } catch {}
    }
    voices.clear();
  }

  function stop() {
    playback += 1;
    for (const task of tasks) clearTimeout(task);
    tasks.clear();
    silence();
    playing = false;
  }

  function record(event) {
    if (playing) stop();
    const now = performance.now();
    if (began === null || now - began > maxTime) {
      began = now;
      offsets = [];
    }
    if (offsets.length >= maxTaps) {
      announce('24 taps recorded. Replay or clear this rhythm.');
      render();
      return;
    }
    const gap = Math.round(now - began);
    if (offsets.length && gap - offsets.at(-1) < 35) return;
    offsets.push(gap);
    render();
    let x, y;
    if (event.detail > 0) {
      const rect = pad.getBoundingClientRect();
      x = (event.clientX - rect.left) * 100 / rect.width;
      y = (event.clientY - rect.top) * 100 / rect.height;
    }
    pulse(offsets.length - 1, x, y);
    announce(offsets.length === 1 ? 'Recording. Tap again or replay.' : `${offsets.length} taps recorded.`);
    const turn = playback;
    readyAudio().then(output => {
      if (turn !== playback || playing) return;
      if (output) audioHit(output);
      else noteMuted('Rhythm recorded.');
    });
  }

  pad.addEventListener('click', record);
  pad.addEventListener('keydown', event => {
    if (event.repeat && (event.code === 'Space' || event.code === 'Enter')) event.preventDefault();
  });

  replay.addEventListener('click', async () => {
    if (playing) {
      stop();
      render();
      announce('Replay stopped.');
      return;
    }
    if (!offsets.length) return;
    silence();
    const turn = ++playback;
    playing = true;
    began = null;
    render();
    const message = `Replaying ${offsets.length} ${offsets.length === 1 ? 'tap' : 'taps'}.`;
    announce(message);

    const output = await readyAudio();
    if (turn !== playback) return;
    const start = output ? output.currentTime + .04 : 0;
    offsets.forEach((offset, index) => {
      later(() => pulse(index), offset + 40);
      if (output) audioHit(output, start + offset / 1000);
    });
    if (!output) noteMuted(message);
    later(() => {
      playing = false;
      render();
      announce('Replay complete.');
    }, offsets.at(-1) + 350);
  });

  function load(values) {
    stop();
    began = null;
    offsets = [...values];
    render();
  }

  example.addEventListener('click', () => {
    load(sample);
    announce('Four-tap example loaded.');
  });
  clear.addEventListener('click', () => {
    load([]);
    announce('Rhythm cleared. Tap the pad to record.');
    pad.focus();
  });
  share.addEventListener('click', async () => {
    const link = new URL(location.href);
    link.searchParams.set('knock', offsets.join('.'));
    link.hash = 'play';
    try {
      await navigator.clipboard.writeText(link.href);
      announce('Rhythm link copied. Share it with a friend.');
    } catch {
      shareLink.value = link.href;
      shareLink.hidden = false;
      shareLink.focus();
      shareLink.select();
      announce('Copy the selected rhythm link.');
    }
  });

  function sharedRhythm() {
    const code = new URL(location.href).searchParams.get('knock');
    if (!code || !/^0(?:\.\d{1,4}){0,23}$/.test(code)) return null;
    const values = code.split('.').map(Number);
    return values.at(-1) <= maxTime && values.every((value, index) => index === 0 || value - values[index - 1] >= 35)
      ? values : null;
  }

  motion.addEventListener('change', () => {
    if (motion.matches) pad.querySelectorAll('.wave').forEach(wave => wave.remove());
  });
  for (const button of [pad, example, clear]) button.disabled = false;
  const received = sharedRhythm();
  if (received) {
    offsets = received;
    announce('A shared rhythm is loaded. Press Replay rhythm.');
  } else {
    announce('Four-tap example loaded.');
  }
  render();

  const chapters = [...document.querySelectorAll('nav a[href^="#"]')].map(link => [link, document.querySelector(link.hash)]);
  const mast = document.querySelector('.site-bar');
  let current;
  let frame;
  const orient = () => {
    frame = null;
    const line = (mast?.offsetHeight ?? 0) + 24;
    const reading = scrollY + innerHeight >= document.documentElement.scrollHeight - 2
      ? chapters.at(-1)
      : chapters.findLast(([, section]) => section?.getBoundingClientRect().top <= line);
    const next = reading?.[0];
    if (next === current) return;
    current?.removeAttribute('aria-current');
    next?.setAttribute('aria-current', 'location');
    current = next;
  };
  function queueOrientation() {
    frame ??= requestAnimationFrame(orient);
  }
  window.addEventListener('scroll', queueOrientation, { passive: true });
  window.addEventListener('resize', queueOrientation);
  orient();
})();
