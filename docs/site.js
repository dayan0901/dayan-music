const project = 'dayan0901/dayan-music';
const root = document.documentElement;
const screen_ = document.getElementById('screen');
const pictures = {dayan: 'player'};

function wear(look) {
  const name = look[0].toUpperCase() + look.slice(1);
  root.dataset.look = look;
  screen_.src = `images/${pictures[look] ?? look}.webp`;
  screen_.alt = `The Dayan player in the look ${name}`;
  document.querySelector('meta[name=theme-color]').content =
    getComputedStyle(root).getPropertyValue('--flood').trim();
}

for (const input of document.querySelectorAll('input[name=look]')) {
  input.addEventListener('change', async () => {
    const picture = new Image();
    picture.src = `images/${pictures[input.value] ?? input.value}.webp`;
    await picture.decode().catch(() => {});
    const box = input.getBoundingClientRect();
    root.style.setProperty('--x', `${box.left + box.width / 2}px`);
    root.style.setProperty('--y', `${box.top + box.height / 2}px`);
    if (document.startViewTransition) document.startViewTransition(() => wear(input.value));
    else wear(input.value);
  });
}
// A browser may remember the choice when the page is loaded again.
wear(document.querySelector('input[name=look]:checked').value);

// The page itself holds an app, whose version is in the button. A release on
// GitHub is offered instead as soon as it is newer.
const own = document.querySelector('[data-download]').textContent.match(/[\d.]+/)[0];
const isNewer = (a, b) => a.localeCompare(b, 'en', {numeric: true}) > 0;

fetch(`https://api.github.com/repos/${project}/releases/latest`)
  .then((response) => (response.ok ? response.json() : Promise.reject()))
  .then((release) => {
    const app = release.assets.find((asset) => asset.name.endsWith('.apk'));
    if (!app) return;
    // From a title such as "Dayan 5.5", or else a file such as Dayan-5.5.0.apk.
    const find = (text) => text?.match(/\d+(\.\d+)+/)?.[0].replace(/^(\d+\.\d+)\.0$/, '$1');
    const version = find(release.name) ?? find(app.name) ?? '';
    if (!isNewer(version, own)) return;
    const size = Math.round(app.size / 1e6);
    for (const button of document.querySelectorAll('[data-download]')) {
      button.href = app.browser_download_url;
      button.textContent = `Download Dayan ${version}`.trim();
    }
    const facts = document.querySelector('[data-facts]');
    if (facts) facts.textContent = `Free, ${size} MB, for phones and TVs with Android 7 or newer`;
  })
  .catch(() => {});

// On an iPhone the first button opens Dayan right away.
if (/iPhone|iPad|iPod/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)) {
  const button = document.querySelector('.get [data-download]');
  button.removeAttribute('data-download');
  button.href = 'iphone/';
  button.textContent = 'Get Dayan for iPhone';
  const facts = document.querySelector('[data-facts]');
  facts.removeAttribute('data-facts');
  facts.textContent = 'Free, no App Store and no account';
  document.querySelector('[data-other]').remove();
}

// Counts visits and taps on Download, without cookies and without names.
const count = (path, title, more = {}) => {
  const note = new URLSearchParams({p: path, t: title, ...more, rnd: Math.random().toString(36).slice(2)});
  fetch(`https://dayan-music.goatcounter.com/count?${note}`, {mode: 'no-cors', keepalive: true, credentials: 'omit'})
    .catch(() => {});
};
if (location.hostname === 'dayan0901.github.io') {
  count('/website', 'Website');
  for (const button of document.querySelectorAll('[data-download]')) {
    button.addEventListener('click', () => count('download', 'Download', {e: 'true'}));
  }
}
