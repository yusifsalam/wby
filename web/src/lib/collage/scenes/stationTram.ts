import { cut, cutRect, tornRect } from "../paper";
import { type Layer, path, pencil, type Scene } from "../scene";
import {
  between,
  brush,
  cloudShape,
  hatch,
  n,
  type Pt,
  type Rnd,
  rng,
} from "../sketch";
import { at, note, scrap, skyline } from "./hero";

const W = 1200;
const H = 520;

// The tram is seen side on with its front turned a little toward us; its
// side recedes to a vanishing point far off to the left. Local x runs along
// the tram from its rear (0) to its front (L), h is height above the rail.
const VX = -2200;
const VY = 250;
const EYE = 220;
const SIDE_X = 2980;
const Z_REAR = 1.44;
const L = 1300;
const ROOF = 196;
const SECTIONS: [number, number][] = [
  [0, 360],
  [396, 800],
  [836, L],
];
const DOORS: [number, number][] = [
  [92, 182],
  [520, 610],
  [930, 1020],
];
const PANTO_X = 900;
// The front face, `WF` wide, recedes gently to the right.
const WF = 220;

// One loop of the scene in seconds, the same time the stylesheet gives every
// looping animation here: the tram stops at STOP, has its doors open between
// OPEN and SHUT, pulls away at LEAVE and is out of sight by GONE, while the
// drizzle turns to snow, settles, and thaws again.
const LOOP = 34;
const STOP = 8;
const OPEN: [number, number] = [8.4, 9.3];
const SHUT: [number, number] = [18.2, 19.1];
const LEAVE = 19.8;
const GONE = 27.8;
const SLEET: [number, number] = [11, 15.5];
const THAW: [number, number] = [28.5, 32.5];

function keyframes(name: string, stops: [number, string][]): string {
  const frames = stops.map(
    ([t, css]) => `${Math.round((t / LOOP) * 10000) / 100}%{${css}}`,
  );
  return `@keyframes ${name}{${frames.join("")}}`;
}

// A drift of settled snow lying on a ledge from `x` to `x + w`.
function drift(x: number, y: number, w: number, t = 3): string {
  return `M${n(x)} ${n(y)}C${n(x + w * 0.2)} ${n(y - t)} ${n(x + w * 0.8)} ${n(y - t)} ${n(x + w)} ${n(y)}Z`;
}

function settled(content: string): string {
  return `<g class="cl-settle">${content}</g>`;
}

function S(x: number): number {
  return 1 / (Z_REAR - ((Z_REAR - 1) * x) / L);
}

function Q(x: number, h: number): Pt {
  const s = S(x);
  return [VX + SIDE_X * s, VY + (EYE - h) * s];
}

function frontX(h: number): number {
  if (h < 24) return L - 6 * ((24 - h) / 12) ** 2;
  if (h <= 104) return L;
  return L - 34 * ((h - 104) / 92) ** 1.3;
}

function rearX(h: number): number {
  if (h < 24) return 6 * ((24 - h) / 12) ** 2;
  if (h <= 104) return 0;
  return 16 * ((h - 104) / 92) ** 1.3;
}

function F(f: number, h: number): Pt {
  const [bx, by] = Q(frontX(h), h);
  const t = f / WF;
  return [bx + f * 0.36, by + (VY - by) * 0.07 * t];
}

function d(points: Pt[]): string {
  return `M${points.map(([x, y]) => `${n(x)} ${n(y)}`).join("L")}Z`;
}

function seg(a: Pt, b: Pt): string {
  return `M${n(a[0])} ${n(a[1])}L${n(b[0])} ${n(b[1])}`;
}

// A shape on the tram's side between two lengths and heights, following the
// curve of the nose and tail where it reaches them.
function region(x0: number, x1: number, h0: number, h1: number): Pt[] {
  const rear = x0 <= 0;
  const front = x1 >= L;
  const steps = 10;
  const at = (h: number, side: "l" | "r") =>
    side === "r" ? (front ? frontX(h) : x1) : rear ? rearX(h) : x0;
  const pts: Pt[] = [];
  for (let i = 0; i <= steps; i++) {
    const h = h0 + ((h1 - h0) * i) / steps;
    pts.push([at(h, "r"), h]);
  }
  for (let i = steps; i >= 0; i--) {
    const h = h0 + ((h1 - h0) * i) / steps;
    pts.push([at(h, "l"), h]);
  }
  return pts;
}

// A rounded rectangle in some local frame, as points.
function rounded(
  x0: number,
  h0: number,
  x1: number,
  h1: number,
  rad: number,
): Pt[] {
  const k = Math.min(rad, (x1 - x0) / 2, (h1 - h0) / 2);
  const corner = (cx: number, ch: number, from: number): Pt[] =>
    Array.from({ length: 5 }, (_, i) => {
      const a = from + (i / 4) * (Math.PI / 2);
      return [cx + Math.cos(a) * k, ch + Math.sin(a) * k] as Pt;
    });
  return [
    ...corner(x1 - k, h1 - k, 0),
    ...corner(x0 + k, h1 - k, Math.PI / 2),
    ...corner(x0 + k, h0 + k, Math.PI),
    ...corner(x1 - k, h0 + k, (3 * Math.PI) / 2),
  ];
}

const side = (pts: Pt[]) => pts.map(([x, h]) => Q(x, h));
const face = (pts: Pt[]) => pts.map(([f, h]) => F(f, h));

// An SVG matrix that writes text flat on the tram's side or front at a
// local point, `ex` and `ey` the local axes on screen.
function frame(origin: Pt, ex: Pt, ey: Pt): string {
  return `matrix(${n4(ex[0] - origin[0])} ${n4(ex[1] - origin[1])} ${n4(origin[0] - ey[0])} ${n4(origin[1] - ey[1])} ${n(origin[0])} ${n(origin[1])})`;
}

function n4(v: number): string {
  return (Math.round(v * 1000) / 1000).toString();
}

function sky(): Layer {
  const r = rng(6101);
  const clouds = [
    [-40, -10, 420, 84],
    [500, -24, 480, 92],
    [860, 4, 400, 80],
  ]
    .map(([x, y, w, h], i) =>
      path(cut(cloudShape(x, y, w, h, rng(6110 + i), 6), r, 0.8), "rain-cloud"),
    )
    .join("");
  const svg = [
    `<rect class="f-dusk" x="0" y="0" width="${W}" height="${H}"/>`,
    path(
      tornRect(-10, -10, W + 20, 90, r, {
        amp: 6,
        torn: [false, false, true, false],
      }),
      "dusk-deep",
    ),
    clouds,
    path(
      tornRect(-10, 176, W + 20, 120, r, {
        amp: 5,
        step: 6,
        torn: [true, false, false, false],
      }),
      "dusk-glow",
      undefined,
      'opacity="0.8"',
    ),
    pencil(
      hatch(
        [
          [0, 96],
          [W, 96],
          [W, 180],
          [0, 180],
        ],
        r,
        { angle: -10, gap: 13, roughness: 0.6 },
      ),
      "dusk-deep",
      1.5,
      'opacity="0.55"',
    ),
  ].join("");
  return { x: 0, y: 0, w: W, h: H, svg, className: "cl-base" };
}

// A paper Advent star in a window.
function star(cx: number, cy: number, size: number, r: Rnd): string {
  const pts: Pt[] = [];
  for (let i = 0; i < 16; i++) {
    const a = (i / 16) * Math.PI * 2 - Math.PI / 2;
    const rad = i % 2 === 0 ? size : size * 0.45;
    pts.push([cx + rad * Math.cos(a), cy + rad * Math.sin(a)]);
  }
  return `<g class="cl-dangle" style="transform-origin:${n(cx)}px ${n(cy - size - 3)}px;--ssd:${n(between(r, 0, 2))}s">${[
    `<circle class="f-lamp" cx="${n(cx)}" cy="${n(cy)}" r="${n(size * 1.5)}" opacity="0.45"/>`,
    path(cut(pts, r, 0.2), "orange-soft"),
    `<circle class="f-sun" cx="${n(cx)}" cy="${n(cy)}" r="${n(size * 0.3)}"/>`,
  ].join("")}</g>`;
}

