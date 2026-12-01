import type { ReportDay, SunDay } from "../../reportChart";
import { cut, cutRect, tornRect } from "../paper";
import { boil, path, pencil, type Scene, text } from "../scene";
import { f1, toF, toIn, unitText } from "../shapes";
import {
  between,
  curve,
  ellipse,
  line,
  n,
  outline,
  type Pt,
  polygon,
  pt,
  type Rnd,
  rng,
} from "../sketch";

const W = 260;
const H = 200;

function fern(x: number, y: number, size: number, r: Rnd): string {
  let d = "";
  const stem: Pt[] = [[x, y]];
  let a = between(r, -2.2, -0.9);
  for (let i = 1; i <= 5; i++) {
    a += between(r, -0.3, 0.3);
    const prev = stem[i - 1];
    stem.push([
      prev[0] + Math.cos(a) * size * 0.22,
      prev[1] + Math.sin(a) * size * 0.22,
    ]);
  }
  d += curve(stem);
  for (let i = 1; i < stem.length; i++) {
    const [sx, sy] = stem[i];
    const len = size * 0.2 * (1 - i / 7);
    for (const s of [-1, 1])
      d += `M${n(sx)} ${n(sy)}l${n(Math.cos(a + s * 0.9) * len)} ${n(Math.sin(a + s * 0.9) * len)}`;
  }
  return d;
}

function monthDay(iso: string): string {
  const [, m, d] = iso.split("-").map(Number);
  const months = [
    "Jan",
    "Feb",
    "Mar",
    "Apr",
    "May",
    "Jun",
    "Jul",
    "Aug",
    "Sep",
    "Oct",
    "Nov",
    "Dec",
  ];
  return `${months[m - 1]} ${d}`;
}

function hundredths(value: number): string {
  return String(Math.round(value * 100) / 100);
}

// A stroke that draws itself after `wait` seconds and is hidden until then.
function drawn(
  d: string,
  tone: string,
  width: number,
  wait: number,
  takes: number,
): string {
  return `<g class="cl-pop" style="--pop-d:${hundredths(wait)}s">${pencil(d, tone, width, `pathLength="1" style="--draw-d:${hundredths(wait)}s;--draw:${takes}s"`, "cl-draw")}</g>`;
}

function arrowTip(tip: Pt, from: Pt, size = 6): string {
  const a = Math.atan2(tip[1] - from[1], tip[0] - from[0]);
  return [a + 2.6, a - 2.6]
    .map(
      (b) =>
        `M${pt(tip)}L${n(tip[0] + size * Math.cos(b))} ${n(tip[1] + size * Math.sin(b))}`,
    )
    .join("");
}

