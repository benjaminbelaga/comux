// Copy buttons, reveal on scroll and example countdowns. The page is complete without this file.
(() => {
  const said = document.getElementById('said');
  document.querySelectorAll('.copy').forEach(button => {
    button.hidden = false;
    button.addEventListener('click', async () => {
      const source = document.getElementById(button.dataset.copy);
      try {
        await navigator.clipboard.writeText(source.textContent.trim());
        button.textContent = 'Copied';
        said.textContent = 'Install command copied';
      } catch {
        getSelection().selectAllChildren(source);
        button.textContent = 'Press ⌘C';
        said.textContent = 'Command selected, press Command C';
      }
      setTimeout(() => { button.textContent = 'Copy'; said.textContent = ''; }, 2000);
    });
  });

  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;

  if ('IntersectionObserver' in window) {
    const seen = new IntersectionObserver(entries => entries.forEach(entry => {
      if (!entry.isIntersecting) return;
      entry.target.classList.remove('pre');
      seen.unobserve(entry.target);
    }), { rootMargin: '0px 0px -40px' });
    // Only what is still below the fold is hidden, so nothing on screen flashes.
    document.querySelectorAll('.rv').forEach(element => {
      if (element.getBoundingClientRect().top < innerHeight) return;
      element.classList.add('pre');
      seen.observe(element);
    });
  }

  const times = [...document.querySelectorAll('time[data-minutes]')];
  const start = Date.now();
  setInterval(() => times.forEach(time => {
    const left = Math.max(0, time.dataset.minutes * 60 - Math.floor((Date.now() - start) / 1000));
    const two = n => String(n).padStart(2, '0');
    time.textContent = `${Math.floor(left / 3600)}h ${two(Math.floor(left / 60) % 60)}m ${two(left % 60)}s`;
  }), 1000);
})();