// A window with a stone surround, an arched head if `arch`, glazing bars,
// and a warm light behind it some of the time.
function stoneWindow(
  x: number,
  y: number,
  w: number,
  h: number,
  r: Rnd,
  arch = false,
  frameTone = "granite-dark",
): string {
  const lit = r() < 0.62;
  const pts: Pt[] = arch
    ? [
        [x, y + h],
        [x, y + w / 2],
        ...Array.from({ length: 7 }, (_, i) => {
          const a = Math.PI + (i / 6) * Math.PI;
          return [
            x + w / 2 + (Math.cos(a) * w) / 2,
            y + w / 2 + (Math.sin(a) * w) / 2,
          ] as Pt;
        }),
        [x + w, y + h],
      ]
    : [
        [x, y],
        [x + w, y],
        [x + w, y + h],
        [x, y + h],
      ];
  const grow = pts.map(
    ([px, py]) =>
      [
        px + (px < x + w / 2 ? -2.5 : 2.5),
        py + (py < y + h / 2 ? -2.5 : 2.5),
      ] as Pt,
  );
  const parts = [
    path(cut(grow, r, 0.3), frameTone),
    path(cut(pts, r, 0.3), lit ? "window" : "dusk-deep"),
    pencil(
      `M${n(x + w / 2)} ${n(y + (arch ? 2 : 0))}L${n(x + w / 2)} ${n(y + h)}M${n(x)} ${n(y + h * 0.42)}L${n(x + w)} ${n(y + h * 0.42)}`,
      frameTone,
      1.1,
    ),
    path(cutRect(x - 3, y + h, w + 6, 3, r, 0.2), frameTone),
  ];
  if (lit && r() < 0.22)
    parts.push(star(x + w / 2, y + h * 0.55, Math.min(7, w * 0.3), r));
  return parts.join("");
}

// The station clock tower: fluted red granite with a column of slit
// windows, under a stepped copper crown with clocks on its faces, little
// arched openings, a dome and a finial.
function tower(): Layer {
  const r = rng(6301);
  const x0 = 376;
  const x1 = 462;
  const sx = 480;
  const top = 128;
  const base = 460;
  const flutes = (
    a: number,
    b: number,
    from: number,
    to: number,
    gap: number,
  ) =>
    Array.from(
      { length: Math.floor((b - a) / gap) },
      (_, i) =>
        `M${n(a + gap / 2 + i * gap)} ${from}L${n(a + gap / 2 + i * gap)} ${to}`,
    ).join("");
  const clock = (cx: number, cy: number, rx: number, ry: number) =>
    [
      `<ellipse class="f-copper-dark" cx="${n(cx)}" cy="${n(cy)}" rx="${n(rx + 3)}" ry="${n(ry + 3)}"/>`,
      `<ellipse class="f-white" cx="${n(cx)}" cy="${n(cy)}" rx="${n(rx)}" ry="${n(ry)}"/>`,
      pencil(
        Array.from({ length: 12 }, (_, i) => {
          const a = (i / 12) * Math.PI * 2;
          const k = i % 3 === 0 ? 0.7 : 0.82;
          return seg(
            [cx + Math.cos(a) * rx * k, cy + Math.sin(a) * ry * k],
            [cx + Math.cos(a) * rx * 0.94, cy + Math.sin(a) * ry * 0.94],
          );
        }).join(""),
        "ink",
        rx > 10 ? 1.2 : 0.7,
      ),
    ].join("");
  const [cx, cy] = [419, 94];
  const crownSide = (
    y0: number,
    y1: number,
    xa: number,
    xb: number,
    lift: number,
  ) =>
    path(
      cut(
        [
          [xa, y0],
          [xb, y0 - lift],
          [xb, y1 - lift],
          [xa, y1],
        ],
        r,
        0.3,
      ),
      "copper-dark",
    );
  const arches = (
    xa: number,
    xb: number,
    y0: number,
    h: number,
    count: number,
  ) =>
    Array.from({ length: count }, (_, i) => {
      const w = ((xb - xa) / count) * 0.5;
      const x = xa + ((xb - xa) / count) * (i + 0.25);
      return path(
        d([
          [x, y0 + h],
          [x, y0 + w / 2],
          ...Array.from({ length: 5 }, (_, k) => {
            const a = Math.PI + (k / 4) * Math.PI;
            return [
              x + w / 2 + (Math.cos(a) * w) / 2,
              y0 + w / 2 + (Math.sin(a) * w) / 2,
            ] as Pt;
          }),
          [x + w, y0 + h],
        ]),
        "dusk-deep",
      );
    }).join("");
  const svg = [
    path(
      cut(
        [
          [x1, top],
          [sx, top - 6],
          [sx, base],
          [x1, base],
        ],
        r,
        0.4,
      ),
      "red-granite-dark",
    ),
    pencil(flutes(x1, sx, top, base, 4.5), "red-granite", 1, 'opacity="0.7"'),
    path(cutRect(x0, top, x1 - x0, base - top, r, 0.5), "red-granite"),
    pencil(
      flutes(x0, x0 + 14, top + 4, base, 3.5) +
        flutes(x1 - 14, x1, top + 4, base, 3.5),
      "red-granite-dark",
      1,
    ),
    pencil(
      flutes(x0 + 20, x1 - 20, top + 4, top + 40, 5),
      "red-granite-dark",
      0.9,
      'opacity="0.8"',
    ),
    path(cutRect(cx - 7, top + 48, 14, base - top - 48, r, 0.3), "dusk-deep"),
    pencil(
      Array.from(
        { length: 11 },
        (_, i) =>
          `M${cx - 7} ${top + 66 + i * 18}L${cx + 7} ${top + 66 + i * 18}`,
      ).join(""),
      "red-granite-dark",
      2,
    ),
    path(
      cutRect(x0 - 5, top - 10, x1 - x0 + 10, 12, r, 0.3),
      "red-granite-dark",
    ),
    pencil(flutes(x0 - 5, x1 + 5, top - 9, top, 3), "red-granite", 0.8),
    crownSide(top - 12, 70, 470, 488, 6),
    path(cutRect(370, 70, 100, top - 82, r, 0.4), "copper"),
    path(
      cutRect(370, 70, 10, top - 82, r, 0.2),
      "verdigris",
      undefined,
      'opacity="0.8"',
    ),
    pencil(flutes(372, 468, 72, 80, 6), "copper-dark", 1),
    `<circle class="f-lamp" cx="${cx}" cy="${cy}" r="27" opacity="0.32"/>`,
    clock(cx, cy, 19, 19),
    clock(479, cy - 3, 4.5, 16),
    pencil(seg([cx, cy], [cx + 7, cy + 9]), "ink", 2.4),
    `<g class="cl-clock-min" style="transform-origin:${cx}px ${cy}px">${pencil(seg([cx, cy], [cx + 9, cy - 13]), "ink", 1.6)}</g>`,
    `<circle class="f-ink" cx="${cx}" cy="${cy}" r="1.8"/>`,
    path(cutRect(366, 64, 108, 8, r, 0.3), "copper-dark"),
    ...[366, 466].map((x) =>
      path(
        d([
          [x, 64],
          [x + 4, 50],
          [x + 8, 64],
        ]),
        "copper",
      ),
    ),
    crownSide(64, 46, 458, 470, 4),
    path(cutRect(384, 46, 74, 18, r, 0.3), "copper"),
    arches(388, 454, 48, 14, 4),
    path(cutRect(380, 42, 82, 5, r, 0.2), "copper-dark"),
    crownSide(42, 30, 446, 455, 3),
    path(cutRect(396, 28, 50, 14, r, 0.3), "copper"),
    ...[408, 421, 434].map(
      (x) => `<circle class="f-dusk-deep" cx="${x}" cy="35" r="2.6"/>`,
    ),
    path(
      d([
        [394, 29],
        ...Array.from({ length: 9 }, (_, i) => {
          const a = Math.PI + (i / 8) * Math.PI;
          return [421 + Math.cos(a) * 27, 29 + Math.sin(a) * 16] as Pt;
        }),
        [448, 29],
      ]),
      "copper",
    ),
    path(
      d([
        [400, 26],
        [410, 17],
        [416, 16],
        [404, 27],
      ]),
      "verdigris",
      undefined,
      'opacity="0.8"',
    ),
    pencil(seg([421, 13], [421, -4]), "copper-dark", 2),
    `<circle class="f-copper-dark" cx="421" cy="4" r="3"/>`,
    settled(
      path(
        drift(367, 64.5, 106, 3.4) +
          drift(381, 42.5, 80, 2.8) +
          "M403 17.1Q421 7.6 439 17.1Q421 13.2 403 17.1Z",
        "frost",
      ),
    ),
  ].join("");
  return {
    x: 0,
    y: 0,
    w: W,
    h: H,
    svg: `<g transform="translate(473.5 -1) scale(0.75)">${svg}</g>`,
    enter: { delay: 0.55, y: 40, kind: "grow" },
  };
}