// Balcony geraniums that bloomed until the first frost: the thermometer
// sinks just below zero, rime creeps over the rail and the box, and the
// flowers droop one by one, shedding petals, before the tag is filled in.
export function geraniumScene(firstFrost: string, low: number): Scene {
  const r = rng(4101);
  const soil = 114;
  const zero = 86;
  const level = (t: number) => zero - t * 2.2;
  const plants: { x: number; node: Pt; bloom: Pt; lean: number; at: number }[] =
    [
      { x: 60, node: [57, 80], bloom: [53, 48], lean: -96, at: 3.2 },
      { x: 114, node: [117, 74], bloom: [121, 38], lean: 100, at: 3.75 },
      { x: 168, node: [170, 82], bloom: [173, 52], lean: 94, at: 4.3 },
    ];
  const leaf = (
    cx: number,
    cy: number,
    rad: number,
    from: Pt,
    seed: number,
  ) => {
    const lr = rng(seed);
    const turn = Math.atan2(from[1] - cy, from[0] - cx);
    const edge = Array.from({ length: 18 }, (_, k) => {
      const a = turn + (k / 18) * Math.PI * 2;
      const reach = rad * (k === 0 ? 0.35 : 1 + 0.08 * Math.cos(k * 2.1));
      return [cx + Math.cos(a) * reach, cy + Math.sin(a) * reach] as Pt;
    });
    const band = (k: number): Pt => [
      cx + Math.cos(turn + k) * rad * 0.52,
      cy + Math.sin(turn + k) * rad * 0.52,
    ];
    const top: Pt[] = [-0.95, -0.5, 0, 0.5, 0.95].map((k) => [
      cx + Math.sin(k) * rad * 0.98,
      cy - Math.cos(k) * rad * 0.98,
    ]);
    return [
      pencil(`M${pt(from)}L${n(cx)} ${n(cy)}`, "grass-dark", 1.8),
      path(curve(edge, true), "grass"),
      pencil(
        curve([1.1, 2.1, 3.14, 4.2, 5.2].map(band)),
        "grass-dark",
        1.5,
        'opacity="0.75"',
      ),
      drawn(curve(top), "frost", 2.2, 2.7 + lr() * 0.9, 0.5),
    ].join("");
  };
  const flowers = plants
    .map((p, i) => {
      const pr = rng(4120 + i);
      const [nx, ny] = p.node;
      const [bx, by] = p.bloom;
      const side = p.lean < 0 ? -1 : 1;
      const head = Array.from({ length: 7 }, (_, k) => {
        const a = (k / 6) * Math.PI * 2 + i;
        const d = k === 6 ? 0 : 7.2;
        return `<circle class="f-${k % 2 ? "umbrella" : "scarf"}" cx="${n(bx + Math.cos(a) * d)}" cy="${n(by + Math.sin(a) * d)}" r="${n(between(pr, 4.6, 5.6))}"/>`;
      }).join("");
      const specks = Array.from({ length: 5 }, () => {
        const a = pr() * Math.PI * 2;
        const d = between(pr, 1, 8);
        return `<circle class="f-lamp" cx="${n(bx + Math.cos(a) * d)}" cy="${n(by + Math.sin(a) * d)}" r="1"/>`;
      }).join("");
      const rime = `<g class="cl-pop" style="--pop-d:${hundredths(p.at + 0.5)}s">${Array.from(
        { length: 4 },
        () => {
          const a = pr() * Math.PI * 2;
          const d = between(pr, 3, 10);
          return `<circle class="f-frost" cx="${n(bx + Math.cos(a) * d)}" cy="${n(by + Math.sin(a) * d)}" r="1.5"/>`;
        },
      ).join("")}</g>`;
      const base: Pt = [p.x, soil - 4];
      return `<g class="cl-sway" style="transform-origin:${p.x}px ${soil}px;--sway:${n(2.4 + i * 0.3)}s">${[
        leaf(p.x - 21, 98, 10.5, base, 4130 + i * 4),
        leaf(p.x + 22, 96, 11, base, 4131 + i * 4),
        pencil(
          curve([
            [p.x, soil],
            [(p.x + nx) / 2 - side * 2, (soil + ny) / 2],
            [nx, ny],
          ]),
          "grass-dark",
          2.6,
        ),
        `<g class="cl-droop" style="transform-origin:${nx}px ${ny}px;--lean:${p.lean}deg;--dd:${p.at}s">${pencil(
          curve([
            [nx, ny],
            [(nx + bx) / 2 + side * 1.5, (ny + by) / 2],
            [bx, by + 6],
          ]),
          "grass-dark",
          2.2,
        )}${head}${specks}${rime}</g>`,
        leaf(p.x - 9, 103, 9, base, 4132 + i * 4),
        leaf(p.x + 9, 104, 8.5, base, 4133 + i * 4),
      ].join("")}</g>`;
    })
    .join("");
  const petals = plants
    .flatMap((p) => {
      const turn = (p.lean * Math.PI) / 180;
      const [dx, dy] = [p.bloom[0] - p.node[0], p.bloom[1] - p.node[1]];
      const hx = p.node[0] + dx * Math.cos(turn) - dy * Math.sin(turn);
      const hy = p.node[1] + dx * Math.sin(turn) + dy * Math.cos(turn);
      return [0, 1, 2].map((k) => {
        const x = Math.max(
          38,
          Math.min(222, hx + (k - 1) * 11 + between(r, -3, 3)),
        );
        const y = 110.5 + (k % 2);
        return `<g class="cl-petal" style="transform-origin:${n(x)}px ${y}px;--px:${n(hx - x)}px;--py:${n(hy - y)}px;--pd:${hundredths(p.at + 0.45 + k * 0.22)}s"><ellipse class="f-${k % 2 ? "scarf" : "umbrella"}" cx="${n(x)}" cy="${y}" rx="3.6" ry="2.2" transform="rotate(${n(between(r, -30, 30))} ${n(x)} ${y})"/></g>`;
      });
    })
    .join("");
  const backdrop = [
    path(tornRect(4, 4, W - 8, H - 8, r, { amp: 2 }), "dusk"),
    path(
      tornRect(4, 4, W - 8, 52, r, {
        amp: 4,
        torn: [true, true, true, true],
      }),
      "dusk-deep",
    ),
    `<circle class="f-lamp" cx="40" cy="32" r="11"/><circle class="f-dusk-deep" cx="45.5" cy="29" r="10"/>`,
    ...[
      [84, 22],
      [128, 14],
      [170, 28],
      [214, 18],
    ].map(
      ([x, y], i) =>
        `<path class="f-white cl-twinkle" style="transform-origin:${x}px ${y}px;--tw:${n(-i * 0.6)}s" d="M${x} ${y - 4}L${x + 1} ${y - 1}L${x + 4} ${y}L${x + 1} ${y + 1}L${x} ${y + 4}L${x - 1} ${y + 1}L${x - 4} ${y}L${x - 1} ${y - 1}Z"/>`,
    ),
    path(
      cut(
        [
          [6, 124],
          [6, 100],
          [34, 100],
          [34, 92],
          [72, 92],
          [72, 104],
          [118, 104],
          [118, 96],
          [150, 96],
          [150, 106],
          [204, 106],
          [204, 94],
          [232, 94],
          [232, 102],
          [254, 102],
          [254, 124],
        ],
        r,
        0.5,
      ),
      "dusk-deep",
      undefined,
      'opacity="0.8"',
    ),
    ...[
      [16, 106],
      [44, 98],
      [58, 108],
      [128, 102],
      [214, 100],
      [240, 110],
    ].map(([x, y]) => path(cutRect(x, y, 4, 5, r, 0.1), "window")),
  ].join("");
  const rail = [
    pencil(
      Array.from(
        { length: 13 },
        (_, i) => `M${14 + i * 19.4} 126L${14 + i * 19.4} 196`,
      ).join(""),
      "ink",
      2.6,
    ),
    path(cutRect(4, 121, W - 8, 6, r, 0.3), "ink"),
    drawn(
      line([8, 120.4], [W - 8, 120.4], r, { roughness: 0.3, double: false }),
      "frost",
      1.8,
      2.5,
      1.1,
    ),
  ].join("");
  const fr = rng(4106);
  const box = [
    path(
      cut(
        [
          [38, 114],
          [222, 114],
          [214, 162],
          [46, 162],
        ],
        r,
        0.5,
      ),
      "red-granite",
    ),
    path(cutRect(33, 109, 194, 9, r, 0.4), "brick"),
    pencil("M50 156L210 156", "red-granite-dark", 1.2, 'opacity="0.7"'),
    ...[56, 78, 188, 206, 68, 198].map((x, i) => {
      const y = between(fr, 150, 160);
      return `<g class="cl-rime-grow" style="transform-origin:${x}px ${n(y)}px;--rg:${hundredths(2.7 + i * 0.16)}s">${pencil(fern(x, y, between(fr, 20, 30), fr), "frost", 1.2)}</g>`;
    }),
  ].join("");
  const tag = [
    pencil("M112 112L116 128M148 112L144 128", "kraft", 1.2),
    `<g transform="rotate(-2 130 141)">${[
      path(cutRect(88, 127, 84, 28, r, 0.4), "notebook"),
      `<g class="cl-write" style="--d:4.7s;--write:1s">${text(130, 138.5, "made it to", 11.5, "pencil", 'font-weight="700" text-anchor="middle"')}${text(130, 152.5, monthDay(firstFrost), 17, "ink", 'font-weight="700" text-anchor="middle"')}</g>`,
    ].join("")}</g>`,
  ].join("");
  const sunk = level(low);
  const reading = (cls: string, value: string) =>
    `<text class="cl-hand f-frost ${cls}" x="239" y="50" font-size="15" font-weight="700" text-anchor="middle">${value}</text>`;
  const signed = (value: number) => f1(value).replace("-", "−");
  const thermometer = [
    `<rect class="f-wall" x="230" y="56" width="18" height="66" rx="4"/>`,
    `<rect class="f-cloud-shade" x="237.3" y="62" width="3.4" height="50" rx="1.7"/>`,
    pencil(
      [-10, -5, 0, 5, 10]
        .map(
          (t) => `M${t === 0 ? 232 : 233.5} ${n(level(t))}L236 ${n(level(t))}`,
        )
        .join(""),
      "ink",
      1,
    ),
    `<text class="cl-print f-ink" x="244.5" y="${zero + 2.6}" font-size="7" font-weight="700" text-anchor="middle">0</text>`,
    `<g class="cl-mercury-sink" style="transform-origin:239px 112px;--from:${hundredths((112 - level(6)) / (112 - sunk))}"><rect class="f-stamp" x="237.6" y="${n(sunk)}" width="2.8" height="${n(112 - sunk)}"/></g>`,
    `<circle class="f-stamp" cx="239" cy="114.5" r="4.4"/>`,
    `<g class="cl-pop" style="--pop-d:2.9s">${reading("u-metric", `${signed(low)}°`)}${reading("u-imperial", `${signed(toF(low))}°`)}</g>`,
  ].join("");
  return {
    w: W,
    h: H,
    layers: [
      { x: 0, y: 0, w: W, h: H, svg: backdrop, className: "cl-base" },
      { x: 0, y: 0, w: W, h: H, svg: rail + thermometer, className: "cl-flat" },
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: flowers,
        className: "cl-flat",
        enter: { delay: 0.25, y: 12, kind: "place" },
      },
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: box + petals + tag,
        enter: { delay: 0.1, y: 12, kind: "place" },
      },
    ],
  };
}

