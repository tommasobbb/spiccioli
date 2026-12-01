// Draws the Spiccioli app icon (the spicciolo falling onto a stack of coins) as SVG files.
// Usage: node render.mjs <outDir> (render.sh turns them into the app's PNGs: `make icon`).
// Coordinates are a 0–100 box rendered on a 1024 canvas.
import { writeFileSync } from "node:fs";
import { join } from "node:path";

const K = "#111", O = "#FF7A1A", L = "#C6F432", W = "#fff", D = "#D95F0B";
const CH = "#FFB27A", SW = "#9CD3FF", TG = "#FF8A80";

// A silhouette pass paints everything in one colour (for the drop shadow); gradients only in the main pass.
let pass = null;
let gradients = false;
const cc = (c) => (pass ? pass.c : c);
const ww = (w) => (pass ? w + pass.add : w);
const fl = (c, g) => (pass ? pass.c : gradients && g ? `url(#${g})` : c);

const ln = (d, w = 2.6, c = K) =>
  `<path d="${d}" fill="none" stroke="${cc(c)}" stroke-width="${ww(w)}" stroke-linecap="round" stroke-linejoin="round"/>`;
const hand = (x, y) =>
  `<circle cx="${x}" cy="${y}" r="3.3" fill="${cc(O)}" stroke="${cc(K)}" stroke-width="${ww(2)}"/>`;
const ellipse = (cx, cy, rx, ry, attrs) =>
  `<ellipse cx="${cx}" cy="${cy}" rx="${rx}" ry="${ry}" ${attrs}/>`;

function roundEye(x, y, r, pr, px, py) {
  return (
    `<circle cx="${x}" cy="${y}" r="${r}" fill="${W}" stroke="${K}" stroke-width="${r > 4.5 ? 1.8 : 1.5}"/>` +
    `<circle cx="${x + px}" cy="${y + py}" r="${pr}" fill="${K}"/>` +
    `<circle cx="${x + px + pr * 0.38}" cy="${y + py - pr * 0.42}" r="${pr * 0.36}" fill="${W}"/>`
  );
}

/** The scared-but-cute face, seen from the flank (head to the right). */
function face() {
  return (
    ellipse(-1.5, -6.8, 2.5, 1.3, `fill="${CH}"`) +
    ellipse(-1, 7.4, 3.6, 2, `fill="${CH}"`) +
    roundEye(5, -4.2, 3.9, 1.65, 0.32, -0.32) +
    roundEye(7.2, 2, 5.2, 2.2, 0.4, -0.4) +
    ln("M10.2 -9.2 Q12.6 -7.6 12.2 -4.8", 1.4) +
    ln("M14 -2.6 Q16.4 0.4 15.2 4.4", 1.8) +
    `<path d="M-3.5 -2.5 Q-13 -3.5 -12.5 1.5 Q-13 6.5 -3.5 5.5 Q-2 1.5 -3.5 -2.5Z" fill="${K}"/>` +
    ellipse(-9.5, 3.4, 2.4, 1.5, `fill="${TG}"`)
  );
}

/** The falling spicciolo: lying face up, seen from the side, feet left, arms right. */
function coin() {
  const rx = 25, ry = 12, h = 7;
  let s = ln("M-23 0 L-33 -6 L-36 -12") + ln("M6 -11 Q3 -21 10 -26") + hand(11, -28.5);
  s += ellipse(0, h, rx, ry, `fill="${fl(D, "cBand")}" stroke="${cc(K)}" stroke-width="${ww(3)}"`);
  s += `<rect x="${-rx}" y="0" width="${rx * 2}" height="${h}" fill="${fl(D, "cBand")}"/>`;
  if (!pass) {
    for (let x = -rx + 2.6; x <= rx - 2.6; x += 2.6) {
      const y1 = ry * Math.sqrt(1 - (x / rx) ** 2);
      s += `<path d="M${x.toFixed(2)} ${(y1 + 0.8).toFixed(2)} V${(y1 + h - 0.4).toFixed(2)}" stroke="${K}" stroke-opacity=".3" stroke-width=".9"/>`;
    }
  }
  s += `<path d="M${-rx} 0 V${h} M${rx} 0 V${h}" stroke="${cc(K)}" stroke-width="${ww(3)}"/>`;
  s += ellipse(0, 0, rx, ry, `fill="${fl(O, "cTop")}" stroke="${cc(K)}" stroke-width="${ww(3)}"`);
  if (!pass) {
    s += ellipse(0, 0, 20.5, 9.6, `fill="none" stroke="${D}" stroke-width="1.5" stroke-dasharray="1 2.8" stroke-linecap="round"`);
    s += ln("M7.5 -9.1 Q14.5 -8.2 18 -5", 2.2, "rgba(255,255,255,.85)");
    if (gradients) s += ln("M-13.75 6.6 Q-2.5 12.2 10 9.6", 1.2, "rgba(255,255,255,.45)");
    s += face();
  }
  s += ln("M-24 7 L-34 9 L-38 3") + ln("M24 3.5 Q36 7.5 40 1.5") + hand(41.5, -1);
  return `<g transform="translate(50 34) rotate(-10)">${s}</g>`;
}