// One of the four granite lantern bearers by the main entrance: a
// square-shouldered giant in a long robe, holding a glowing globe in front
// of his chest.
function bearer(x: number, base: number, seed: number): string {
  const r = rng(seed);
  const top = base - 128;
  const robe: Pt[] = [
    [x - 20, top + 34],
    [x + 20, top + 34],
    [x + 23, top + 60],
    [x + 19, base - 18],
    [x - 19, base - 18],
    [x - 23, top + 60],
  ];
  const gy = top + 76;
  const arm = (dir: number) =>
    `M${x + dir * 20} ${top + 38}C${x + dir * 26} ${top + 52} ${x + dir * 25} ${top + 66} ${x + dir * 12} ${gy + 4}`;
  return [
    path(cutRect(x - 27, base - 21, 54, 6, r, 0.3), "granite"),
    path(cutRect(x - 24, base - 16, 48, 16, r, 0.3), "granite-dark"),
    path(cut(robe, r, 0.5), "granite"),
    path(
      cut(
        [
          [x + 9, top + 36],
          [x + 20, top + 34],
          [x + 23, top + 60],
          [x + 19, base - 18],
          [x + 9, base - 18],
        ],
        r,
        0.4,
      ),
      "granite-dark",
      undefined,
      'opacity="0.45"',
    ),
    pencil(
      [-12, -5, 2, 9]
        .map((dx) => `M${x + dx} ${gy + 16}L${x + dx * 1.15} ${base - 20}`)
        .join(""),
      "granite-dark",
      1.3,
    ),
    path(cutRect(x - 6, top + 28, 12, 8, r, 0.2), "granite"),
    path(d(rounded(x - 11, top + 6, x + 11, top + 33, 6)), "granite"),
    path(
      d([
        [x - 12, top + 18],
        [x - 12, top + 9],
        [x - 7, top + 3],
        [x + 7, top + 3],
        [x + 12, top + 9],
        [x + 12, top + 18],
        [x + 8, top + 14],
        [x - 8, top + 14],
      ]),
      "granite-dark",
    ),
    pencil(
      `M${x - 7} ${top + 19}L${x - 2} ${top + 19}M${x + 2} ${top + 19}L${x + 7} ${top + 19}M${x} ${top + 20}L${x + 1} ${top + 26}M${x - 3} ${top + 29}L${x + 3} ${top + 29}`,
      "ink",
      1.2,
      'opacity="0.6"',
    ),
    pencil(arm(-1) + arm(1), "granite-dark", 11),
    pencil(arm(-1) + arm(1), "granite", 7.5),
    `<circle class="f-lamp cl-lantern" cx="${x}" cy="${gy}" r="22" opacity="0.38" style="--ld:${n((seed % 4) * -1.7)}s"/>`,
    path(cutRect(x - 5, gy - 17, 10, 5, r, 0.2), "copper-dark"),
    `<circle class="f-lamp" cx="${x}" cy="${gy}" r="13"/>`,
    `<circle class="f-white" cx="${x - 4}" cy="${gy - 4}" r="3.5" opacity="0.75"/>`,
    `<ellipse class="f-granite" cx="${x - 12}" cy="${gy + 5}" rx="5" ry="4"/>`,
    `<ellipse class="f-granite" cx="${x + 12}" cy="${gy + 5}" rx="5" ry="4"/>`,
    pencil(d(robe).slice(0, -1), "ink", 1, 'opacity="0.35"'),
    settled(
      path(
        drift(x - 9, top + 4, 18, 4) +
          drift(x - 22, top + 35.5, 13, 3) +
          drift(x + 9, top + 35.5, 13, 3),
        "frost",
      ),
    ),
  ].join("");
}

// The main entrance on Rautatientori: the great arched window under the
// copper vault of the main hall, between ribbed granite piers, with the
// four lantern bearers either side of it.
function entrance(): Layer {
  const r = rng(6261);
  const base = 446;
  const ax = 1052;
  const half = 80;
  const spring = 252;
  const crown = 170;
  const arc = (grow: number, bottom: number): Pt[] => [
    [ax - half - grow, bottom],
    [ax - half - grow, spring],
    ...Array.from({ length: 17 }, (_, i) => {
      const a = Math.PI + (i / 16) * Math.PI;
      return [
        ax + Math.cos(a) * (half + grow),
        spring + Math.sin(a) * (spring - crown + grow),
      ] as Pt;
    }),
    [ax + half + grow, spring],
    [ax + half + grow, bottom],
  ];
  const glazing = [
    ...Array.from({ length: 9 }, (_, i) => {
      const x = ax - half + ((i + 1) * 2 * half) / 10;
      return `M${n(x)} ${crown - 6}L${n(x)} 384`;
    }),
    ...Array.from({ length: 9 }, (_, i) => {
      const y = 196 + i * 22;
      return `M${ax - half} ${y}L${ax + half} ${y}`;
    }),
  ].join("");
  const ribs = (x0: number, x1: number, y0: number, y1: number) =>
    Array.from({ length: Math.floor((x1 - x0) / 7) }, (_, i) => {
      const x = x0 + 3.5 + i * 7;
      return `M${n(x)} ${y0}L${n(x)} ${y1}`;
    }).join("");
  const fw = 230;
  const vault = (rx: number, ry: number): Pt[] => [
    [ax - rx, 160],
    ...Array.from({ length: 17 }, (_, i) => {
      const a = Math.PI + (i / 16) * Math.PI;
      return [ax + Math.cos(a) * rx, 160 + Math.sin(a) * ry] as Pt;
    }),
    [ax + rx, 160],
  ];
  const crest = Array.from({ length: 13 }, (_, i) => {
    const a = Math.PI * (1.2 + (0.6 * i) / 12);
    return [ax + Math.cos(a) * 221, 160 + Math.sin(a) * 75] as Pt;
  });
  const snow = [
    path(
      d([
        ...crest,
        ...crest
          .map(([x, y], i) => [x, y + 9 * Math.sin((Math.PI * i) / 12)] as Pt)
          .reverse(),
      ]),
      "frost",
      undefined,
      'opacity="0.9"',
    ),
    path(
      Array.from({ length: 12 }, (_, i) => {
        const x = ax - fw + 8 + i * 40;
        return (
          drift(x, 132.5, 22, 3) + (i < 11 ? drift(x + 23, 142.5, 16, 2.4) : "")
        );
      }).join(""),
      "frost",
    ),
  ].join("");
  const svg = [
    path(d(vault(220, 74)), "copper"),
    pencil(
      Array.from({ length: 17 }, (_, i) => {
        const t = (i - 8) / 8.6;
        const x = ax + t * 220;
        return `M${n(x)} 158L${n(x + t * 8)} ${n(160 - Math.sqrt(Math.max(0, 1 - t * t)) * 72)}`;
      }).join(""),
      "copper-dark",
      1.1,
    ),
    path(
      d([
        [ax - 190, 140],
        [ax - 150, 112],
        [ax - 70, 94],
        [ax - 10, 90],
        [ax - 10, 98],
        [ax - 70, 102],
        [ax - 142, 120],
        [ax - 180, 146],
      ]),
      "verdigris",
      undefined,
      'opacity="0.7"',
    ),
    path(cutRect(ax - fw, 150, fw * 2, base - 150, r, 0.4), "granite"),
    pencil(
      ribs(ax - fw, ax - half - 24, 168, base) +
        ribs(ax + half + 24, ax + fw, 168, base),
      "granite-dark",
      1.2,
      'opacity="0.6"',
    ),
    path(cutRect(ax - fw - 6, 142, fw * 2 + 12, 12, r, 0.3), "granite-dark"),
    ...Array.from({ length: 12 }, (_, i) =>
      path(cutRect(ax - fw + 8 + i * 40, 132, 22, 11, r, 0.2), "granite"),
    ),
    path(d(arc(16, base)), "granite-dark"),
    path(d(arc(8, base)), "granite"),
    path(d(arc(0, 384)), "window"),
    `<clipPath id="cl-entrance-arch"><path d="${d(arc(0, 384))}"/></clipPath>`,
    pencil(glazing, "granite-dark", 2, 'clip-path="url(#cl-entrance-arch)"'),
    path(
      d([
        [ax - 8, crown - 18],
        [ax + 8, crown - 18],
        [ax + 6, crown + 4],
        [ax - 6, crown + 4],
      ]),
      "granite-dark",
    ),
    path(cutRect(ax - half, 384, half * 2, base - 384, r, 0.3), "kraft-dark"),
    ...[0, 1, 2].map((i) =>
      path(
        cutRect(ax - half + 10 + i * 51, 394, 41, 44, r, 0.2),
        "window",
        undefined,
        'opacity="0.85"',
      ),
    ),
    pencil(
      [0, 1, 2]
        .map(
          (i) =>
            `M${n(ax - half + 30.5 + i * 51)} 394L${n(ax - half + 30.5 + i * 51)} 438`,
        )
        .join(""),
      "kraft-dark",
      1.6,
    ),
    `<ellipse class="f-lamp" cx="${ax}" cy="${base + 4}" rx="110" ry="10" opacity="0.3"/>`,
    ...[ax - 200, ax + 176].flatMap((x) => [
      stoneWindow(x, 190, 24, 46, r, true, "granite-dark"),
      stoneWindow(x, 268, 24, 46, r, true, "granite-dark"),
    ]),
    path(
      cutRect(ax - fw - 4, base - 4, fw * 2 + 8, 10, r, 0.2),
      "granite-dark",
    ),
    ...[
      [ax - 164, 6271],
      [ax - 120, 6272],
      [ax + 120, 6273],
      [ax + 164, 6274],
    ].map(
      ([x, seed]) =>
        `<g transform="translate(${x} ${base}) scale(0.86) translate(${-x} ${-base})">${bearer(x, base, seed)}</g>`,
    ),
    settled(snow),
  ].join("");
  return {
    x: 0,
    y: 0,
    w: W,
    h: H,
    svg: `<g transform="translate(-281.6 -12.8) scale(0.8)">${svg}</g>`,
    enter: { delay: 0.65, y: 30, kind: "grow" },
  };
}