// A Helsinki snow globe that is shaken once for each snowy day: the flakes
// swirl up around the cathedral, drift down and melt before they settle, so
// the grass stays green and the plaque keeps reading zero.
export function snowGlobeScene(snowDays: string[], coverDays: number): Scene {
  const r = rng(4201);
  const [cx, cy, rad] = [130, 88, 70];
  const shakes = snowDays.slice(0, 5);
  const every = 1.7;
  const begin = 0.9;
  const settled = begin + shakes.length * every;
  const tower = (x: number) =>
    [
      path(cutRect(x - 5, 90, 10, 18, r, 0.2), "wall"),
      path(`M${x - 6.5} 90A6.5 7.5 0 0 1 ${x + 6.5} 90Z`, "copper"),
      pencil(`M${x} 82.5L${x} 78`, "sun", 1.2),
    ].join("");
  const cathedral = [
    tower(101),
    tower(159),
    path(cutRect(95, 108, 70, 18, r, 0.3), "wall-shade"),
    path(cutRect(104, 100, 52, 26, r, 0.3), "wall"),
    path(
      cut(
        [
          [104, 100],
          [130, 89],
          [156, 100],
        ],
        r,
        0.2,
      ),
      "wall",
    ),
    pencil("M104 100L130 89L156 100", "wall-shade", 1.3),
    pencil(
      [110, 118, 126, 134, 142, 150]
        .map((x) => `M${x} 102.5L${x} 125`)
        .join(""),
      "wall-shade",
      2.2,
    ),
    path(cutRect(119, 68, 22, 23, r, 0.2), "wall"),
    pencil(
      [123, 127.5, 132.5, 137].map((x) => `M${x} 71L${x} 88`).join(""),
      "wall-shade",
      1.4,
    ),
    path("M115 68A15 16 0 0 1 145 68Z", "copper"),
    pencil("M121 60A10 11 0 0 1 126 54", "verdigris", 1.6),
    path(cutRect(128, 46.5, 4, 6.5, r, 0.1), "wall"),
    pencil("M130 46.5L130 38.5M127.2 41.5L132.8 41.5", "sun", 1.5),
    path(
      cut(
        [
          [92, 134],
          [168, 134],
          [163, 126],
          [97, 126],
        ],
        r,
        0.3,
      ),
      "wall-shade",
    ),
    pencil("M95 130L165 130", "wall", 1.2),
  ].join("");
  const gr = rng(4211);
  const within = (y: number) =>
    Math.sqrt(Math.max(0, rad * rad - (y - cy) ** 2)) - 6;
  const flake = (kind: string, timing: string) => {
    const ey = between(gr, 106, 127);
    const ex = cx + between(gr, -1, 1) * within(ey);
    const ay = between(gr, 30, 74);
    const ax = cx + between(gr, -1, 1) * within(ay);
    return `<circle class="f-white ${kind}" cx="${n(ex)}" cy="${n(ey)}" r="${n(between(gr, 1.5, 2.7))}" style="--ax:${n(ax - ex)}px;--ay:${n(ay - ey)}px;--sx:${n(between(gr, -14, 14))}px;--sy:${n(between(gr, 2, 14))}px;${timing}"/>`;
  };
  const swirl = Array.from({ length: 34 }, () =>
    flake(
      "cl-globe-flake",
      `--gd:${hundredths(begin + 0.12 + gr() * 0.22)}s;--gp:${every}s;--gn:${shakes.length}`,
    ),
  ).join("");
  const drift = Array.from({ length: 6 }, (_, i) =>
    flake("cl-globe-drift", `--gd:${hundredths(settled + 0.4 + i * 0.9)}s`),
  ).join("");
  const still = Array.from({ length: 16 }, () => {
    const y = between(gr, 34, 118);
    return `<circle class="f-white" cx="${n(cx + between(gr, -1, 1) * within(y))}" cy="${n(y)}" r="${n(between(gr, 1.5, 2.6))}"/>`;
  }).join("");
  const inside = [
    `<circle class="f-dusk" cx="${cx}" cy="${cy}" r="${rad}"/>`,
    path(
      tornRect(50, 10, 160, 52, r, {
        amp: 4,
        torn: [false, false, true, false],
      }),
      "dusk-deep",
    ),
    `<ellipse class="f-grass" cx="${cx}" cy="170" rx="84" ry="40"/>`,
    pencil(
      [74, 88, 174, 186, 180]
        .map(
          (x, i) =>
            `M${x} ${133 + (i % 2) * 5}l-2.5 -5M${x} ${133 + (i % 2) * 5}l1.5 -6.5`,
        )
        .join(""),
      "grass-dark",
      1.4,
    ),
    cathedral,
    swirl,
    drift,
    `<g class="cl-still">${still}</g>`,
  ].join("");
  const plaque =
    coverDays === 0
      ? unitText(
          cx,
          177.5,
          "0 cm",
          "0 in",
          17,
          'font-weight="700" text-anchor="middle"',
        )
      : text(
          cx,
          177.5,
          `${coverDays} day${coverDays === 1 ? "" : "s"}`,
          16,
          "ink",
          'font-weight="700" text-anchor="middle"',
        );
  const globe = `<g class="cl-globe-shake" style="transform-origin:${cx}px 190px;--gd:${begin}s;--gp:${every}s;--gn:${shakes.length}">${[
    `<clipPath id="cl-globe-glass"><circle cx="${cx}" cy="${cy}" r="${rad}"/></clipPath>`,
    `<g clip-path="url(#cl-globe-glass)">${inside}</g>`,
    `<circle class="s-ink" cx="${cx}" cy="${cy}" r="${rad}" fill="none" stroke-width="1.8" opacity="0.85"/>`,
    pencil("M78 62A60 60 0 0 1 108 30", "white", 3.4, 'opacity="0.5"'),
    pencil("M73 78A60 60 0 0 1 74.5 71", "white", 3.4, 'opacity="0.5"'),
    path(
      cut(
        [
          [84, 150],
          [176, 150],
          [187, 191],
          [73, 191],
        ],
        r,
        0.5,
      ),
      "trunk",
    ),
    `<ellipse class="f-kraft-dark" cx="${cx}" cy="151" rx="47" ry="6"/>`,
    pencil("M80 186L180 186", "kraft-dark", 1.6, 'opacity="0.7"'),
    `<rect class="f-lamp" x="103" y="162" width="54" height="21" rx="3"/>`,
    plaque,
  ].join("")}</g>`;
  const dates = shakes
    .map(
      (date, i) =>
        `<g class="cl-pop" style="--pop-d:${hundredths(begin + i * every)}s">${text(6, 66 + i * 19, monthDay(date), 15.5, "ink", 'font-weight="700"')}</g>`,
    )
    .join("");
  const notes = [
    text(6, 44, "snow on", 14, "ink", 'font-weight="600" opacity="0.7"'),
    dates,
    coverDays === 0
      ? `<g class="cl-pop" style="--pop-d:${hundredths(settled + 0.3)}s">${text(207, 52, "none", 17, "ink", 'font-weight="700" transform="rotate(-4 207 52)"')}${text(207, 68, "stayed", 17, "ink", 'font-weight="700" transform="rotate(-4 207 68)"')}${pencil(
          `${curve([
            [222, 74],
            [216, 96],
            [197, 118],
          ])}${arrowTip([197, 118], [210, 104], 5.5)}`,
          "ink",
          1.5,
        )}</g>`
      : "",
  ].join("");
  return {
    w: W,
    h: H,
    layers: [
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: globe,
        enter: { delay: 0.1, y: 18, kind: "place" },
      },
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: notes,
        className: "cl-flat",
        enter: { delay: 0, kind: "fade" },
      },
    ],
  };
}

