// Copies the brand logo files and the Lucide icons this video uses into assets.js,
// unmodified apart from stripping provenance metadata, so the page can inline them.
const fs = require('fs');
const path = require('path');
const root = path.resolve(__dirname, '../../..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8').replace(/<metadata>[\s\S]*?<\/metadata>/g, '');
const icons = {};
for (const name of ['calendar-plus', 'check', 'circle-check', 'map-pin', 'clock', 'history', 'chevron-right']) {
  icons[name] = read(`assets/icons/${name}.svg`).replace(/^[\s\S]*?<svg[^>]*>|<\/svg>\s*$/g, '').trim();
}
const brand = {
  lockup: read('assets/brand/logo-lockup.svg').trim(),
  mark: read('assets/brand/logo-mark.svg').trim(),
};
fs.writeFileSync(path.join(__dirname, 'assets.js'),
  `window.ICONS=${JSON.stringify(icons)};\nwindow.BRAND=${JSON.stringify(brand)};\n`);
console.log('assets.js written');