// A Helsinki street lamp: a tall post with two curved arms and lanterns.
function streetLamp(x: number, base: number, top: number, r: Rnd): string {
  const arm = (dir: number) =>
    pencil(
      `M${x} ${top + 14}C${x + dir * 6} ${top - 4} ${x + dir * 26} ${top - 6} ${x + dir * 32} ${top + 6}`,
      "tram-dark",
      3,
    );
  const lantern = (lx: number) =>
    [
      `<circle class="f-lamp" cx="${lx}" cy="${top + 16}" r="16" opacity="0.32"/>`,
      pencil(seg([lx, top + 6], [lx, top + 10]), "tram-dark", 1.4),
      path(
        d([
          [lx - 6, top + 10],
          [lx + 6, top + 10],
          [lx + 4, top + 24],
          [lx - 4, top + 24],
        ]),
        "lamp",
      ),
      path(
        d([
          [lx - 8, top + 10],
          [lx, top + 5],
          [lx + 8, top + 10],
        ]),
        "tram-dark",
      ),
    ].join("");
  return [
    path(cutRect(x - 3, top, 6, base - top, r, 0.2), "tram-dark"),
    path(cutRect(x - 6, base - 22, 12, 22, r, 0.3), "tram-dark"),
    ...[0.3, 0.6].map((k) =>
      path(cutRect(x - 4.5, top + (base - top) * k, 9, 4, r, 0.2), "tram-dark"),
    ),
    arm(-1),
    arm(1),
    lantern(x - 32),
    lantern(x + 32),
    `<circle class="f-tram-dark" cx="${x}" cy="${top - 3}" r="3.5"/>`,
    settled(
      path(
        [x - 32, x + 32]
          .map(
            (lx) =>
              `M${lx - 8.5} ${top + 10}L${lx} ${top + 4}L${lx + 8.5} ${top + 10}L${lx} ${top + 7.4}Z`,
          )
          .join("") + drift(x - 4, top - 5, 8, 3),
        "frost",
      ),
    ),
  ].join("");
}

// A person in a coat under an umbrella, `k` their scale.
function walker(
  x: number,
  base: number,
  k: number,
  coat: string,
  brolly: string,
  seed: number,
  slipstream = false,
): string {
  const r = rng(seed);
  const u = (v: number) => v * k;
  const body: Pt[] = [
    [x - u(11), base - u(62)],
    [x + u(11), base - u(62)],
    [x + u(15), base - u(20)],
    [x - u(15), base - u(20)],
  ];
  const canopy: Pt[] = [
    [x - u(40), base - u(84)],
    [x - u(30), base - u(100)],
    [x, base - u(110)],
    [x + u(30), base - u(100)],
    [x + u(40), base - u(84)],
    [x + u(26), base - u(87)],
    [x + u(13), base - u(82)],
    [x, base - u(87)],
    [x - u(13), base - u(82)],
    [x - u(26), base - u(87)],
  ];
  const hand = `transform-origin:${n(x + u(8))}px ${n(base - u(48))}px`;
  const umbrella = [
    pencil(
      seg([x + u(8), base - u(48)], [x, base - u(108)]),
      "ink",
      Math.max(1, u(1.6)),
    ),
    path(cut(canopy, r, 0.4), brolly),
    pencil(
      `M${n(x)} ${n(base - u(110))}L${n(x - u(26))} ${n(base - u(87))}M${n(x)} ${n(base - u(110))}L${n(x + u(26))} ${n(base - u(87))}`,
      "ink",
      1,
      'opacity="0.5"',
    ),
  ].join("");
  const swaying = `<g class="cl-brolly" style="${hand};--bd:${n(-between(r, 0, 5))}s">${umbrella}</g>`;
  const held = slipstream
    ? `<g class="cl-brolly-gust" style="${hand}">${swaying}</g>`
    : swaying;
  return [
    pencil(
      `M${n(x - u(6))} ${n(base - u(22))}L${n(x - u(9))} ${n(base)}M${n(x + u(6))} ${n(base - u(22))}L${n(x + u(8))} ${n(base)}`,
      "ink",
      Math.max(2, u(4)),
    ),
    path(cut(body, r, 0.4), coat),
    `<circle class="f-skin" cx="${n(x)}" cy="${n(base - u(70))}" r="${n(u(8))}"/>`,
    path(cutRect(x - u(9), base - u(66), u(18), u(5), r, 0.2), "scarf"),
    held,
  ].join("");
}

// The square around the tram: a lamp post, people at the station doors,
// and people crossing under umbrellas in front.
function square(): Layer[] {
  const r = rng(6451);
  return [
    {
      x: 0,
      y: 0,
      w: W,
      h: H,
      svg: streetLamp(160, 430, 132, r),
      className: "cl-flat",
      enter: { delay: 0.8, kind: "fade" },
    },
    {
      x: 0,
      y: 0,
      w: W,
      h: H,
      svg:
        walker(538, 345, 0.46, "coat", "umbrella", 6461) +
        walker(582, 346, 0.44, "slate", "ink", 6464),
      enter: { delay: 1.3, y: 20, kind: "place" },
    },
    {
      x: 0,
      y: 0,
      w: W,
      h: H,
      svg:
        walker(452, 520, 0.8, "blue-soft", "ink", 6462, true) +
        walker(524, 516, 0.76, "copper", "stamp", 6463, true),
      enter: { delay: 1.45, x: -30, kind: "place" },
    },
  ];
}

// Lines that run parallel to the tram, all meeting at the vanishing point:
// `lateral` is the distance from us (the tram's near side is SIDE_X) and `h`
// the height above the road.
function trackY(lateral: number, h: number, x: number): number {
  return VY + ((EYE - h) / lateral) * (x - VX);
}

function trackLine(lateral: number, h: number, x0 = -300, x1 = 2300): string {
  return `M${x0} ${n(trackY(lateral, h, x0))}L${x1} ${n(trackY(lateral, h, x1))}`;
}

function trackBand(l0: number, l1: number, x0 = -300, x1 = 2300): Pt[] {
  return [
    [x0, trackY(l0, 0, x0)],
    [x1, trackY(l0, 0, x1)],
    [x1, trackY(l1, 0, x1)],
    [x0, trackY(l1, 0, x0)],
  ];
}

const OWN_TRACK = 3090;
const NEAR_TRACK = 2500;
const GAUGE = 35;
const CONTACT_H = 400;
const MESSENGER_H = 440;

