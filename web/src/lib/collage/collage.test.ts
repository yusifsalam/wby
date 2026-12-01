import { describe, expect, it } from "vitest";
import data from "../../content/posts/2026/09/helsinki.json";
import october from "../../content/posts/2026/10/helsinki.json";
import november from "../../content/posts/2026/11/helsinki.json";
import type { MonthReport } from "../reportChart";
import { paletteCss } from "./palette";
import { cutRect, tape, torn } from "./paper";
import { boil, layerStyle } from "./scene";
import {
  clotheslineScene,
  doorframeScene,
  frostScene,
  puddleScene,
  sundialScene,
  weathervaneScene,
} from "./scenes/autumnDoodles";
import {
  calendarScene,
  rainJarScene,
  recorderScene,
  rulersScene,
} from "./scenes/doodles";
import { goldenParkScene } from "./scenes/goldenPark";
import { heroScene } from "./scenes/hero";
import {
  anemometerScene,
  coatRackScene,
  gaugesScene,
  geraniumScene,
  snowGlobeScene,
  sunbeamCatScene,
} from "./scenes/novemberDoodles";
import { stationTramScene } from "./scenes/stationTram";
import { transectScene } from "./scenes/transect";
import { cloudShape, curve, line, rng } from "./sketch";

const report = data as unknown as MonthReport;
const octoberReport = october as unknown as MonthReport;
const novemberReport = november as unknown as MonthReport;

describe("sketch", () => {
  it("draws the same lines for the same seed", () => {
    expect(line([0, 0], [100, 0], rng(1))).toBe(line([0, 0], [100, 0], rng(1)));
    expect(line([0, 0], [100, 0], rng(1))).not.toBe(
      line([0, 0], [100, 0], rng(2)),
    );
  });

  it("draws a double pencil pass by default", () => {
    expect(line([0, 0], [100, 0], rng(3)).match(/M/g)).toHaveLength(2);
    expect(
      line([0, 0], [100, 0], rng(3), { double: false }).match(/M/g),
    ).toHaveLength(1);
  });

  it("writes compact one-decimal coordinates", () => {
    expect(
      curve([
        [0, 0],
        [10.04, 5],
        [20, 0],
      ]),
    ).toBe("M0 0C1.7 0.8 6.7 5 10 5C13.4 5 18.3 0.8 20 0");
    expect(cutRect(0, 0, 10, 10, rng(4))).not.toMatch(/\d\.\d\d/);
  });

  it("keeps clouds inside their box, sitting on a base", () => {
    const pts = cloudShape(10, 20, 200, 80, rng(5), 5);
    for (const [x, y] of pts) {
      expect(x).toBeGreaterThanOrEqual(9);
      expect(x).toBeLessThanOrEqual(211);
      expect(y).toBeGreaterThanOrEqual(19);
      expect(y).toBeLessThanOrEqual(102);
    }
  });

  it("closes torn and taped paper shapes", () => {
    expect(
      torn(
        [
          [0, 0],
          [50, 0],
          [50, 50],
          [0, 50],
        ],
        rng(6),
      ),
    ).toMatch(/Z$/);
    expect(tape(10, 10, 40, 12, 20, rng(7))).toMatch(/Z$/);
  });
});

describe("scene", () => {
  it("cycles three takes of a boiling drawing", () => {
    const g = boil(() => "<path/>", 9);
    expect(g.match(/class="cl-f cl-f\d"/g)).toEqual([
      'class="cl-f cl-f0"',
      'class="cl-f cl-f1"',
      'class="cl-f cl-f2"',
    ]);
  });

  it("places layers in percentages of the stage with their entrance", () => {
    const style = layerStyle(
      { w: 200, h: 100, layers: [] },
      { x: 50, y: 25, w: 100, h: 50, svg: "", enter: { delay: 0.4, y: -30 } },
    );
    expect(style).toBe(
      "left:25%;top:25%;width:50%;height:50%;--d:0.4s;--fy:-30%",
    );
  });

  it("emits a fill and stroke class for every color in both themes", () => {
    const css = paletteCss();
    expect(css).toContain(":root.dark{");
    expect(css).toContain(".cl .f-tape-amber{fill:var(--cl-tape-amber)}");
    expect(css).toContain(".cl .s-ink{stroke:var(--cl-ink)}");
  });
});

