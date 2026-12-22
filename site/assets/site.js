// The inbox on the home page: messages arrive plain, get sorted once, then the tabs filter them.
(() => {
  const list = document.querySelector('.msgs');
  if (!list) return;
  const items = [...list.children];
  const buttons = [...document.querySelectorAll('.tabs button')];
  const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (!calm) {
    items.forEach((li) => li.classList.add('raw'));
    items.forEach((li, i) => setTimeout(() => li.classList.remove('raw'), 700 + i * 260));
  }
  const show = (type) => {
    const before = new Map(items.filter((li) => !li.hidden).map((li) => [li, li.getBoundingClientRect().top]));
    items.forEach((li) => {
      li.classList.remove('raw');
      li.hidden = type !== 'all' && !li.classList.contains(type);
    });
    if (calm) return;
    items.filter((li) => !li.hidden).forEach((li) => {
      const from = before.has(li)
        ? { transform: `translateY(${before.get(li) - li.getBoundingClientRect().top}px)` }
        : { opacity: 0 };
      li.animate([from, { transform: 'none', opacity: 1 }], { duration: 280, easing: 'cubic-bezier(.2,.8,.2,1)' });
    });
  };
  document.querySelector('.tabs').hidden = false;
  buttons.forEach((b) => b.addEventListener('click', () => {
    buttons.forEach((o) => o.setAttribute('aria-pressed', String(o === b)));
    b.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    show(b.dataset.type);
  }));
})();