// The wet road with both tracks set into it: the tram's own, which runs on
// past its nose across the square, and the one nearer to us; rime gathers
// on the rails once the snow comes.
function road(): Layer {
  const r = rng(6401);
  const rails = [NEAR_TRACK, OWN_TRACK].flatMap((c) => [c - GAUGE, c + GAUGE]);
  const svg = [
    path(
      d([
        ...trackBand(3380, 1400).slice(0, 2),
        [2300, H + 400],
        [-300, H + 400],
      ]),
      "cobble",
    ),
    pencil(
      Array.from({ length: 10 }, (_, i) => trackLine(3380 - i * 170, 0)).join(
        "",
      ),
      "cobble-dark",
      1,
      'opacity="0.45"',
    ),
    ...[NEAR_TRACK, OWN_TRACK].map((c) =>
      path(
        d(trackBand(c - GAUGE - 14, c + GAUGE + 14)),
        "cobble-dark",
        undefined,
        'opacity="0.7"',
      ),
    ),
    pencil(rails.map((l) => trackLine(l, 0)).join(""), "slate", 3.2),
    pencil(
      rails.map((l) => trackLine(l, 1.2)).join(""),
      "glass",
      1,
      'opacity="0.85"',
    ),
    `<g class="cl-rime">${pencil(rails.map((l) => trackLine(l, 2.4)).join(""), "frost", 1.3, 'stroke-dasharray="4 7"')}</g>`,
    pencil(
      trackLine(2250, 0),
      "white",
      3,
      'stroke-dasharray="40 46" opacity="0.5"',
    ),
    ...Array.from({ length: 6 }, (_, i) => {
      const x = between(r, 1180, 1700);
      return `<ellipse class="f-lamp" cx="${n(x)}" cy="${n(trackY(OWN_TRACK, 0, x) + 6 + i * 3)}" rx="${n(16 - i * 2)}" ry="1.6" opacity="${n(0.45 - i * 0.05)}"/>`;
    }),
  ].join("");
  return { x: 0, y: 0, w: W, h: H, svg, className: "cl-flat" };
}

// The overhead line above the tram's own track, where its pantograph runs.
function contactY(x: number): number {
  return trackY(OWN_TRACK, CONTACT_H, x);
}

// A catenary over each track, following it to the vanishing point: contact
// wire, messenger wire and droppers, hung from bracket arms on poles that
// stand beyond the far track.
function wires(): Layer {
  const poleLateral = 3560;
  const parts: string[] = [];
  for (const c of [NEAR_TRACK, OWN_TRACK]) {
    parts.push(
      pencil(trackLine(c, CONTACT_H), "ink", 1.6),
      pencil(trackLine(c, MESSENGER_H), "ink", 1.1, 'opacity="0.85"'),
      pencil(
        Array.from({ length: 31 }, (_, i) => {
          const x = -260 + i * 84;
          return seg(
            [x, trackY(c, MESSENGER_H, x)],
            [x, trackY(c, CONTACT_H, x)],
          );
        }).join(""),
        "ink",
        0.7,
        'opacity="0.7"',
      ),
    );
  }
  for (const x of [-120, 330, 780, 1230, 1680, 2130]) {
    const s = (x - VX) / poleLateral;
    const foot: Pt = [x, VY + EYE * s];
    const top: Pt = [x, VY + (EYE - MESSENGER_H - 40) * s];
    const arm = (h: number) => [x, VY + (EYE - h) * s] as Pt;
    const reach = (l: number, h: number): Pt => [
      VX + l * s,
      VY + (EYE - h) * s,
    ];
    parts.push(
      path(
        d([
          [foot[0] - 4 * s, foot[1]],
          [foot[0] + 4 * s, foot[1]],
          [top[0] + 3 * s, top[1]],
          [top[0] - 3 * s, top[1]],
        ]),
        "slate",
      ),
      pencil(
        seg(arm(MESSENGER_H), reach(NEAR_TRACK, MESSENGER_H)),
        "slate",
        Math.max(1.2, 3 * s),
      ),
      pencil(
        seg(arm(MESSENGER_H - 30), reach(NEAR_TRACK + 40, CONTACT_H + 6)),
        "slate",
        Math.max(0.8, 2 * s),
      ),
      ...[NEAR_TRACK, OWN_TRACK].map((c) =>
        pencil(
          seg(reach(c, MESSENGER_H), reach(c, CONTACT_H)),
          "ink",
          Math.max(0.7, 1.4 * s),
        ),
      ),
    );
  }
  return {
    x: 0,
    y: 0,
    w: W,
    h: H,
    svg: parts.join(""),
    className: "cl-flat",
    enter: { delay: 0.9, kind: "fade" },
  };
}

function windowRun(a: number, b: number, r: Rnd): string {
  const count = Math.max(1, Math.round((b - a) / 82));
  const w = (b - a) / count;
  const parts: string[] = [];
  for (let i = 0; i < count; i++) {
    const x0 = a + i * w + 5;
    const x1 = a + (i + 1) * w - 5;
    const pane = side(rounded(x0, 108, x1, 168, 8));
    parts.push(
      path(d(pane), "dusk-deep"),
      path(d(pane), "window", undefined, 'opacity="0.78"'),
    );
    parts.push(
      pencil(seg(Q(x0 + 3, 160), Q(x1 - 3, 160)), "lamp", 1.4, 'opacity="0.9"'),
    );
    parts.push(pencil(seg(Q(x0, 150), Q(x1, 150)), "ink", 1, 'opacity="0.5"'));
    for (let k = 0; k < 2; k++) {
      const sx = x0 + (x1 - x0) * (0.2 + k * 0.45);
      parts.push(
        path(
          d(side(rounded(sx, 108, sx + 18, 124, 4))),
          "orange",
          undefined,
          'opacity="0.85"',
        ),
      );
      if (r() < 0.55) {
        const [hx, hy] = Q(sx + 9, 134);
        const s = S(sx);
        parts.push(
          `<circle class="f-ink" cx="${n(hx)}" cy="${n(hy)}" r="${n(8 * s)}" opacity="0.5"/>`,
          path(
            d([
              [hx - 13 * s, hy + 26 * s],
              [hx - 10 * s, hy + 9 * s],
              [hx + 10 * s, hy + 9 * s],
              [hx + 13 * s, hy + 26 * s],
            ]),
            "ink",
            undefined,
            'opacity="0.42"',
          ),
        );
      }
    }
    if (r() < 0.5)
      parts.push(
        pencil(
          seg(Q(x0 + (x1 - x0) * 0.6, 108), Q(x0 + (x1 - x0) * 0.6, 168)),
          "artic",
          1.2,
          'opacity="0.8"',
        ),
      );
    parts.push(
      path(
        d([Q(x0 + 8, 166), Q(x0 + 30, 166), Q(x0 + 14, 112), Q(x0 + 6, 112)]),
        "white",
        undefined,
        'opacity="0.12"',
      ),
    );
  }
  return parts.join("");
}

