// Render the app icon + splash PNGs from their SVG sources (design/*.svg).
// Runs in CI after `npm ci` — the repo stores artwork as text only, and the
// asset catalog needs real PNGs. Uses @resvg/resvg-js (prebuilt binaries):
// no system packages required on the runner. (The previous ImageMagick step
// failed on macos-latest: `magick: command not found` — run 46943987774.)
import { Resvg } from '@resvg/resvg-js';
import { readFileSync, writeFileSync, copyFileSync } from 'node:fs';

function render(svgPath, width, outPath) {
  const svg = readFileSync(svgPath, 'utf8');
  const resvg = new Resvg(svg, { fitTo: { mode: 'width', value: width } });
  const png = resvg.render().asPng();
  writeFileSync(outPath, png);
  console.log(`${svgPath} -> ${outPath} (${png.length} bytes)`);
}

const iconOut =
  'ios/App/App/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png';
render('design/icon.svg', 1024, iconOut);

const splashDir = 'ios/App/App/Assets.xcassets/Splash.imageset';
const splashOut = `${splashDir}/splash-2732x2732.png`;
render('design/splash.svg', 2732, splashOut);
copyFileSync(splashOut, `${splashDir}/splash-2732x2732-1.png`);
copyFileSync(splashOut, `${splashDir}/splash-2732x2732-2.png`);
console.log('splash copies written');
