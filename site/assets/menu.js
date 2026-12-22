// Menu on small screens, and the download for this device first.
(() => {
  const menu = document.querySelector('.menu');
  const nav = document.getElementById('nav');
  document.documentElement.classList.add('js');
  menu.hidden = false;
  const set = (open) => {
    menu.setAttribute('aria-expanded', String(open));
    menu.textContent = open ? 'Close' : 'Menu';
    nav.classList.toggle('open', open);
  };
  menu.addEventListener('click', () => set(menu.getAttribute('aria-expanded') !== 'true'));
  nav.addEventListener('click', () => set(false));
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && nav.classList.contains('open')) { set(false); menu.focus(); }
  });
  const ua = navigator.userAgent;
  const os = /iPhone|iPad/.test(ua) ? '' : /Android/.test(ua) ? 'android' : /Windows/.test(ua) ? 'windows' : /Mac OS/.test(ua) ? 'mac' : /Linux/.test(ua) ? 'linux' : '';
  const mine = os && document.querySelector(`.get [data-os="${os}"]`);
  if (mine) {
    mine.classList.add('mine');
    mine.querySelector('h3').textContent += ' (this device)';
    mine.parentNode.prepend(mine);
  }
})();
