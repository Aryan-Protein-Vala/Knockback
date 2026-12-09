(() => {
  'use strict';

  const gsap = window.gsap;
  if (!gsap) return;

  const root = document.documentElement;
  const motionQuery = gsap.matchMedia();
  const clamp = value => Math.max(0, Math.min(1, value));
  const ease = ratio => {
    // Invert the x component of the site's shared quartic CSS easing.
    let low = 0;
    let high = 1;
    for (let step = 0; step < 12; step += 1) {
      const time = (low + high) / 2;
      if (.75 * time + .25 * time ** 3 < ratio) low = time;
      else high = time;
    }
    return 1 - (1 - (low + high) / 2) ** 3;
  };

  motionQuery.add('(prefers-reduced-motion: no-preference)', () => {
    const signals = new AbortController();
    const { signal } = signals;
    const scene = document.querySelector('.echo');
    const stage = scene?.querySelector('.echo-frame');
    const rings = [...(scene?.querySelectorAll('.echo-waves i') ?? [])];
    const ticks = [...(scene?.querySelectorAll('.echo-trace i') ?? [])];
    const mast = document.querySelector('.site-bar');
    let frame;
    let lastProgress = -1;

    root.classList.add('motion-ready');

    if (performance.now() < 1_300 && window.scrollY < 20) {
      const intro = gsap.timeline({ defaults: { ease } });
      intro.fromTo('.hero-object img', { scale: 1.035 }, { scale: 1, duration: 1, clearProps: 'transform' });
      intro.fromTo('.hero-copy > *', { y: 12 }, { y: 0, duration: .6, stagger: .045, clearProps: 'transform' }, .12);
    }

    function paintScene() {
      frame = null;
      if (!stage) return;

      const rect = scene.getBoundingClientRect();
      if (rect.bottom < 0 || rect.top > innerHeight) return;

      const pinnedDistance = scene.offsetHeight - stage.offsetHeight;
      const progress = pinnedDistance > 1
        ? clamp(((mast?.offsetHeight ?? 0) - rect.top) / pinnedDistance)
        : clamp((innerHeight * .8 - rect.top) / (innerHeight * .75 + rect.height * .45));
      if (Math.abs(progress - lastProgress) < .001) return;
      lastProgress = progress;

      scene.style.setProperty('--camera-scale', (1.01 + progress * .20).toFixed(3));
      scene.style.setProperty('--copy-travel', `${(10 - 18 * progress).toFixed(2)}px`);

      // Three offset envelopes let the second contact read as a reply.
      const beats = [.04, .27, .44];
      rings.forEach((ring, index) => {
        const envelope = clamp((progress - beats[index]) / .49);
        const radius = .14 + envelope * 1.64;
        const alpha = envelope > 0 && envelope < 1 ? Math.sin(envelope * Math.PI) * .88 : .10;
        ring.style.setProperty('--wave-scale', radius.toFixed(3));
        ring.style.setProperty('--wave-alpha', alpha.toFixed(3));
      });
      ticks.forEach((tick, index) => {
        const beat = Math.max(0, 1 - Math.abs(progress - (.14 + index * .16)) * 9);
        tick.style.setProperty('--tick', (1 + beat * 1.08).toFixed(3));
      });
    }

    function queueScene() {
      frame ??= requestAnimationFrame(paintScene);
    }

    window.addEventListener('scroll', queueScene, { signal, passive: true });
    window.addEventListener('resize', queueScene, { signal, passive: true });
    queueScene();

    const lenis = window.Lenis && new window.Lenis({
      autoRaf: false,
      anchors: false,
      lerp: .10,
      smoothWheel: true,
      syncTouch: false,
      wheelMultiplier: 1,
      respectReducedMotion: true,
    });
    let driveScroll;

    if (lenis) {
      driveScroll = time => lenis.raf(time * 1_000);
      gsap.ticker.add(driveScroll);

      document.addEventListener('click', event => {
        const link = event.target.closest('a[href^="#"]');
        if (!link || link.classList.contains('skip') || event.defaultPrevented || event.button !== 0 ||
            event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;

        const hash = link.getAttribute('href');
        const section = document.getElementById(hash.slice(1));
        if (!section) return;

        event.preventDefault();
        if (location.hash !== hash) history.pushState(null, '', hash);

        const top = hash === '#top';
        const padding = parseFloat(getComputedStyle(root).scrollPaddingTop) || 0;
        const y = top ? 0 : section.getBoundingClientRect().top + scrollY - padding;

        // A focus or native scroll can move the page before Lenis receives its scroll event.
        lenis.resize();
        lenis.scrollTo(y, {
          duration: top ? .95 : .72,
          easing: ease,
          immediate: event.detail === 0 || Math.abs(y - scrollY) < 2,
          onComplete: () => {
            const focus = top ? mast?.querySelector('.wordmark') : section.querySelector('h2');
            if (focus && focus.tagName !== 'A') focus.setAttribute('tabindex', '-1');
            focus?.focus({ preventScroll: true });
          },
        });
      }, { signal });
    }

    return () => {
      signals.abort();
      if (frame !== undefined) cancelAnimationFrame(frame);
      if (driveScroll) gsap.ticker.remove(driveScroll);
      lenis?.destroy();
      root.classList.remove('motion-ready');
      scene?.removeAttribute('style');
      for (const item of [...rings, ...ticks]) item.removeAttribute('style');
    };
  });

  motionQuery.add('(prefers-reduced-motion: no-preference) and (hover: hover) and (pointer: fine) and (forced-colors: none)', () => {
    const lifecycle = new AbortController();
    const { signal } = lifecycle;
    const follower = document.createElement('span');
    follower.className = 'pointer-echo';
    follower.setAttribute('aria-hidden', 'true');
    follower.append(document.createElement('i'), document.createElement('b'));
    document.body.append(follower);
    root.classList.add('has-pointer');

    const moveX = gsap.quickTo(follower, 'x', { duration: .35, ease });
    const moveY = gsap.quickTo(follower, 'y', { duration: .35, ease });

    const hide = () => {
      follower.removeAttribute('data-visible');
      follower.removeAttribute('data-pressed');
    };

    document.addEventListener('pointermove', event => {
      if (event.pointerType === 'touch') return;
      const hovered = event.target.closest('[data-cursor]');
      const interactive = event.target.closest('a:not(.skip), button:enabled, summary');
      const state = hovered?.dataset.cursor ?? (interactive ? 'link' : 'idle');

      if (!follower.hasAttribute('data-visible')) {
        moveX(event.clientX, event.clientX);
        moveY(event.clientY, event.clientY);
        follower.setAttribute('data-visible', '');
      } else {
        moveX(event.clientX);
        moveY(event.clientY);
      }
      if (follower.dataset.state !== state) follower.dataset.state = state;

      if (hovered && (state === 'glass' || state === 'tap')) {
        const rect = hovered.getBoundingClientRect();
        hovered.style.setProperty('--light-x', `${((event.clientX - rect.left) / rect.width * 100).toFixed(1)}%`);
        hovered.style.setProperty('--light-y', `${((event.clientY - rect.top) / rect.height * 100).toFixed(1)}%`);
      }
    }, { signal, passive: true });

    document.addEventListener('pointerdown', event => {
      if (event.pointerType !== 'touch') follower.setAttribute('data-pressed', '');
    }, { signal, passive: true });
    document.addEventListener('pointerup', () => follower.removeAttribute('data-pressed'), { signal, passive: true });
    document.addEventListener('pointercancel', hide, { signal });
    document.addEventListener('pointerout', event => { if (!event.relatedTarget) hide(); }, { signal });
    document.addEventListener('keydown', hide, { signal });
    window.addEventListener('blur', hide, { signal });

    return () => {
      lifecycle.abort();
      root.classList.remove('has-pointer');
      follower.remove();
    };
  });
})();