function door([a, b]: [number, number], r: Rnd): string {
  const mid = (a + b) / 2;
  const index = DOORS.findIndex(([x0]) => x0 === a);
  const wait = `--dd:${n((DOORS.length - 1 - index) * 0.16)}s`;
  const slide = (b - a) / 2 - 12;
  const leaf = (x0: number, x1: number, dir: number) => {
    const pane = side(rounded(x0, 30, x1, 176, 5));
    const from = Q((x0 + x1) / 2, 103);
    const to = Q((x0 + x1) / 2 + dir * slide, 103);
    return `<g class="cl-tram-door" style="--dx:${n(to[0] - from[0])}px;--dy:${n(to[1] - from[1])}px;${wait}">${[
      path(d(pane), "dusk-deep"),
      path(d(pane), "window", undefined, 'opacity="0.6"'),
      pencil(seg(Q(x0, 100), Q(x1, 100)), "ink", 0.8, 'opacity="0.6"'),
      pencil(seg(Q(mid, 30), Q(mid, 176)), "ink", 1),
    ].join("")}</g>`;
  };
  const rider = index > 0 ? mid + (index % 2 ? -15 : 14) : null;
  const doorway = [
    path(d(side(rounded(a + 9, 36, b - 9, 170, 2))), "window"),
    path(
      d(
        side([
          [a + 9, 36],
          [b - 9, 36],
          [b - 9, 46],
          [a + 9, 46],
        ]),
      ),
      "kraft-dark",
    ),
    rider === null
      ? ""
      : `<circle class="f-ink" cx="${n(Q(rider, 148)[0])}" cy="${n(Q(rider, 148)[1])}" r="${n(9 * S(rider))}" opacity="0.5"/>${path(
          d(
            side([
              [rider - 14, 46],
              [rider - 11, 136],
              [rider + 11, 136],
              [rider + 14, 46],
            ]),
          ),
          "ink",
          undefined,
          'opacity="0.42"',
        )}`,
    pencil(seg(Q(mid, 46), Q(mid, 168)), "artic", 1.8),
  ].join("");
  return [
    path(d(side(rounded(a, 22, b, 186, 7))), "artic"),
    path(
      d(side(rounded(a + 4, 26, b - 4, 182, 5))),
      "artic-dark",
      undefined,
      'opacity="0.5"',
    ),
    doorway,
    leaf(a + 8, mid, -1),
    leaf(mid, b - 8, 1),
    `<circle class="f-tram" cx="${n(Q(b + 10, 104)[0])}" cy="${n(Q(b + 10, 104)[1])}" r="${n(3 * S(b))}"/>`,
    path(
      d(
        side([
          [a + 4, 10],
          [b - 4, 10],
          [b - 4, 20],
          [a + 4, 20],
        ]),
      ),
      "ink",
      undefined,
      'opacity="0.8"',
    ),
    path(
      d(side(rounded(mid - 16, 188, mid + 16, 194, 2))),
      "lamp",
      undefined,
      `opacity="${n(between(r, 0.6, 0.9))}"`,
    ),
  ].join("");
}

function section([a, b]: [number, number], r: Rnd): string {
  const wheels = [a + 70, b - 70]
    .map((x) => {
      const [wx, wy] = Q(x, 12);
      const s = S(x);
      return `<ellipse class="f-ink" cx="${n(wx - 18 * s)}" cy="${n(wy)}" rx="${n(13 * s)}" ry="${n(12 * s)}"/><ellipse class="f-ink" cx="${n(wx + 18 * s)}" cy="${n(wy)}" rx="${n(13 * s)}" ry="${n(12 * s)}"/>`;
    })
    .join("");
  const doors = DOORS.filter(([x0]) => x0 > a && x0 < b);
  const runs: [number, number][] = [];
  let start = a + (a <= 0 ? 30 : 16);
  for (const [x0, x1] of doors) {
    if (x0 - 12 > start + 30) runs.push([start, x0 - 12]);
    start = x1 + 12;
  }
  const end = b >= L ? 1206 : b - 16;
  if (end > start + 30) runs.push([start, end]);
  const parts = [
    wheels,
    path(d(side(region(a, b, 4, 14))), "ink", undefined, 'opacity="0.9"'),
    path(d(side(region(a, b, 12, ROOF))), "tram"),
    path(d(side(region(a, b, 12, 30))), "tram-dark"),
    pencil(
      seg(Q(a + 4, 72), Q(b >= L ? frontX(72) - 4 : b - 4, 72)),
      "tram-dark",
      1.4,
      'opacity="0.6"',
    ),
    path(d(side(region(a, b, 170, ROOF))), "artic"),
    pencil(
      seg(Q(a + 2, 171), Q(b >= L ? frontX(171) : b - 2, 171)),
      "artic-dark",
      1.6,
    ),
    path(d(side(region(a + 10, b >= L ? b : b - 10, 102, 172))), "ink"),
    ...runs.map(([x0, x1]) => windowRun(x0, x1, r)),
    ...doors.map((dr) => door(dr, r)),
    path(
      d(side(region(a + 4, b >= L ? b : b - 4, ROOF - 2, ROOF + 18))),
      "cloud-shade",
    ),
    pencil(
      seg(
        Q(a + 8, ROOF + 15),
        Q(b >= L ? frontX(ROOF + 15) - 6 : b - 8, ROOF + 15),
      ),
      "white",
      1.6,
      'opacity="0.55"',
    ),
    pencil(
      seg(Q(a + 4, ROOF - 1), Q(b >= L ? frontX(ROOF) : b - 4, ROOF - 1)),
      "granite-dark",
      1.4,
    ),
  ];
  const lying = [
    d(side(region(a + 8, b >= L ? b : b - 8, ROOF + 15, ROOF + 22))),
  ];
  if (b - a > 380) {
    const p0 = a + (b - a) * 0.36;
    const p1 = a + (b - a) * 0.7;
    lying.push(d(side(rounded(p0 + 3, ROOF + 31, p1 - 3, ROOF + 38, 3))));
    parts.push(
      path(d(side(rounded(p0, ROOF + 14, p1, ROOF + 34, 8))), "rain-cloud"),
      pencil(
        Array.from({ length: 10 }, (_, i) => {
          const x = p0 + 16 + i * ((p1 - p0 - 32) / 9);
          return seg(Q(x, ROOF + 20), Q(x, ROOF + 29));
        }).join(""),
        "granite-dark",
        1,
      ),
    );
  }
  if (b >= L) {
    const cab = side([
      [1222, 110],
      [frontX(110) - 8, 110],
      [frontX(166) - 8, 166],
      [1222, 166],
    ]);
    parts.push(
      path(d(cab), "dusk-deep"),
      path(d(cab), "window", undefined, 'opacity="0.4"'),
    );
    const o = Q(1120, 46);
    parts.push(
      `<text class="cl-print f-artic" font-size="13" font-weight="700" transform="${frame(o, Q(1121, 46), Q(1120, 47))}">402</text>`,
    );
  }
  if (a <= 0) {
    const tail = side([
      [rearX(112) + 6, 112],
      [24, 112],
      [24, 166],
      [rearX(166) + 6, 166],
    ]);
    parts.push(
      path(d(tail), "dusk-deep"),
      `<circle class="f-stamp" cx="${n(Q(6, 44)[0])}" cy="${n(Q(6, 44)[1])}" r="3.5"/>`,
    );
  }
  parts.push(settled(path(lying.join(""), "frost")));
  return parts.join("");
}

function bellows(a: number, b: number): string {
  const folds = Array.from({ length: Math.floor((b - a) / 6) }, (_, k) => {
    const x = a + 3 + k * 6;
    return seg(Q(x, 26), Q(x, 194));
  }).join("");
  return [
    path(d(side(region(a - 2, b + 2, 24, 198))), "granite"),
    pencil(folds, "granite-dark", 1.6),
    path(d(side(region(a - 2, b + 2, 194, 206))), "slate"),
  ].join("");
}

// The cab: a sloping, wrap-around windshield in a yellow frame, the
// destination display and route number, wipers, headlamps and bumper.
function front(): string {
  const shape = (pts: Pt[], tone: string, extra = "") =>
    path(d(face(pts)), tone, undefined, extra);
  const body = rounded(0, 12, WF, ROOF + 4, 16);
  const [dx, dy] = F(30, 176);
  return [
    shape(body, "tram"),
    shape(rounded(0, 100, WF, ROOF + 4, 16), "artic"),
    shape(rounded(-2, ROOF - 2, WF + 2, ROOF + 18, 12), "cloud-shade"),
    shape(rounded(12, 106, WF - 12, ROOF - 8, 18), "ink"),
    shape(rounded(16, 110, WF - 16, ROOF - 12, 16), "dusk-deep"),
    shape(rounded(16, 110, WF - 16, 168, 16), "window", 'opacity="0.35"'),
    shape(
      [
        [40, 112],
        [90, 112],
        [160, 186],
        [110, 186],
      ],
      "white",
      'opacity="0.13"',
    ),
    `<circle class="f-ink" cx="${n(F(70, 140)[0])}" cy="${n(F(70, 140)[1])}" r="7" opacity="0.5"/>`,
    shape(rounded(26, 172, WF - 66, 186, 3), "ink"),
    `<text class="cl-print f-lamp" font-size="10" font-weight="700" transform="${frame([dx, dy], F(31, 176), F(30, 177))}">Eira</text>`,
    shape(rounded(WF - 60, 172, WF - 28, 186, 3), "ink"),
    `<text class="cl-print f-lamp" font-size="11" font-weight="700" transform="${frame(F(WF - 50, 175.5), F(WF - 49, 175.5), F(WF - 50, 176.5))}">3</text>`,
    pencil(
      seg(F(50, 112), F(30, 150)) + seg(F(WF - 60, 112), F(WF - 80, 152)),
      "ink",
      1.6,
    ),
    shape(rounded(0, 12, WF, 34, 10), "ink"),
    shape(rounded(WF / 2 - 22, 18, WF / 2 + 22, 30, 4), "slate"),
    ...[
      [18, 54],
      [WF - 54, WF - 18],
    ].map(([f0, f1]) => {
      const [cx, cy] = F((f0 + f1) / 2, 52);
      return `<circle class="f-lamp" cx="${n(cx)}" cy="${n(cy)}" r="20" opacity="0.4"/>${path(d(face(rounded(f0, 46, f1, 58, 6))), "lamp")}`;
    }),
    pencil(seg(F(0, 100), F(WF, 100)), "artic-dark", 1.6),
    path(
      d([
        F(-2, 150),
        [F(-2, 150)[0] - 16, F(-2, 150)[1] - 2],
        [F(-2, 150)[0] - 16, F(-2, 150)[1] + 14],
        F(-2, 140),
      ]),
      "ink",
    ),
    pencil(seg(F(0, 12), F(0, ROOF)), "ink", 1, 'opacity="0.45"'),
    settled(shape(rounded(6, ROOF + 13, WF - 4, ROOF + 21, 4), "frost")),
  ].join("");
}