// Three rain gauges for the thirds of the month, filled to the rain each
// caught, with a dashed line at the normal.
export function gaugesScene(days: ReportDay[]): Scene {
  const cuts = [
    [1, 10],
    [11, 20],
    [21, 31],
  ];
  const thirds = cuts
    .map(([a, b]) => {
      const sel = days.filter((d) => {
        const dom = Number(d.date.slice(8));
        return dom >= a && dom <= b;
      });
      if (sel.length === 0) return null;
      const first = days.indexOf(sel[0]);
      const before = first > 0 ? days[first - 1].n96.precip_cum : 0;
      return {
        label: `${a}–${Number(sel.at(-1)?.date.slice(8))}`,
        mm: sel.reduce((s, d) => s + d.precip_mm, 0),
        normal: (sel.at(-1)?.n96.precip_cum ?? 0) - before,
      };
    })
    .filter((t) => t !== null);
  const top = 58;
  const bottom = 166;
  const max = Math.max(...thirds.flatMap((t) => [t.mm, t.normal])) * 1.12;
  const y = (mm: number) => bottom - ((bottom - top) * mm) / max;
  const gw = 44;
  const xs = thirds.map((_, i) => 36 + i * 76);
  const most = Math.max(...thirds.map((t) => t.mm));
  const takes = thirds.map((t) => 0.5 + (1.9 * t.mm) / most);
  const begins = takes.map(
    (_, i) => 0.4 + takes.slice(0, i).reduce((sum, v) => sum + v + 0.15, 0),
  );
  const done = (begins.at(-1) ?? 0) + (takes.at(-1) ?? 0);
  const svg = thirds
    .map((t, i) => {
      const x = xs[i];
      const gr = rng(4310 + i);
      const drops = [0, 1]
        .map(
          (k) =>
            `<g class="cl-gauge-drop" style="--gdd:${n(begins[i] + k * 0.24)}s;--gdn:${Math.max(1, Math.floor((takes[i] + 0.1 - k * 0.24) / 0.48))};--gdy:${n(y(t.mm) - top - 6)}px">${path(`M${x + 15 + k * 13} ${top - 2}c3 4.5 3 7.5 0 7.5c-3 0 -3 -3 0 -7.5Z`, "water")}</g>`,
        )
        .join("");
      const fill = `<g class="cl-gauge-fill" style="transform-origin:${x + gw / 2}px ${bottom}px;--gfd:${n(begins[i])}s;--gft:${n(takes[i])}s">${path(cutRect(x + 2, y(t.mm), gw - 4, bottom - y(t.mm), gr, 0.4), "water")}${pencil(line([x + 3, y(t.mm) + 1], [x + gw - 3, y(t.mm) + 1], gr, { double: false }), "water-deep", 1.6)}</g>`;
      const tube = [
        path(
          cutRect(x, top - 8, gw, bottom - top + 8, gr, 0.5),
          "glass",
          undefined,
          'opacity="0.75"',
        ),
        path(
          cut(
            [
              [x - 8, top - 18],
              [x + gw + 8, top - 18],
              [x + gw, top - 6],
              [x, top - 6],
            ],
            gr,
            0.4,
          ),
          "slate",
        ),
      ].join("");
      const ticks = pencil(
        Array.from({ length: 5 }, (_, k) => {
          const ty = top + 12 + k * 22;
          return `M${x + gw - 9} ${ty}L${x + gw - 2} ${ty}`;
        }).join(""),
        "pencil",
        1,
      );
      const normal = pencil(
        `M${x - 4} ${n(y(t.normal))}L${x + gw + 4} ${n(y(t.normal))}`,
        "stamp",
        2,
        'stroke-dasharray="5 4"',
      );
      const value = `<g class="cl-pop" style="--pop-d:${n(begins[i] + takes[i] - 0.25)}s">${unitText(
        x + gw / 2,
        bottom + 22,
        `${f1(t.mm, 0)} mm`,
        `${f1(toIn(t.mm), 1)} in`,
        17,
        'font-weight="700" text-anchor="middle"',
      )}</g>`;
      const dates = text(
        x + gw / 2,
        20,
        t.label,
        15,
        "slate",
        'font-weight="600" text-anchor="middle"',
      );
      const drips =
        t.mm > t.normal
          ? Array.from(
              { length: 3 },
              (_, k) =>
                `<g class="cl-drizzle" style="--zd:${n(begins[i] + k * 0.3)}s">${pencil(`M${n(x + 12 + k * 10)} ${top - 30}l-1.5 7`, "rain", 1.8)}</g>`,
            ).join("")
          : "";
      return tube + drops + fill + ticks + normal + value + dates + drips;
    })
    .join("");
  const key = `<g class="cl-pop" style="--pop-d:${n(done + 0.2)}s">${pencil("M176 209L194 209", "stamp", 2, 'stroke-dasharray="5 4"')}${text(198, 214, "normal", 14, "stamp", 'font-weight="600"')}</g>`;
  return {
    w: W,
    h: H + 16,
    layers: [
      {
        x: 0,
        y: 0,
        w: W,
        h: H + 16,
        svg:
          boil(
            (rr) =>
              pencil(
                line([10, bottom + 1], [W - 10, bottom + 1], rr, {
                  double: false,
                }),
                "ink",
                1.4,
              ),
            4320,
          ) + svg,
        className: "cl-flat",
        enter: { delay: 0.1, y: 20, kind: "place" },
      },
      { x: 0, y: 0, w: W, h: H + 16, svg: key, className: "cl-flat" },
    ],
  };
}

