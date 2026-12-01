"""Compare primary radar frames with comparison-source frames, as an HTML report.

Pairs ``radar_rr_<stamp>.tif`` with ``radar_cmp_rr_<stamp>.tif`` in the data
dir (the server fetches the latter when RADAR_COMPARE_SOURCE is set) and writes
a self-contained HTML page to stdout::

    docker exec wby-gribsvc-1 python -m app.compare_radar > report.html
"""

import argparse
import base64
import html
import io
import sys
from pathlib import Path

import numpy as np
from PIL import Image

from . import geotiff
from .config import config

PRIMARY_PREFIX = "radar_rr_"
COMPARE_PREFIX = "radar_cmp_rr_"
WET = 0.1

_LEVELS = [0.1, 0.3, 1.0, 3.0, 10.0, 30.0]
_COLORS = [
    (190, 230, 255),
    (120, 190, 250),
    (40, 120, 230),
    (40, 170, 80),
    (250, 200, 40),
    (230, 60, 40),
]
_DRY = (250, 250, 250)
_OUTSIDE = (205, 205, 205)


def pairs(base: Path) -> list[tuple[str, Path, Path]]:
    out = []
    for primary in sorted(base.glob(PRIMARY_PREFIX + "*.tif")):
        stamp = primary.name[len(PRIMARY_PREFIX) : -len(".tif")]
        other = base / (COMPARE_PREFIX + stamp + ".tif")
        if other.is_file():
            out.append((stamp, primary, other))
    return out