// A single-arm pantograph on the roof reaching up to the contact wire.
function pantograph(): string {
  const [bx, by] = Q(PANTO_X, ROOF + 22);
  const hx = bx + 22;
  const hy = contactY(hx) + 4;
  const ex = bx + 74;
  const ey = by - (by - hy) * 0.45;
  return [
    path(
      d(side(rounded(PANTO_X - 40, ROOF + 16, PANTO_X + 40, ROOF + 24, 3))),
      "ink",
    ),
    ...[PANTO_X - 32, PANTO_X + 32].map((x) =>
      path(
        d(side(rounded(x - 5, ROOF + 16, x + 5, ROOF + 30, 3))),
        "white",
        undefined,
        'opacity="0.9"',
      ),
    ),
    pencil(seg([bx - 6, by - 4], [ex, ey]), "ink", 3.4),
    pencil(seg([bx + 8, by - 4], [ex - 4, ey + 6]), "ink", 1.4),
    pencil(seg([bx + 14, by - 6], [bx + 38, by - 22]), "slate", 4),
    pencil(seg([ex, ey], [hx, hy + 3]), "ink", 2.6),
    pencil(
      `M${n(hx - 34)} ${n(hy + 11)}Q${n(hx - 30)} ${n(hy + 1)} ${n(hx - 22)} ${n(hy + 1)}L${n(hx + 22)} ${n(hy + 1)}Q${n(hx + 30)} ${n(hy + 1)} ${n(hx + 34)} ${n(hy + 11)}`,
      "ink",
      2.4,
    ),
    pencil(seg([hx - 20, hy + 5], [hx + 20, hy + 5]), "ink", 1.4),
    `<g class="cl-spark" style="transform-origin:${n(hx)}px ${n(hy)}px"><circle class="f-lamp" cx="${n(hx)}" cy="${n(hy)}" r="10" opacity="0.55"/>${pencil(
      [
        seg([hx, hy - 9], [hx, hy + 7]),
        seg([hx - 8, hy], [hx + 8, hy]),
        seg([hx - 6, hy - 6], [hx + 6, hy + 6]),
        seg([hx + 6, hy - 6], [hx - 6, hy + 6]),
      ].join(""),
      "white",
      1.6,
    )}</g>`,
  ].join("");
}

// The tram rolls in, waits, and moves on toward us, its reflection sliding
// over the wet road with it. Scaling about the vanishing point keeps its
// wheels on the rails and its pantograph on the wire.
function tram(): Layer {
  const r = rng(6601);
  const reflection = [
    ...Array.from({ length: 4 }, (_, i) =>
      path(
        brush(
          [Q(20, -12 - i * 7), Q(L / 2, -12 - i * 7), Q(L - 20, -12 - i * 7)],
          5 - i,
          r,
          { wobble: 0.5 },
        ),
        i % 2 ? "artic" : "tram",
        undefined,
        `opacity="${n(0.42 - i * 0.08)}"`,
      ),
    ),
    ...[18, WF - 36].map((f) => {
      const [lx, ly] = F(f, 4);
      return path(
        brush(
          [
            [lx, ly + 8],
            [lx + 4, ly + 40],
          ],
          6,
          r,
        ),
        "lamp",
        undefined,
        'opacity="0.5"',
      );
    }),
  ].join("");
  const spill = DOORS.map(([a, b], i) => {
    const [cx, cy] = Q((a + b) / 2, -9);
    const k = S((a + b) / 2);
    return `<ellipse class="f-lamp cl-tram-doorlight" cx="${n(cx)}" cy="${n(cy)}" rx="${n(58 * k)}" ry="${n(8 * k)}" style="--dd:${n((DOORS.length - 1 - i) * 0.16)}s"/>`;
  }).join("");
  const cars = SECTIONS.map((s) => section(s, r)).join("");
  const joins = SECTIONS.slice(1)
    .map(([a], i) => bellows(SECTIONS[i][1], a))
    .join("");
  return {
    x: 0,
    y: 0,
    w: W,
    h: H,
    svg: `<style>${loopKeyframes()}</style><g class="cl-tram-drive" style="transform-origin:${VX}px ${VY}px">${reflection}${spill}${pantograph()}${joins}${cars}${front()}</g>`,
    className: "cl-flat",
  };
}

// The scene's loop as keyframes. The tram brakes to a stop and pulls away
// at a steady rate along its track, so its size on screen follows its
// distance from us.
function loopKeyframes(): string {
  const far = 2;
  const near = 1 / 2.3;
  const samples = 12;
  const drive: [number, string][] = [];
  for (let i = 0; i <= samples; i++) {
    const u = i / samples;
    drive.push([
      u * STOP,
      `transform:scale(${n4(1 / (1 + (far - 1) * (1 - u) ** 2))})`,
    ]);
  }
  for (let i = 0; i <= samples; i++) {
    const u = i / samples;
    const scale = `transform:scale(${n4(1 / (1 - (1 - near) * u ** 2))})`;
    drive.push([
      LEAVE + u * (GONE - LEAVE),
      i < samples ? scale : `${scale};visibility:visible`,
    ]);
  }
  drive.push(
    [GONE + 0.1, `transform:scale(${n4(1 / near)});visibility:hidden`],
    [LOOP, `transform:scale(${n4(1 / near)});visibility:hidden`],
  );
  const ease = "animation-timing-function:cubic-bezier(0.45,0,0.25,1)";
  const soft = "animation-timing-function:ease-in-out";
  const open = "transform:translate(var(--dx),var(--dy))";
  const flashes = [3.9, 4.1, 5.7, 20.2, 20.4, 22.1, 23.8, 24, 25.6];
  const hidden = "clip-path:inset(-50% 100% -50% 0)";
  const written = "clip-path:inset(-50% -50% -50% 0)";
  const write = "animation-timing-function:steps(12,end)";
  const note = (name: string, at: number, fade: [number, number]) =>
    [
      keyframes(`cl-note-${name}`, [
        [0, "opacity:1"],
        [fade[0], `opacity:1;${soft}`],
        [fade[1], "opacity:0"],
        [LOOP, "opacity:0"],
      ]),
      keyframes(`cl-note-${name}-write`, [
        [0, hidden],
        [at, `${hidden};${write}`],
        [at + 0.7, written],
        [LOOP, written],
      ]),
      keyframes(`cl-note-${name}-draw`, [
        [0, "stroke-dashoffset:1"],
        [at + 0.5, `stroke-dashoffset:1;${ease}`],
        [at + 1.2, "stroke-dashoffset:0"],
        [LOOP, "stroke-dashoffset:0"],
      ]),
    ].join("");
  return [
    keyframes("cl-tram-drive", drive),
    keyframes("cl-tram-door", [
      [0, "transform:none"],
      [OPEN[0], `transform:none;${ease}`],
      [OPEN[1], open],
      [SHUT[0], `${open};${ease}`],
      [SHUT[1], "transform:none"],
      [LOOP, "transform:none"],
    ]),
    keyframes("cl-tram-doorlight", [
      [0, "opacity:0"],
      [OPEN[0], `opacity:0;${ease}`],
      [OPEN[1], "opacity:0.42"],
      [SHUT[0], `opacity:0.42;${ease}`],
      [SHUT[1], "opacity:0"],
      [LOOP, "opacity:0"],
    ]),
    keyframes("cl-spark", [
      [0, "opacity:0"],
      ...flashes.flatMap((t): [number, string][] => [
        [t, "opacity:1"],
        [t + 0.09, "opacity:0"],
      ]),
      [LOOP, "opacity:0"],
    ]),
    keyframes("cl-brolly-gust", [
      [0, "transform:rotate(0deg)"],
      [LEAVE + 1.6, `transform:rotate(0deg);${soft}`],
      [LEAVE + 3.2, `transform:rotate(8deg);${soft}`],
      [LEAVE + 4.1, `transform:rotate(5deg);${soft}`],
      [LEAVE + 5.2, `transform:rotate(9deg);${soft}`],
      [LEAVE + 6.1, `transform:rotate(7deg);${soft}`],
      [LEAVE + 7.3, `transform:rotate(-2deg);${soft}`],
      [LEAVE + 8.4, "transform:rotate(0deg)"],
      [LOOP, "transform:rotate(0deg)"],
    ]),
    keyframes("cl-wx-rain", [
      [0, "opacity:1"],
      [SLEET[0] + 1, `opacity:1;${soft}`],
      [SLEET[1], "opacity:0"],
      [THAW[0] + 0.5, `opacity:0;${soft}`],
      [THAW[1], "opacity:1"],
      [LOOP, "opacity:1"],
    ]),
    keyframes("cl-wx-snow", [
      [0, "opacity:0"],
      [SLEET[0], `opacity:0;${soft}`],
      [SLEET[1] - 1, "opacity:1"],
      [THAW[0], `opacity:1;${soft}`],
      [THAW[1] - 0.5, "opacity:0"],
      [LOOP, "opacity:0"],
    ]),
    keyframes("cl-wx-settle", [
      [0, "opacity:0"],
      [SLEET[1] - 0.5, `opacity:0;${soft}`],
      [SLEET[1] + 6, "opacity:1"],
      [THAW[0] + 0.5, `opacity:1;${soft}`],
      [THAW[1], "opacity:0"],
      [LOOP, "opacity:0"],
    ]),
    note("rain", 1.2, [SLEET[0] + 1, SLEET[0] + 3]),
    note("snow", SLEET[0] + 0.6, [THAW[0], THAW[0] + 2.5]),
  ].join("");
}

