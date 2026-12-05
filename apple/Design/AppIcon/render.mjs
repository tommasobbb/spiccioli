// Draws the Spiccioli app icon ("s punto": a bold s whose full stop is a little coin) as SVG files.
// Usage: node render.mjs <outDir> (render.sh turns them into the app's PNGs: `make icon`).
// Coordinates are a 0–100 box rendered on a 1024 canvas.
import { writeFileSync } from "node:fs";
import { join } from "node:path";

// The "s" of Bricolage Grotesque (weight 800, optical size 80) at 80 units, centred on x 45,
// baseline at y 71, turned into an outline so the icon needs no font to render.
const S_PATH =
  "M45.60 72.12Q41.36 72.12 37.75 71.30Q34.15 70.47 31.50 68.71Q28.84 66.94 27.39 64.07Q25.95 61.19 26.02 57.16L36.98 55.56Q37.21 57.96 38.32 59.62Q39.43 61.27 41.37 62.09Q43.31 62.91 46.09 62.91Q48.72 62.91 50.52 62.05Q52.32 61.19 52.32 59.24Q52.32 58.15 51.60 57.46Q50.89 56.76 49.11 56.16Q47.34 55.56 44.12 54.81Q40.25 53.85 37.01 52.84Q33.76 51.84 31.36 50.39Q28.96 48.95 27.67 46.77Q26.38 44.59 26.38 41.34Q26.38 37.03 28.69 33.98Q30.99 30.94 35.15 29.29Q39.30 27.64 44.83 27.64Q49.79 27.64 53.98 29.13Q58.17 30.62 60.66 33.88Q63.15 37.13 62.84 42.40L51.94 43.95Q52.06 41.75 51.11 40.17Q50.16 38.60 48.43 37.79Q46.71 36.98 44.28 36.98Q41.48 36.98 39.96 37.98Q38.43 38.97 38.43 40.50Q38.43 41.72 39.40 42.56Q40.36 43.40 42.36 43.99Q44.36 44.59 47.45 45.29Q50.26 45.86 53.24 46.74Q56.22 47.61 58.78 49.07Q61.33 50.54 62.91 52.92Q64.48 55.29 64.48 58.96Q64.48 62.94 62.30 65.92Q60.12 68.91 55.92 70.51Q51.72 72.12 45.60 72.12Z";

/** The full stop: a coin with an outline and a shine, like the mascot. */
function coin({ fill, edge, shine }) {
  const x = 77, y = 64, r = 10;
  return (
    `<circle cx="${x}" cy="${y}" r="${r}" fill="${fill}" stroke="${edge}" stroke-width="2.4"/>` +
    `<path d="M${x - r * 0.62} ${y - r * 0.1} A${r * 0.64} ${r * 0.64} 0 0 1 ${x - r * 0.2} ${y - r * 0.6}" ` +
    `fill="none" stroke="${shine}" stroke-width="1.8" stroke-linecap="round" stroke-opacity=".9"/>`
  );
}

/** Background plus the mark, on the 0–100 square. */
function artwork({ background, letter, ...dot }) {
  return `<rect width="100" height="100" fill="${background}"/><path d="${S_PATH}" fill="${letter}"/>${coin(dot)}`;
}

const LIGHT = { background: "#2F4BFF", letter: "#FFFFFF", fill: "#FF7A1A", edge: "#111111", shine: "#FFFFFF" };
// Dark: the app's night blue; the coin's ink outline turns lavender, or it vanishes.
const DARK = { background: "#16182B", letter: "#FFFFFF", fill: "#FF7A1A", edge: "#9AA1D6", shine: "#FFFFFF" };
// Tinted: grayscale on black, the system tints it by brightness (the s brightest).
const TINTED = { background: "#000000", letter: "#FFFFFF", fill: "#9A9A9A", edge: "#000000", shine: "#FFFFFF" };

const svg = (body) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100">${body}</svg>\n`;

const files = {
  "icon-light.svg": svg(artwork(LIGHT)),
  "icon-dark.svg": svg(artwork(DARK)),
  "icon-tinted.svg": svg(artwork(TINTED)),
  // macOS: the design inside an 824/1024 rounded square with a soft shadow, transparent around it.
  "icon-mac.svg": svg(
    `<defs><clipPath id="macClip"><rect width="100" height="100" rx="22.5"/></clipPath>` +
      `<filter id="macShadow" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="1" stdDeviation="1.2" flood-color="#000" flood-opacity=".3"/></filter></defs>` +
      `<g transform="translate(9.77 9.77) scale(.8047)">` +
      `<rect width="100" height="100" rx="22.5" fill="${LIGHT.background}" filter="url(#macShadow)"/>` +
      `<g clip-path="url(#macClip)">${artwork(LIGHT)}</g></g>`,
  ),
};

const outDir = process.argv[2];
if (!outDir) throw new Error("usage: node render.mjs <outDir>");
for (const [name, content] of Object.entries(files)) writeFileSync(join(outDir, name), content);
console.log(`wrote ${Object.keys(files).join(", ")} to ${outDir}`);