describe("scenes", () => {
  it("builds the hero from many pieces with the walker and falling leaves", () => {
    const scene = heroScene("Helsinki, September 2026", ["wet!", "mild"]);
    expect(scene.layers.length).toBeGreaterThan(25);
    expect(scene.layers.filter((l) => l.className === "cl-leaf")).toHaveLength(
      7,
    );
    expect(scene.layers.some((l) => l.className === "cl-walker")).toBe(true);
  });

  it("tears off every calendar page but the last", () => {
    const svg = calendarScene(report.days).layers[1].svg;
    expect(svg.match(/class="cl-tear"/g)).toHaveLength(report.days.length - 1);
    expect(svg).toContain(">30</text>");
  });

  it("fills the rain jar in one keyframe per day", () => {
    const svg = rainJarScene(report.days, 55.7, 161).layers[0].svg;
    const frames = svg.match(/\d+(\.\d+)?%\{transform:translateY\(/g) ?? [];
    expect(frames).toHaveLength(report.days.length + 1);
    expect(svg).toContain("translateY(0px)}}");
  });

  it("unfolds both rulers and labels both normals", () => {
    const svg = rulersScene(12.3, 12.65).layers[0].svg;
    expect(svg.match(/class="cl-unfold"/g)).toHaveLength(4);
    expect(svg).toContain("12.3°");
    expect(svg).toContain("12.65°");
  });

  it("fills one thermometer per station, warmest by the sea", () => {
    const scene = transectScene(report.stations);
    const tops = scene.layers
      .filter((l) => l.svg.includes("cl-mercury"))
      .map((l) =>
        Number(l.svg.match(/class="f-orange" d="M[\d.]+ ([\d.]+)/)?.[1]),
      );
    expect(tops).toHaveLength(4);
    expect(Math.min(...tops)).toBe(tops[3]);
  });

  it("scorches one mark per sunny hour, heavier for sunnier hours", () => {
    const profile = Array.from({ length: 24 }, (_, h) =>
      h >= 7 && h <= 18 ? (h === 12 ? 0.5 : 0.2) : 0,
    );
    const svg = recorderScene(profile, 154.8).layers[2].svg;
    const marks = [
      ...svg.matchAll(/class="s-ink cl-draw"[^>]*stroke-width="([\d.]+)"/g),
    ].map((m) => Number(m[1]));
    expect(marks).toHaveLength(12);
    expect(Math.max(...marks)).toBe(marks[5]);
    expect(recorderScene(profile, 154.8).layers[3].svg).toContain("154.8 h");
  });

  it("builds the October park with a cycling gull, geese and gusts of leaves", () => {
    const scene = goldenParkScene("Helsinki, October 2026", [
      "mild",
      "no frost",
    ]);
    expect(
      scene.layers.filter((l) => l.className === "cl-flurry"),
    ).toHaveLength(15);
    expect(scene.layers.some((l) => l.svg.includes('class="cl-ride"'))).toBe(
      true,
    );
    expect(scene.layers.some((l) => l.loop === "cl-flock")).toBe(true);
    expect(
      scene.layers.some((l) => l.svg.includes("Helsinki, October 2026")),
    ).toBe(true);
  });

  it("pegs one tag per day, tinted by the day's anomaly", () => {
    const { days } = octoberReport;
    const svg = clotheslineScene(days).layers[2].svg;
    expect(svg.match(/class="cl-pin"/g)).toHaveLength(days.length);
    const strong = days.filter((d) => d.temp_avg - d.n96.temp_avg >= 3).length;
    expect(svg.match(/<path class="f-orange" /g)).toHaveLength(strong + 1);
    expect(svg).toContain(`>${days.length}</text>`);
  });

  it("stops the window thermometer at the month's lowest reading", () => {
    const svg = frostScene(1.1)
      .layers.map((l) => l.svg)
      .join("");
    expect(svg.match(/class="cl-fern"/g)).toHaveLength(6);
    expect(svg).toContain("1.1°");
    expect(svg).toContain("lowest");
  });

  it("rules one mark per normal on the door frame, oldest lowest", () => {
    const svg = doorframeScene(7.09, 7.25, 7.59).layers[2].svg;
    const ys = [
      ...svg.matchAll(/class="s-ink cl-draw" d="M[\d.]+ ([\d.]+)/g),
    ].map((m) => Number(m[1]));
    expect(ys).toHaveLength(3);
    expect(ys[0]).toBeGreaterThan(ys[1]);
    expect(ys[1]).toBeGreaterThan(ys[2]);
    expect(svg).toContain("+0.5°");
  });

  it("spreads the puddle in one keyframe per day to its final size", () => {
    const { days } = octoberReport;
    const svg = puddleScene(days, 51.7).layers[1].svg;
    const frames = svg.match(/\d+(\.\d+)?%\{transform:scale\(/g) ?? [];
    expect(frames).toHaveLength(days.length + 1);
    expect(svg).toContain("100%{transform:scale(1)}");
  });

  it("darkens one dial band per daylight hour, most for the sunniest", () => {
    const profile = Array.from({ length: 24 }, (_, h) =>
      h >= 8 && h <= 17 ? (h === 13 ? 0.45 : 0.2) : 0,
    );
    const svg = sundialScene(profile, 74.2).layers[2].svg;
    const bands = [
      ...svg.matchAll(/class="f-sun" d="[^"]+" opacity="([\d.]+)"/g),
    ].map((m) => Number(m[1]));
    expect(bands).toHaveLength(10);
    expect(Math.max(...bands)).toBe(bands[5]);
    expect(svg).toContain("74.2 h");
  });

  it("turns the vane between the commonest winds and rests on the first", () => {
    const svg = weathervaneScene({ SE: 18, SW: 17, W: 14, E: 13, S: 12, N: 7 })
      .layers.map((l) => l.svg)
      .join("");
    expect(svg).toContain(">SE 18%</text>");
    expect(svg).toContain(">SW 17%</text>");
    expect(svg).toMatch(/100%\{transform:scaleX\(0\.71\)\}/);
    expect(svg).toContain("transform:scaleX(0.71)");
  });

  it("runs the tram past the station while drizzle turns to snow", () => {
    const scene = stationTramScene("Helsinki, November 2026", [
      "wet",
      "first snow",
    ]);
    const svg = scene.layers.map((l) => l.svg).join("");
    expect(svg.match(/class="cl-tram-drive"/g)).toHaveLength(1);
    expect(svg).toContain("@keyframes cl-tram-drive");
    expect(svg).toMatch(/23\.53%\{transform:scale\(1\)\}/);
    expect(svg.match(/class="cl-tram-door"/g)).toHaveLength(6);
    expect(svg.match(/class="f-lamp cl-tram-doorlight"/g)).toHaveLength(3);
    for (const name of [
      "cl-tram-door",
      "cl-spark",
      "cl-wx-rain",
      "cl-wx-snow",
      "cl-wx-settle",
      "cl-note-rain-write",
      "cl-note-snow-write",
    ])
      expect(svg).toContain(`@keyframes ${name}{0%{`);
    expect(svg).toContain('class="cl-settle"');
    expect(svg.match(/class="cl-brolly-gust"/g)).toHaveLength(2);
    expect(svg).toContain('class="cl-spark"');
    expect(svg.match(/class="f-lamp cl-lantern"/g)).toHaveLength(4);
    expect(svg).toContain('class="cl-clock-min"');
    expect(svg).toContain('class="cl-wx-snow"');
    expect(svg).toContain('class="cl-rime"');
    expect(svg).toContain("Helsinki, November 2026");
    expect(scene.layers.find((l) => l.svg.includes(">wet<"))?.loop).toBe(
      "cl-note-rain",
    );
    expect(scene.layers.find((l) => l.svg.includes(">first snow<"))?.loop).toBe(
      "cl-note-snow",
    );
  });

  it("droops one geranium after another once the mercury sinks to the frost's low", () => {
    const svg = geraniumScene("2026-11-04", -0.1)
      .layers.map((l) => l.svg)
      .join("");
    expect(svg).toContain(">Nov 4</text>");
    expect(svg).toContain(">−0.1°</text>");
    expect(svg).toContain(">31.8°</text>");
    const droops = [
      ...svg.matchAll(/class="cl-droop"[^>]*--dd:([\d.]+)s/g),
    ].map((m) => Number(m[1]));
    expect(droops).toHaveLength(3);
    expect([...droops].sort((a, b) => a - b)).toEqual(droops);
    expect(droops[0]).toBeGreaterThan(2.8);
    expect(svg.match(/class="cl-petal"/g)).toHaveLength(9);
    const from = Number(svg.match(/cl-mercury-sink"[^>]*--from:([\d.]+)/)?.[1]);
    expect(from).toBeGreaterThan(1);
  });

  it("shakes the snow globe once per snowy day over a plaque reading zero", () => {
    const scene = (days: string[], cover: number) =>
      snowGlobeScene(days, cover)
        .layers.map((l) => l.svg)
        .join("");
    const svg = scene(novemberReport.winter?.snowfall_days ?? [], 0);
    expect(svg).toMatch(/class="cl-globe-shake"[^>]*--gn:5"/);
    expect(svg.match(/cl-globe-flake"[^>]*--gn:5"/g)).toHaveLength(34);
    for (const day of ["Nov 14", "Nov 21", "Nov 23", "Nov 25", "Nov 29"])
      expect(svg).toContain(`>${day}</text>`);
    expect(svg).toContain(">0 cm</text>");
    expect(svg).toContain(">stayed</text>");
    const stayed = scene(["2026-11-21"], 2);
    expect(stayed).toContain(">2 days</text>");
    expect(stayed).not.toContain(">stayed</text>");
  });

  it("fills one gauge per third of the month with its rain", () => {
    const { days } = novemberReport;
    const svg = gaugesScene(days)
      .layers.map((l) => l.svg)
      .join("");
    expect(svg.match(/class="cl-gauge-fill"/g)).toHaveLength(3);
    const takes = [...svg.matchAll(/--gft:([\d.]+)s/g)].map((m) =>
      Number(m[1]),
    );
    expect(takes[1]).toBeGreaterThan(takes[0] * 2);
    const total = days.reduce((sum, d) => sum + d.precip_mm, 0);
    const shown = [...svg.matchAll(/u-metric"[^>]*>(\d+) mm</g)].map((m) =>
      Number(m[1]),
    );
    expect(shown).toHaveLength(3);
    expect(Math.abs(shown.reduce((a, b) => a + b, 0) - total)).toBeLessThan(2);
  });

  it("has the cat bask on the sunny days and curl up on the gray ones", () => {
    const day = (date: string, sun_h: number) => ({
      date,
      sun_h,
      daylight_h: 8,
      normal_h: 1,
    });
    const svg = sunbeamCatScene([
      day("2026-11-01", 0),
      day("2026-11-02", 5),
      day("2026-11-03", 2.5),
      day("2026-11-04", 0.5),
    ])
      .layers.map((l) => l.svg)
      .join("");
    expect(svg).toContain(
      "@keyframes cl-cat-bask{0%{visibility:hidden}25%{visibility:visible}50%{visibility:visible}75%{visibility:hidden}100%{visibility:hidden}}",
    );
    expect(svg).toContain(
      "@keyframes cl-sunbeam{0%{opacity:0}25%{opacity:1}50%{opacity:0.5}75%{opacity:0.1}100%{opacity:0.1}}",
    );
    expect(svg).toContain(
      "@keyframes cl-sunbeam-slide{0%{transform:translateX(-22px)}25%{transform:translateX(-22px)}75%{transform:translateX(22px)}100%{transform:translateX(22px)}}",
    );
    expect(svg).toMatch(
      /cl-cat-pose cl-cat-curl" style="--from:visible;--to:visible"/,
    );
    expect(svg.match(/class="f-sun" cx="[\d.]+" cy="133"/g)).toHaveLength(3);
    expect(svg).toContain(">8 h of sun</text>");
    const month = sunbeamCatScene(novemberReport.sunshine.primary.days)
      .layers.map((l) => l.svg)
      .join("");
    expect(month).toContain(">38 h of sun</text>");
    expect(month).toMatch(
      /cl-cat-pose cl-cat-bask" style="--from:hidden;--to:hidden"/,
    );
  });

  it("tallies the raincoat's mild days and the parka's cold ones", () => {
    const svg = coatRackScene(27, "2026-11-25")
      .layers.map((l) => l.svg)
      .join("");
    expect(svg.match(/class="s-ink cl-draw"/g)).toHaveLength(27);
    expect(svg).toContain(">24 days</text>");
    expect(svg).toContain(">from Nov 25</text>");
    expect(svg).toContain('class="cl-vanish"');
    const none = coatRackScene(27, null)
      .layers.map((l) => l.svg)
      .join("");
    expect(none).toContain(">27 days</text>");
    expect(none).toContain(">not yet</text>");
    expect(none).not.toContain('class="cl-vanish"');
    expect(none.match(/--cn:0"/g)).toHaveLength(3);
  });

  it("spins the anemometer and labels the month's mean wind", () => {
    const svg = anemometerScene(4.62)
      .layers.map((l) => l.svg)
      .join("");
    expect(svg).toContain('class="cl-anemo-spin"');
    expect(svg.match(/class="cl-icicle"/g)).toHaveLength(9);
    expect(svg).toContain("4.6 m/s");
    expect(svg).toContain("10.3 mph");
  });
});