// A cat on the floor under a window, playing the month day by day: a patch
// of sun falls across it on the sunny days and it stretches out to bask,
// and it curls up asleep through the gray ones. Each day's sunshine is a
// dot on the skirting board.
export function sunbeamCatScene(days: SunDay[]): Scene {
  const r = rng(4401);
  const count = days.length;
  const month = count * 0.24;
  const last = days[count - 1];
  const glow = (d: SunDay) => hundredths(Math.min(1, d.sun_h / 5));
  const basks = (d: SunDay) => d.sun_h >= 2;
  const at = (i: number) => `${hundredths((i / count) * 100)}%`;
  const frames = (css: (d: SunDay) => string) =>
    `${days.map((d, i) => `${at(i)}{${css(d)}}`).join("")}100%{${css(last)}}`;
  const shown = (on: boolean) => (on ? "visible" : "hidden");
  const reach = 22;
  const spells: [number, number][] = [];
  days.forEach((d, i) => {
    if (!basks(d)) return;
    const open = spells[spells.length - 1];
    if (open && open[1] === i) open[1] = i + 1;
    else spells.push([i, i + 1]);
  });
  const slide = [
    spells[0]?.[0] === 0 ? "" : `0%{transform:translateX(${-reach}px)}`,
    ...spells.map(
      ([a, b]) =>
        `${at(a)}{transform:translateX(${-reach}px)}${at(b)}{transform:translateX(${reach}px)}`,
    ),
    spells[spells.length - 1]?.[1] === count
      ? ""
      : `100%{transform:translateX(${spells.length ? reach : -reach}px)}`,
  ].join("");
  const rests = spells.length ? reach : -reach;
  const style = `<style>@keyframes cl-sunbeam{${frames((d) => `opacity:${glow(d)}`)}}@keyframes cl-cat-curl{${frames((d) => `visibility:${shown(!basks(d))}`)}}@keyframes cl-cat-bask{${frames((d) => `visibility:${shown(basks(d))}`)}}@keyframes cl-sunbeam-slide{${slide}}</style>`;
  const lit = `--from:${glow(days[0])};--to:${glow(last)}`;
  const pose = (on: (d: SunDay) => boolean) =>
    `--from:${shown(on(days[0]))};--to:${shown(on(last))}`;

  const room = [
    path(
      tornRect(-2, 138, W + 4, 64, r, {
        amp: 1.5,
        torn: [true, false, false, false],
      }),
      "path",
    ),
    pencil(
      "M0 156L260 156M0 174L260 174M0 190L260 190M70 139L70 156M190 139L190 156M24 156L24 174M130 156L130 174M226 156L226 174M84 174L84 190M176 174L176 190",
      "kraft-dark",
      1,
      'opacity="0.55"',
    ),
    path(cutRect(-2, 127, W + 4, 12, r, 0.4), "wall-shade"),
    pencil(
      line([0, 127], [W, 127], r, { roughness: 0.3, double: false }),
      "ink",
      1,
      'opacity="0.35"',
    ),
  ].join("");
  const pane = `<clipPath id="cl-sunbeam-pane"><rect x="24" y="18" width="72" height="78"/></clipPath><g clip-path="url(#cl-sunbeam-pane)">${[
    `<rect class="f-rain-cloud" x="24" y="18" width="72" height="78"/>`,
    path(
      curve(
        [
          [20, 50],
          [34, 38],
          [52, 44],
          [66, 34],
          [84, 42],
          [100, 36],
          [100, 62],
          [20, 62],
        ],
        true,
      ),
      "rain-cloud-shade",
    ),
    path(
      curve(
        [
          [20, 78],
          [40, 66],
          [58, 74],
          [78, 64],
          [100, 72],
          [100, 98],
          [20, 98],
        ],
        true,
      ),
      "rain-cloud-shade",
      undefined,
      'opacity="0.7"',
    ),
    `<g class="cl-sunbeam" style="${lit}"><rect class="f-sky" x="24" y="18" width="72" height="78"/><circle class="f-glow" cx="72" cy="44" r="19"/><circle class="f-sun" cx="72" cy="44" r="11"/>${path(
      curve(
        [
          [20, 86],
          [36, 78],
          [52, 84],
          [70, 80],
          [70, 98],
          [20, 98],
        ],
        true,
      ),
      "cloud",
    )}</g>`,
  ].join("")}</g>`;
  const frame: Pt[] = [
    [18, 12],
    [102, 12],
    [102, 102],
    [18, 102],
  ];
  const windowFrame = [
    path(cutRect(18, 12, 84, 90, r, 0.4), "wall-shade"),
    pane,
    path(cutRect(58, 18, 4, 78, r, 0.2), "wall-shade"),
    path(cutRect(24, 55, 72, 4, r, 0.2), "wall-shade"),
    pencil(
      outline(frame, r, { roughness: 0.4, double: false }),
      "ink",
      1.1,
      'opacity="0.6"',
    ),
    path(cutRect(12, 101, 96, 6, r, 0.3), "wall"),
    pencil(
      line([12, 107], [108, 107], r, { roughness: 0.3, double: false }),
      "ink",
      1,
      'opacity="0.4"',
    ),
  ].join("");
  const patch = `<g class="cl-sunbeam-slide" style="--from:${-reach}px;--to:${rests}px"><g class="cl-sunbeam" style="${lit}">${[
    path(
      "M100 146L206 146L232 194L118 194Z",
      "lamp",
      undefined,
      'opacity="0.9"',
    ),
    pencil("M153 146L175 194M108.5 169L218.5 169", "path", 3.5),
  ].join("")}</g></g>`;

  const ear = (pts: Pt[]) => path(polygon(pts), "slate");
  const curled = `<g class="cl-cat-pose cl-cat-curl" style="${pose((d) => !basks(d))}">${[
    `<g class="cl-breathe" style="transform-origin:168px 188px">${[
      `<ellipse class="f-slate" cx="168" cy="173" rx="27" ry="15"/>`,
      pencil(
        "M160 160C164 166 164 172 161 179M170 159C174 166 174 172 171 180M180 161C183 167 183 172 181 178",
        "ink",
        1.6,
        'opacity="0.45"',
      ),
    ].join("")}</g>`,
    pencil("M192 176C198 190 172 193 152 187", "slate", 7),
    pencil("M157 188.4L152 187", "ink", 7),
    ear([
      [138, 168],
      [139, 157.5],
      [146, 165],
    ]),
    ear([
      [147, 164.5],
      [153, 157],
      [155, 167],
    ]),
    `<circle class="f-slate" cx="146" cy="174" r="10.5"/>`,
    pencil("M140.5 174q2 2 4 0M148 174q2 2 4 0", "ink", 1.2),
    `<circle class="f-skin" cx="146" cy="178" r="1.3"/>`,
    pencil(
      "M138 178l-6 -1M138 179.6l-6 1.6M154 178l6 -1M154 179.6l6 1.6",
      "ink",
      0.7,
      'opacity="0.6"',
    ),
    ...[0, 1].map(
      (i) =>
        `<g class="cl-z" style="--zd:${n(i * 1.4)}s">${text(128 - i * 7, 154 - i * 12, "z", 12 + i * 4, "ink", 'font-weight="700" opacity="0.7"')}</g>`,
    ),
  ].join("")}</g>`;
  const basking = `<g class="cl-cat-pose cl-cat-bask" style="${pose(basks)}">${[
    `<g class="cl-tail" style="transform-origin:204px 170px">${pencil("M204 170C216 169 225 162 223 150", "slate", 6)}${pencil("M223.6 154L223 150", "ink", 6)}</g>`,
    pencil("M196 177L221 183M194 181L217 190", "slate", 6.5),
    `<circle class="f-cloud" cx="222" cy="183.2" r="3.4"/><circle class="f-cloud" cx="218" cy="190.2" r="3.4"/>`,
    path(
      curve(
        [
          [132, 167],
          [150, 158],
          [180, 158.5],
          [204, 166],
          [207, 177],
          [191, 184],
          [151, 184],
          [134, 178],
        ],
        true,
      ),
      "slate",
    ),
    path(
      curve(
        [
          [142, 179],
          [160, 181.5],
          [186, 181.5],
          [199, 177],
          [188, 184],
          [152, 184],
        ],
        true,
      ),
      "cloud-shade",
      undefined,
      'opacity="0.85"',
    ),
    pencil(
      "M160 160C163 165 163 170 161 176M172 159.5C175 165 175 170 173 176M184 161C187 166 187 170 185 175",
      "ink",
      1.6,
      'opacity="0.45"',
    ),
    pencil("M140 176L109 174M141 181L111 183.5", "slate", 6.5),
    `<circle class="f-cloud" cx="107.5" cy="174" r="3.4"/><circle class="f-cloud" cx="109.5" cy="183.6" r="3.4"/>`,
    ear([
      [120, 160.5],
      [120.5, 150],
      [128, 157.5],
    ]),
    ear([
      [129, 157],
      [135, 149.5],
      [137, 159.5],
    ]),
    `<circle class="f-slate" cx="128" cy="166.5" r="10.5"/>`,
    pencil("M122.5 167q2 -2.2 4 0M130 167q2 -2.2 4 0", "ink", 1.2),
    `<circle class="f-skin" cx="128" cy="170.5" r="1.3"/>`,
    pencil(
      "M120 170.5l-6 -1.4M120 172l-6 1.2M136 170.5l6 -1.4M136 172l6 1.2",
      "ink",
      0.7,
      'opacity="0.6"',
    ),
  ].join("")}</g>`;

  const span = 228;
  const dayX = (i: number) => 16 + (i * span) / Math.max(1, count - 1);
  const strip = [
    pencil(
      days.map((_, i) => `M${n(dayX(i))} 129.5L${n(dayX(i))} 136.5`).join(""),
      "ink",
      0.9,
      'opacity="0.3"',
    ),
    ...days.map((d, i) =>
      d.sun_h < 0.05
        ? ""
        : `<g class="cl-pop" style="--pop-d:${hundredths(0.8 + i * 0.24)}s"><circle class="f-sun" cx="${n(dayX(i))}" cy="133" r="${n(1.2 + 3 * Math.sqrt(Math.min(1, d.sun_h / 7)))}"/></g>`,
    ),
    `<g class="cl-day-marker" style="--span:${span}px">${path("M12.5 119.5L19.5 119.5L16 125.5Z", "ink")}</g>`,
    `<text class="cl-print f-ink" x="16" y="148" font-size="7.5" font-weight="700" text-anchor="middle" opacity="0.6">1</text>`,
    `<text class="cl-print f-ink" x="${16 + span}" y="148" font-size="7.5" font-weight="700" text-anchor="middle" opacity="0.6">${count}</text>`,
  ].join("");
  const hours = days.reduce((sum, d) => sum + d.sun_h, 0);
  const label = `<g class="cl-write" style="--d:${hundredths(month)}s;--write:0.9s">${text(184, 52, `${Math.round(hours)} h of sun`, 25, "ink", 'font-weight="700" text-anchor="middle" transform="rotate(-3 184 52)"')}</g>`;
  const vars = { month: `${hundredths(month)}s`, days: count };
  return {
    w: W,
    h: H,
    layers: [
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: style + room + strip,
        className: "cl-base",
        vars,
      },
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: windowFrame,
        vars,
        enter: { delay: 0.1, y: -10, kind: "place" },
      },
      { x: 0, y: 0, w: W, h: H, svg: patch, className: "cl-flat", vars },
      { x: 0, y: 0, w: W, h: H, svg: curled + basking, vars },
      { x: 0, y: 0, w: W, h: H, svg: label, className: "cl-flat" },
    ],
  };
}

