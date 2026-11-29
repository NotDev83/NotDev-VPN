import { readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { Resvg } from '@resvg/resvg-js';

const root = resolve(import.meta.dirname, '..');
const appSource = resolve(root, 'images/icon/NotDev-Icon.svg');
const traySource = resolve(root, 'images/icon/tray.svg');
const appOutput = resolve(root, 'images/icon/NotDev-Icon.png');
const trayOutput = resolve(root, 'images/icon/tray.png');
const legacyFlutterOutput = resolve(root, 'assets/icons/ic_stat_vpn.png');

function render(source, output) {
  const svg = readFileSync(source, 'utf8');
  const rendered = new Resvg(svg, {
    fitTo: { mode: 'width', value: 1024 },
  }).render();
  const png = rendered.asPng();
  writeFileSync(output, png);
  return png;
}

const appPng = render(appSource, appOutput);
render(traySource, trayOutput);
writeFileSync(legacyFlutterOutput, appPng);
console.log(`Rendered transparent NotDev app icon: ${appOutput}`);
console.log(`Rendered transparent NotDev tray icon: ${trayOutput}`);