/** One coin of the stack, seen slightly from above. */
function flat(y, c, key) {
  const cx = 50, rx = 26, ry = 8, h = 8, stroke = `stroke="${cc(K)}" stroke-width="${ww(3)}"`;
  let s =
    ellipse(cx, y + h, rx, ry, `fill="${fl(c, "s" + key)}" ${stroke}`) +
    `<rect x="${cx - rx}" y="${y}" width="${rx * 2}" height="${h}" fill="${fl(c, "s" + key)}"/>` +
    `<path d="M${cx - rx} ${y} V${y + h} M${cx + rx} ${y} V${y + h}" ${stroke}/>` +
    ellipse(cx, y, rx, ry, `fill="${fl(c, "t" + key)}" ${stroke}`);
  if (gradients && !pass) {
    s += ln(`M${cx - 16.1} ${y - 2.8} Q${cx - 9.1} ${y - 6.4} ${cx - 0.5} ${y - 6.2}`, 1.6, "rgba(255,255,255,.7)");
  }
  return s;
}

function scene() {
  let s = flat(78, W, "W") + flat(66, L, "L");
  if (!pass) {
    s += ellipse(50, 66, 17, 4.5, `fill="#000" fill-opacity=".2"`);
    s += `<path d="M30 8 L30 16" stroke="rgba(255,255,255,.9)" stroke-width="3.5" stroke-linecap="round"/>`;
  }
  s += coin();
  s += `<path d="M14 17 Q18 23 14 25 Q10 23 14 17Z" fill="${cc(SW)}" stroke="${cc(K)}" stroke-width="${ww(1.5)}"/>`;
  return s;
}

function linear(id, [a, b, c], vertical) {
  return (
    `<linearGradient id="${id}" x1="0" y1="0" x2="${vertical ? 0 : 1}" y2="${vertical ? 1 : 0}">` +
    `<stop offset="0" stop-color="${a}"/><stop offset=".45" stop-color="${b}"/><stop offset="1" stop-color="${c}"/></linearGradient>`
  );
}

function defs(background) {
  return (
    "<defs>" +
    linear("bgG", background, true) +
    linear("cTop", ["#FFB06B", "#FF8A33", "#F2690D"], true) +
    linear("cBand", ["#E8700F", "#C95608", "#9E4105"], true) +
    linear("sW", ["#C9D0E6", "#FFFFFF", "#B9C2DC"], false) +
    linear("tW", ["#FFFFFF", "#F7F8FD", "#EEF1FA"], true) +
    linear("sL", ["#9FCB1A", "#DCFF6E", "#94BB14"], false) +
    linear("tL", ["#E4FF8A", "#D2FA4E", "#C6F432"], true) +
    `<filter id="gray"><feColorMatrix type="saturate" values="0"/></filter>` +
    `<filter id="macShadow" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="1" stdDeviation="1.2" flood-color="#000" flood-opacity=".3"/></filter>` +
    "</defs>"
  );
}

/** Background plus the scene with its soft shadow, on the 0–100 square. */
function artwork(background) {
  pass = { c: "#000", add: 0 };
  gradients = false;
  const shadow = `<g transform="translate(0 3)" opacity=".24">${scene()}</g>`;
  pass = null;
  gradients = true;
  const main = scene();
  gradients = false;
  return (
    `<rect width="100" height="100" fill="url(#bgG)"/>` +
    `<g transform="translate(50 52) scale(.92) translate(-50 -52)">${shadow}${main}</g>`
  );
}

const COBALT = ["#4D66FF", "#2F4BFF", "#2236D6"];
const NIGHT = ["#232E78", "#141B4D", "#0B1036"];
const svg = (background, body) =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100">${defs(background)}${body}</svg>\n`;

const files = {
  "icon-light.svg": svg(COBALT, artwork(COBALT)),
  "icon-dark.svg": svg(NIGHT, artwork(NIGHT)),
  "icon-tinted.svg": svg(
    ["#000", "#000", "#000"],
    `<rect width="100" height="100" fill="#000"/><g filter="url(#gray)">${artwork(["#000", "#000", "#000"]).replace('<rect width="100" height="100" fill="url(#bgG)"/>', "")}</g>`,
  ),
  // macOS: the design inside an 824/1024 rounded square with a soft shadow, transparent around it.
  "icon-mac.svg": svg(
    COBALT,
    `<defs><clipPath id="macClip"><rect width="100" height="100" rx="22.5"/></clipPath></defs>` +
      `<g transform="translate(9.77 9.77) scale(.8047)">` +
      `<rect width="100" height="100" rx="22.5" fill="#2236D6" filter="url(#macShadow)"/>` +
      `<g clip-path="url(#macClip)">${artwork(COBALT)}</g></g>`,
  ),
};

const outDir = process.argv[2];
if (!outDir) throw new Error("usage: node render.mjs <outDir>");
for (const [name, content] of Object.entries(files)) writeFileSync(join(outDir, name), content);
console.log(`wrote ${Object.keys(files).join(", ")} to ${outDir}`);