// A cup anemometer that spins in the wind until rime and icicles seize it,
// as Kaisaniemi's did late in the month.
export function anemometerScene(mean: number): Scene {
  const r = rng(4501);
  const hub: Pt = [130, 70];
  const rotor = [0, 120, 240]
    .map((a) => {
      const rad = (a * Math.PI) / 180;
      const tip: Pt = [Math.cos(rad) * 50, Math.sin(rad) * 50];
      const side = (a / 120) % 2 === 0 ? 1 : -1;
      return [
        pencil(`M0 0L${n(tip[0])} ${n(tip[1])}`, "ink", 3.2),
        `<circle class="f-slate" cx="${n(tip[0])}" cy="${n(tip[1])}" r="12"/>`,
        `<circle class="f-ink" cx="${n(tip[0] + side * 3)}" cy="${n(tip[1])}" r="7" opacity="0.6"/>`,
      ].join("");
    })
    .join("");
  const cups: Pt[] = [0, 120, 240].map((a) => {
    const rad = (a * Math.PI) / 180;
    return [hub[0] + Math.cos(rad) * 50, hub[1] + Math.sin(rad) * 50 * 0.5];
  });
  const rime = cups
    .map(
      ([cx, cy]) =>
        `<ellipse class="f-frost" cx="${n(cx)}" cy="${n(cy - 3)}" rx="13" ry="5"/>`,
    )
    .join("");
  const icicles = cups
    .flatMap(([cx, cy], c) =>
      Array.from({ length: 3 }, (_, i) => {
        const x = cx - 7 + i * 7 + between(r, -1, 1);
        const top = cy + 3;
        return `<g class="cl-icicle" style="transform-origin:${n(x)}px ${n(top)}px;--id:${n(4.6 + c * 0.25 + i * 0.18)}s">${path(
          `M${n(x - 2.5)} ${n(top)}L${n(x + 2.5)} ${n(top)}L${n(x)} ${n(top + between(r, 9, 17))}Z`,
          "frost",
        )}</g>`;
      }),
    )
    .join("");
  const mast = [
    path(cutRect(126, 74, 8, 126, r, 0.4), "slate"),
    `<ellipse class="f-ink" cx="130" cy="72" rx="8" ry="5"/>`,
    pencil(line([110, 120], [150, 120], r, { double: false }), "slate", 2.4),
  ].join("");
  const lines: Pt[][] = [
    [
      [6, 46],
      [40, 40],
      [70, 46],
    ],
    [
      [10, 120],
      [44, 114],
      [80, 120],
    ],
  ];
  const gusts = lines
    .map((pts, i) =>
      pencil(
        curve(pts),
        "pencil",
        1.8,
        `pathLength="1" style="--gd:${n(0.4 + i * 0.3)}s"`,
        "cl-gust-long",
      ),
    )
    .join("");
  const label = unitText(
    170,
    156,
    `${f1(mean)} m/s`,
    `${f1(mean * 2.23694)} mph`,
    22,
    'font-weight="700" transform="rotate(-4 170 156)"',
  );
  const query = `<g class="cl-stamp" style="--sd:6.2s;--so:204px 46px">${text(196, 58, "?", 36, "stamp", 'font-weight="700"')}${pencil(ellipse(204, 46, 18, 20, rng(4502), { double: false }), "stamp", 1.4)}</g>`;
  return {
    w: W,
    h: H,
    layers: [
      { x: 0, y: 0, w: W, h: H, svg: mast + gusts, className: "cl-flat" },
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: `<g transform="translate(${hub[0]} ${hub[1]}) scale(1 0.5)"><g class="cl-anemo-spin">${rotor}</g></g>`,
      },
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: `<g class="cl-pop" style="--pop-d:4.3s">${rime}</g>${icicles}${query}`,
        className: "cl-flat",
      },
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: `<g class="cl-write">${label}</g>`,
        className: "cl-flat",
        enter: { delay: 0.5, kind: "fade" },
      },
    ],
  };
}