def _png(values: np.ndarray, scale: int = 2) -> str:
    rgb = np.empty(values.shape + (3,), dtype=np.uint8)
    rgb[:] = _DRY
    rgb[np.isnan(values)] = _OUTSIDE
    filled = np.nan_to_num(values, nan=0.0)
    for level, color in zip(_LEVELS, _COLORS):
        rgb[filled >= level] = color
    im = Image.fromarray(rgb)
    im = im.resize((im.width // scale, im.height // scale), Image.NEAREST)
    buf = io.BytesIO()
    im.save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode()


def frame_stats(a: np.ndarray, b: np.ndarray) -> dict:
    """Agreement of b (comparison) with a (primary) where both have data."""
    both = ~np.isnan(a) & ~np.isnan(b)
    x, y = a[both], b[both]
    stats = {
        "coverage_a": float(np.mean(~np.isnan(a))),
        "coverage_b": float(np.mean(~np.isnan(b))),
        "coverage_both": float(np.mean(both)),
        "mean_a": float(x.mean()) if x.size else float("nan"),
        "mean_b": float(y.mean()) if y.size else float("nan"),
        "wet_a": float(np.mean(x >= WET)) if x.size else float("nan"),
        "wet_b": float(np.mean(y >= WET)) if y.size else float("nan"),
    }
    for threshold in (WET, 1.0):
        hit = np.sum((x >= threshold) & (y >= threshold))
        miss = np.sum((x >= threshold) & (y < threshold))
        false = np.sum((x < threshold) & (y >= threshold))
        stats[f"csi_{threshold:g}"] = float(hit / (hit + miss + false)) if hit + miss + false else float("nan")
    wet_both = (x >= WET) & (y >= WET)
    if wet_both.sum() >= 10:
        lx, ly = np.log10(x[wet_both]), np.log10(y[wet_both])
        stats["log_corr"] = float(np.corrcoef(lx, ly)[0, 1])
        stats["median_ratio"] = float(np.median(y[wet_both] / x[wet_both]))
    else:
        stats["log_corr"] = float("nan")
        stats["median_ratio"] = float("nan")
    return stats


def zr_fit(samples_a: list, samples_b: list, zr_a: float, zr_b: float) -> dict | None:
    """Z-R coefficients that would map the comparison (dBZ-derived) rates onto
    the primary ones, from a reduced-major-axis fit of log rates where both
    are wet. With R_b = (Z/a)^(1/b) and R_a = (Z/a')^(1/b'):
    log R_a = (b/b') log R_b + (log a - log a')/b'."""
    if not samples_a:
        return None
    la = np.log10(np.concatenate(samples_a))
    lb = np.log10(np.concatenate(samples_b))
    if la.size < 100:
        return None
    r = np.corrcoef(lb, la)[0, 1]
    slope = np.sign(r) * la.std() / lb.std()
    intercept = la.mean() - slope * lb.mean()
    b_new = zr_b / slope
    a_new = 10 ** (np.log10(zr_a) - intercept * b_new)
    return {"slope": float(slope), "intercept": float(intercept), "a": float(a_new), "b": float(b_new), "n": int(la.size)}


def _fmt(v: float, pct: bool = False) -> str:
    if v != v:
        return "–"
    return f"{v * 100:.1f}%" if pct else f"{v:.3f}"


def report(base: Path, images: int) -> str:
    found = pairs(base)
    if not found:
        return "<p>No frame pairs: is RADAR_COMPARE_SOURCE set and have both sources landed frames?</p>"

    rows, figures = [], []
    samples_a, samples_b = [], []
    src_a = src_b = "?"
    meta_a = meta_b = {}
    for idx, (stamp, pa, pb) in enumerate(reversed(found)):
        a, meta_a = geotiff._load(pa)
        b, meta_b = geotiff._load(pb)
        src_a = meta_a.get("source", "primary")
        src_b = meta_b.get("source", "compare")
        if a.shape != b.shape:
            rows.append(f"<tr><td>{stamp}</td><td colspan=9>grid mismatch {a.shape} vs {b.shape}</td></tr>")
            continue
        s = frame_stats(a, b)
        both = ~np.isnan(a) & ~np.isnan(b) & (np.nan_to_num(a) >= WET) & (np.nan_to_num(b) >= WET)
        samples_a.append(a[both])
        samples_b.append(b[both])
        rows.append(
            "<tr>"
            f"<td>{stamp}</td>"
            f"<td>{_fmt(s['coverage_a'], True)} / {_fmt(s['coverage_b'], True)}</td>"
            f"<td>{_fmt(s['wet_a'], True)} / {_fmt(s['wet_b'], True)}</td>"
            f"<td>{_fmt(s['mean_a'])} / {_fmt(s['mean_b'])}</td>"
            f"<td>{_fmt(s['median_ratio'])}</td>"
            f"<td>{_fmt(s['log_corr'])}</td>"
            f"<td>{_fmt(s['csi_0.1'])}</td>"
            f"<td>{_fmt(s['csi_1'])}</td>"
            "</tr>"
        )
        if idx < images:
            figures.append(
                f"<figure><figcaption>{stamp}</figcaption><div class=pair>"
                f"<div><b>{html.escape(src_a)}</b><img src='data:image/png;base64,{_png(a)}'></div>"
                f"<div><b>{html.escape(src_b)}</b><img src='data:image/png;base64,{_png(b)}'></div>"
                "</div></figure>"
            )

    fit_html = "<p>Neither source is dBZ-derived, so there is no Z-R fit.</p>"
    if "zr_a" in meta_b or "zr_a" in meta_a:
        if "zr_a" in meta_b:
            ref, ref_s, dbz, dbz_s, zr = src_a, samples_a, src_b, samples_b, (meta_b["zr_a"], meta_b["zr_b"])
        else:
            ref, ref_s, dbz, dbz_s, zr = src_b, samples_b, src_a, samples_a, (meta_a["zr_a"], meta_a["zr_b"])
        fit = zr_fit(ref_s, dbz_s, *zr)
        fit_html = (
            f"<p>Reduced-major-axis fit of log rates over {fit['n']:,} wet-in-both cells: "
            f"log R<sub>{html.escape(ref)}</sub> = {fit['slope']:.3f} · log R<sub>{html.escape(dbz)}</sub> "
            f"{fit['intercept']:+.3f}. {html.escape(dbz)} uses Z = {zr[0]:g}·R<sup>{zr[1]:g}</sup>; "
            f"Z = {fit['a']:.0f}·R<sup>{fit['b']:.2f}</sup> would match {html.escape(ref)} best "
            f"(RADAR_ZR_A / RADAR_ZR_B).</p>"
            if fit
            else "<p>Too few wet cells for a Z-R fit.</p>"
        )
    legend = " ".join(
        f"<span class=sw style='background:rgb{c}'></span>≥{lv:g}" for lv, c in zip(_LEVELS, _COLORS)
    )
    return f"""<!doctype html><meta charset=utf-8><title>Radar source comparison</title>
<style>
body{{font:14px system-ui;margin:24px;color:#222}} table{{border-collapse:collapse}}
td,th{{border-bottom:1px solid #ddd;padding:4px 10px;text-align:right}} th{{text-align:center}}
.pair{{display:flex;gap:12px}} .pair img{{display:block;border:1px solid #ccc}}
figure{{margin:16px 0}} .sw{{display:inline-block;width:14px;height:14px;margin:0 4px 0 12px;vertical-align:-2px}}
</style>
<h1>Radar sources: {html.escape(src_a)} vs {html.escape(src_b)}</h1>
<p>{len(found)} frame pairs. Rates in mm/h; wet = ≥{WET:g} mm/h; statistics over cells both sources cover.
CSI = hits / (hits + misses + false alarms) with {html.escape(src_a)} as reference.</p>
{fit_html}
<table><tr><th>frame (UTC)</th><th>coverage</th><th>wet area</th><th>mean rate</th>
<th>median ratio<br>{html.escape(src_b)}/{html.escape(src_a)}</th><th>log corr</th><th>CSI ≥0.1</th><th>CSI ≥1</th></tr>
{''.join(rows)}</table>
<p>Legend (mm/h): {legend} <span class=sw style='background:rgb{_DRY}'></span>dry
<span class=sw style='background:rgb{_OUTSIDE}'></span>no coverage</p>
{''.join(figures)}
"""


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--images", type=int, default=3, help="side-by-side maps for the newest N pairs")
    args = parser.parse_args(argv)
    sys.stdout.write(report(config.grib_data_dir, args.images))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