// Drizzle that turns to snow and back: two sheets that trade places.
function weather(): Layer[] {
  const tile = (
    seed: number,
    count: number,
    draw: (x: number, y: number, rr: Rnd) => string,
  ) => {
    const rr = rng(seed);
    let out = "";
    for (let i = 0; i < count; i++) {
      const x = between(rr, 0, W);
      const y = between(rr, 0, H);
      out += draw(x, y, rr) + draw(x, y - H, rr);
    }
    return out;
  };
  const drizzle = (seed: number, count: number) =>
    tile(seed, count, (x, y, rr) => {
      const len = between(rr, 10, 18);
      return `M${n(x)} ${n(y)}L${n(x + len * 0.22)} ${n(y + len)}`;
    });
  const flakes = (seed: number, count: number, size: number) =>
    tile(
      seed,
      count,
      (x, y, rr) =>
        `<circle class="f-frost" cx="${n(x)}" cy="${n(y)}" r="${n(size * between(rr, 0.7, 1.3))}"/>`,
    );
  const sheet = (
    seed: number,
    count: number,
    size: number,
    speed: number,
    sway: number,
  ) =>
    `<g class="cl-snow-fall" style="--fall:${H}px;--speed:${speed}s">${[0, 1]
      .map(
        (half) =>
          `<g class="cl-snow-sway" style="--sw:${half ? -sway : sway}px;--sws:${n(2.6 + size * 0.5 + half * 0.9)}s;--swd:${n(-half * 1.3 - size)}s">${flakes(seed + half * 40, Math.ceil(count / 2), size)}</g>`,
      )
      .join("")}</g>`;
  return [
    {
      x: 0,
      y: 0,
      w: W,
      h: H,
      svg: `<g class="cl-wx-rain">${[
        `<g class="cl-rain-fall" style="--fall:${H}px;--speed:0.95s">${pencil(drizzle(6701, 70), "cloud-shade", 1.5, 'opacity="0.75"')}</g>`,
        `<g class="cl-rain-fall" style="--fall:${H}px;--speed:0.7s">${pencil(drizzle(6702, 50), "cloud", 1.1, 'opacity="0.55"')}</g>`,
      ].join("")}</g>`,
      className: "cl-rain",
      enter: { delay: 1.6, kind: "fade" },
    },
    {
      x: 0,
      y: 0,
      w: W,
      h: H,
      svg: `<g class="cl-wx-snow">${[
        sheet(6713, 44, 1.5, 19, 5),
        sheet(6712, 38, 2.3, 13, 8),
        sheet(6711, 14, 3.4, 9, 12),
      ].join("")}</g>`,
      className: "cl-rain",
      enter: { delay: 1.6, kind: "fade" },
    },
  ];
}

// `notes` label the drizzle and the snow.
// Rautatientori: the open paved square in front of the station, with low
// blocks on either side in the dusk.
function plaza(): Layer[] {
  const r = rng(6901);
  const paving = [
    path(`M-10 340L${W + 10} 340L${W + 10} ${H + 10}L-10 ${H + 10}Z`, "cobble"),
    pencil(
      Array.from(
        { length: 12 },
        (_, i) =>
          `M-10 ${n(346 + i * 6 + i * i * 0.6)}L${W + 10} ${n(346 + i * 6 + i * i * 0.6)}`,
      ).join(""),
      "cobble-dark",
      0.9,
      'opacity="0.6"',
    ),
    pencil(
      Array.from({ length: 26 }, (_, i) => {
        const x = -200 + i * 64;
        return `M${n(560 + (x - 560) * 0.35)} 342L${n(x)} ${H}`;
      }).join(""),
      "cobble-dark",
      0.8,
      'opacity="0.45"',
    ),
    `<ellipse class="f-lamp" cx="560" cy="348" rx="160" ry="8" opacity="0.28"/>`,
    path(cutRect(-10, 338, W + 20, 4, r, 0.3), "granite-dark"),
  ].join("");
  return [
    {
      x: 0,
      y: 254,
      w: 360,
      h: 88,
      svg: skyline(6911, 0, 0, 360, 88, 30, 78, "granite", "granite-dark"),
      enter: { delay: 0.3, y: 30, kind: "grow" },
    },
    {
      x: 860,
      y: 262,
      w: 340,
      h: 80,
      svg: skyline(6912, 0, 0, 340, 80, 26, 70, "block-warm", "kraft-dark"),
      enter: { delay: 0.35, y: 30, kind: "grow" },
    },
    { x: 0, y: 0, w: W, h: H, svg: paving, className: "cl-flat" },
  ];
}

// The tram, its road and wires, and the lamp post sit in the foreground,
// drawn smaller and lower so the station shows above them.
function foreground(layer: Layer): Layer {
  return {
    ...layer,
    svg: `<g transform="translate(40 200) scale(0.58)">${layer.svg}</g>`,
  };
}

export function stationTramScene(
  title: string,
  notes: [string, string],
): Scene {
  const layers: Layer[] = [
    sky(),
    ...at(0.06, ...plaza().slice(0, 2)),
    ...at(0.1, plaza()[2]),
    ...at(0.12, tower()),
    ...at(0.14, entrance()),
    ...at(0.16, square()[1]),
    ...at(0.24, foreground(wires())),
    ...at(0.28, foreground(square()[0])),
    ...at(0.3, foreground(road()), foreground(tram())),
    ...at(0.4, square()[2]),
    ...weather(),
    ...at(0.46, { ...scrap(title), x: 24, y: 18 }),
    ...at(
      0.2,
      {
        ...note(
          40,
          196,
          120,
          80,
          notes[0],
          [
            [40, 44],
            [70, 70],
            [90, 108],
          ],
          6811,
          1.9,
          -5,
        ),
        loop: "cl-note-rain",
      },
      {
        ...note(
          940,
          30,
          150,
          70,
          notes[1],
          [
            [80, 44],
            [110, 70],
            [130, 100],
          ],
          6812,
          2.1,
          -3,
        ),
        loop: "cl-note-snow",
      },
    ),
  ];
  return { w: W, h: H, layers };
}