// A coat rack for a month that stayed mild: the raincoat gets a tally mark
// for every mild day while the parka, hat and mittens gather cobwebs, and
// they only come into use on the first day with a mean below freezing.
export function coatRackScene(soFar: number, firstCold: string | null): Scene {
  const r = rng(4601);
  const mild = firstCold ? Number(firstCold.slice(8)) - 1 : soFar;
  const cold = Math.max(0, soFar - mild);
  const begin = 1;
  const tick = 0.1;
  const turn = begin + mild * tick + 0.4;
  const hooks = [50, 116, 176, 226];
  const hung = (i: number, swings: number, from: number, content: string) =>
    `<g class="cl-pin" style="transform-origin:${hooks[i]}px 50px;--pd:${n(0.3 + i * 0.12)}s"><g class="cl-coat-swing" style="transform-origin:${hooks[i]}px 50px;--cs:${hundredths(from)}s;--cn:${swings}">${content}</g></g>`;
  const rack = [
    path(cutRect(14, 30, 232, 12, r, 0.5), "kraft-dark"),
    pencil("M20 34L240 34.6M22 38.4L238 38", "trunk", 0.9, 'opacity="0.5"'),
    `<circle class="f-trunk" cx="24" cy="36" r="1.6"/><circle class="f-trunk" cx="236" cy="36" r="1.6"/>`,
    ...hooks.map((x) =>
      pencil(`M${x} 40L${x} 48C${x} 54 ${x + 7} 54 ${x + 7} 48`, "ink", 2.4),
    ),
  ].join("");
  const raincoat = [
    pencil("M50 49L50 57", "sun-deep", 1.6),
    path(
      cut(
        [
          [37, 68],
          [27, 113],
          [34, 115],
          [43, 80],
        ],
        r,
        0.4,
      ),
      "coat",
    ),
    path(
      cut(
        [
          [63, 68],
          [73, 113],
          [66, 115],
          [57, 80],
        ],
        r,
        0.4,
      ),
      "coat",
    ),
    path(
      cut(
        [
          [36, 66],
          [64, 66],
          [71, 130],
          [29, 130],
        ],
        r,
        0.5,
      ),
      "coat",
    ),
    path(
      curve(
        [
          [38, 67],
          [40, 58],
          [50, 54],
          [60, 58],
          [62, 67],
          [50, 71],
        ],
        true,
      ),
      "sun-deep",
    ),
    pencil("M50 71L50 129M35 100L42 100M58 100L65 100", "sun-deep", 1.4),
    ...[82, 96, 110].map(
      (y) => `<circle class="f-ink" cx="52.5" cy="${y}" r="1.3"/>`,
    ),
    ...[0, 1].map(
      (i) =>
        `<g class="cl-drizzle" style="--zd:${n(1 + i * 0.5)}s">${path(`M${36 + i * 26} 131c2.4 3.6 2.4 6 0 6c-2.4 0 -2.4 -2.4 0 -6Z`, "water-deep")}</g>`,
    ),
  ].join("");
  const parka = [
    pencil("M116 49L116 56", "dusk", 1.6),
    path(
      cut(
        [
          [97, 70],
          [84, 124],
          [93, 127],
          [104, 86],
        ],
        r,
        0.4,
      ),
      "dusk-deep",
    ),
    path(
      cut(
        [
          [135, 70],
          [148, 124],
          [139, 127],
          [128, 86],
        ],
        r,
        0.4,
      ),
      "dusk-deep",
    ),
    path(
      cut(
        [
          [96, 68],
          [136, 68],
          [144, 144],
          [88, 144],
        ],
        r,
        0.5,
      ),
      "dusk-deep",
    ),
    pencil(
      "M93 86L139 86M91 102L141 102M90 118L142 118M89 132L143 132",
      "dusk",
      1.3,
    ),
    pencil("M116 72L116 143", "lamp", 1.2, 'opacity="0.8"'),
    path(
      curve(
        [
          [99, 70],
          [101, 58],
          [116, 53],
          [131, 58],
          [133, 70],
          [116, 75],
        ],
        true,
      ),
      "dusk",
    ),
    pencil("M102 70C104 59 128 59 130 70", "kraft", 5.5),
    `<g class="cl-pop" style="--pop-d:${hundredths(turn + 0.7)}s">${[
      [100, 67],
      [108, 62.5],
      [124, 62.5],
      [132, 67],
      [94, 80],
      [138, 80],
      [112, 80],
    ]
      .map(([x, y]) => `<circle class="f-frost" cx="${x}" cy="${y}" r="1.7"/>`)
      .join("")}</g>`,
  ].join("");
  const hat = [
    `<circle class="f-white" cx="176" cy="57" r="6.5"/>`,
    path(
      curve(
        [
          [161, 86],
          [163, 70],
          [176, 62],
          [189, 70],
          [191, 86],
        ],
        true,
      ),
      "scarf",
    ),
    pencil("M165 76l5.5 -5l5.5 5l5.5 -5l5.5 5", "white", 1.6),
    path(cutRect(159, 83, 34, 10, r, 0.3), "white"),
    pencil(
      Array.from(
        { length: 7 },
        (_, i) => `M${163 + i * 4.4} 84.5L${163 + i * 4.4} 91.5`,
      ).join(""),
      "cloud-shade",
      1.2,
    ),
  ].join("");
  const mitten = (x: number, y: number, tilt: number) =>
    `<g transform="rotate(${tilt} ${x} ${y})">${[
      `<ellipse class="f-scarf" cx="${x + 8.5}" cy="${y + 10}" rx="4" ry="3"/>`,
      path(
        curve(
          [
            [x - 6.5, y + 4],
            [x + 6.5, y + 4],
            [x + 7.5, y + 16],
            [x, y + 23],
            [x - 7.5, y + 16],
          ],
          true,
        ),
        "scarf",
      ),
      path(cutRect(x - 7, y, 14, 6.5, r, 0.2), "white"),
    ].join("")}</g>`;
  const mittens = [
    pencil("M226 49L216 74M226 49L237 80", "ink", 0.9),
    mitten(216, 74, 8),
    mitten(237, 80, -6),
  ].join("");
  const cobweb = `<g class="cl-vanish" style="--sd:${hundredths(turn)}s">${[
    pencil(
      "M136 42L158 66M144 42L156 58M152 42L158 52M139 49L152 46M144 55L156 49M150 61L159 55",
      "pencil",
      0.8,
      'opacity="0.85"',
    ),
    ...[0, 1].map(
      (i) =>
        `<g class="cl-z" style="--zd:${n(i * 1.4)}s">${text(148 + i * 7, 96 - i * 12, "z", 12 + i * 4, "ink", 'font-weight="700" opacity="0.6"')}</g>`,
    ),
  ].join("")}</g>`;
  const boot = (x: number, top: number, tone: string, trim: string) =>
    path(
      cut(
        [
          [x, top],
          [x + 10, top],
          [x + 10.5, 160],
          [x + 17, 164],
          [x + 17, 170],
          [x, 170],
        ],
        r,
        0.3,
      ),
      tone,
    ) + path(cutRect(x - 0.6, top, 11.2, 5, r, 0.2), trim);
  const floor = [
    `<ellipse class="f-water" cx="50" cy="171.5" rx="27" ry="3.4" opacity="0.55"/>`,
    boot(32, 142, "tram", "tram-dark"),
    boot(52, 142, "tram", "tram-dark"),
    boot(100, 140, "trunk", "white"),
    boot(121, 140, "trunk", "white"),
    pencil(
      line([6, 170.5], [W - 6, 170.5], r, { roughness: 0.4, double: false }),
      "ink",
      1.3,
    ),
  ].join("");
  const tr = rng(4611);
  const mark = (i: number, x0: number, wait: number) => {
    const gx = x0 + Math.floor(i / 5) * 17;
    const stroke =
      i % 5 === 4
        ? line([gx - 2.5, 192], [gx + 12, 181.5], tr, {
            roughness: 0.4,
            double: false,
          })
        : line(
            [gx + (i % 5) * 3.2, 179.5],
            [gx + (i % 5) * 3.2 - 0.6, 194],
            tr,
            {
              roughness: 0.4,
              double: false,
            },
          );
    return drawn(stroke, "ink", 1.9, wait, 0.09);
  };
  const tallies = [
    ...Array.from({ length: mild }, (_, i) => mark(i, 10, begin + i * tick)),
    ...Array.from({ length: cold }, (_, i) =>
      mark(i, 104, turn + 0.3 + i * 0.25),
    ),
  ].join("");
  const labels = [
    `<g class="cl-write" style="--d:${hundredths(begin + mild * tick - 0.3)}s;--write:0.6s">${text(50, 23, `${mild} day${mild === 1 ? "" : "s"}`, 20, "ink", 'font-weight="700" text-anchor="middle" transform="rotate(-3 50 23)"')}</g>`,
    `<g class="cl-write" style="--d:${hundredths(turn)}s;--write:0.8s">${text(174, 23, firstCold ? `from ${monthDay(firstCold)}` : "not yet", 20, "ink", 'font-weight="700" text-anchor="middle" transform="rotate(2 174 23)"')}</g>`,
  ].join("");
  const mildSwings = Math.max(1, Math.ceil((mild * tick) / 0.6));
  return {
    w: W,
    h: H,
    layers: [
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: rack,
        enter: { delay: 0.05, y: -14, kind: "place" },
      },
      { x: 0, y: 0, w: W, h: H, svg: floor, className: "cl-flat" },
      {
        x: 0,
        y: 0,
        w: W,
        h: H,
        svg: [
          hung(0, mildSwings, begin, raincoat),
          hung(1, cold ? 2 : 0, turn, parka),
          hung(2, cold ? 2 : 0, turn + 0.15, hat),
          hung(3, cold ? 2 : 0, turn + 0.3, mittens),
          cold ? cobweb : cobweb.replace("cl-vanish", "cl-cobweb"),
        ].join(""),
      },
      { x: 0, y: 0, w: W, h: H, svg: tallies + labels, className: "cl-flat" },
    ],
  };
}
