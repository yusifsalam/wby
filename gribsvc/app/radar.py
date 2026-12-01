"""Radar frame ingest: decode a raw FMI radar download into the standard frame.

The Go fetcher downloads one raw file per 5-min slot from one of two sources
and asks gribsvc to turn it into ``radar_rr_<stamp>.tif`` plus its sidecar (the
uint16 encoding ``geotiff.py`` and ``nowcast.py`` already read):

``palette_lut``
    FMI's open WMS ``radar_finland_cappi_rate`` layer rendered with a fetcher-
    supplied SLD whose ColorMap puts every mm/h interval on its own gray level.
    The file is a paletted GeoTIFF already on the target lat/lon grid; the gray
    level (palette red channel) indexes ``lut`` (mm/h, ``None`` = no data). The
    TIFF's GDAL nodata tag names the palette index used outside coverage.

``dbz_tm35fin``
    FMI's open-data S3 composite ``finland_cappi_600_dbzh``: uint8 dBZ on a
    250 m EPSG:3067 (TM35FIN) grid. Reflectivity is converted to rain rate with
    Z = a * R^b, block-averaged to 1 km, then sampled at the target lat/lon cell
    centers.
"""

import math
from pathlib import Path
from typing import Optional

import numpy as np
from PIL import Image

from . import geotiff
from .grib import GribError

GDAL_NODATA_TAG = 42113
MODEL_TIEPOINT_TAG = 33922
MODEL_PIXEL_SCALE_TAG = 33550
GEO_KEY_DIRECTORY_TAG = 34735
PROJECTED_CS_TYPE_KEY = 3072
TM35FIN_EPSG = 3067

# 250 m source cells -> 1 km blocks, close to the ~1.3 km target cells.
DBZ_BLOCK = 4


def ingest(
    src: Path,
    out: Path,
    time: str,
    bbox: list[float],
    width: int,
    height: int,
    encoding: dict,
    source: Optional[str] = None,
) -> dict:
    """Decode ``src`` into the frame ``out`` on the ``bbox`` / size grid."""
    kind = encoding.get("kind")
    if kind == "palette_lut":
        values = decode_palette_lut(src, encoding.get("lut") or [], width, height)
    elif kind == "dbz_tm35fin":
        values = decode_dbz_tm35fin(src, encoding, bbox, width, height)
    else:
        raise GribError(f"unknown radar encoding {kind!r}")

    meta = {"param": "rr", "time": time, "bbox": bbox}
    if kind == "dbz_tm35fin":
        meta["zr_a"] = float(encoding.get("zr_a", 200.0))
        meta["zr_b"] = float(encoding.get("zr_b", 1.6))
    if source:
        meta["source"] = source
    geotiff.write_rr_frame(out, values, meta)

    wet = np.nan_to_num(values, nan=0.0) >= 0.1
    return {
        "file": out.name,
        "time": time,
        "coverage": float(np.mean(~np.isnan(values))),
        "wet_fraction": float(np.mean(wet)),
    }


def decode_palette_lut(src: Path, lut: list, width: int, height: int) -> np.ndarray:
    if len(lut) != 256:
        raise GribError(f"palette lut must have 256 entries, got {len(lut)}")
    table = np.array([np.nan if v is None else float(v) for v in lut], dtype=np.float64)

    try:
        with Image.open(src) as im:
            raw = np.array(im)
            mode = im.mode
            palette = im.getpalette() if mode == "P" else None
            nodata = _nodata_tag(im)
    except Exception as exc:  # noqa: BLE001 - surface a clean parse error
        raise GribError(f"failed to read {src.name}: {exc}") from exc

    if raw.shape != (height, width):
        raise GribError(f"{src.name}: raster is {raw.shape}, want {(height, width)}")
    if mode == "P":
        gray = np.array(palette[0::3], dtype=np.uint8)
        gray = np.pad(gray, (0, max(0, 256 - gray.size)))[:256]
        values = table[gray[raw]]
    elif mode == "L":
        values = table[raw]
    else:
        raise GribError(f"{src.name}: unexpected image mode {mode!r}")

    if nodata is not None:
        values[raw == nodata] = np.nan
    return values


def _nodata_tag(im: Image.Image) -> Optional[int]:
    raw = im.tag_v2.get(GDAL_NODATA_TAG) if hasattr(im, "tag_v2") else None
    if raw is None:
        return None
    try:
        return int(float(str(raw).strip().strip("\x00")))
    except ValueError:
        return None


def dbz_rate_table(encoding: dict) -> np.ndarray:
    """uint8 -> mm/h for every byte value (NaN for the nodata byte)."""
    gain = float(encoding.get("gain", 0.5))
    offset = float(encoding.get("offset", -32.0))
    a = float(encoding.get("zr_a", 200.0))
    b = float(encoding.get("zr_b", 1.6))
    nodata = encoding.get("nodata", 255)
    undetect = encoding.get("undetect", 0)

    dbz = offset + gain * np.arange(256, dtype=np.float64)
    rate = (np.power(10.0, dbz / 10.0) / a) ** (1.0 / b)
    if undetect is not None:
        rate[int(undetect)] = 0.0
    if nodata is not None:
        rate[int(nodata)] = np.nan
    return rate


def decode_dbz_tm35fin(
    src: Path, encoding: dict, bbox: list[float], width: int, height: int
) -> np.ndarray:
    try:
        with Image.open(src) as im:
            raw = np.array(im)
            tiepoint = im.tag_v2.get(MODEL_TIEPOINT_TAG)
            pixel_scale = im.tag_v2.get(MODEL_PIXEL_SCALE_TAG)
            geokeys = im.tag_v2.get(GEO_KEY_DIRECTORY_TAG)
    except Exception as exc:  # noqa: BLE001 - surface a clean parse error
        raise GribError(f"failed to read {src.name}: {exc}") from exc

    if raw.ndim != 2 or raw.dtype != np.uint8:
        raise GribError(f"{src.name}: expected a single uint8 band, got {raw.dtype} {raw.shape}")
    if not tiepoint or not pixel_scale:
        raise GribError(f"{src.name}: missing GeoTIFF tiepoint/pixel scale")
    epsg = _projected_epsg(geokeys)
    if epsg != TM35FIN_EPSG:
        raise GribError(f"{src.name}: projected CRS is EPSG:{epsg}, want EPSG:{TM35FIN_EPSG}")

    x0 = float(tiepoint[3]) - float(tiepoint[0]) * float(pixel_scale[0])
    y0 = float(tiepoint[4]) + float(tiepoint[1]) * float(pixel_scale[1])
    blocks = _block_mean(raw, dbz_rate_table(encoding), DBZ_BLOCK)
    cell_x = float(pixel_scale[0]) * DBZ_BLOCK
    cell_y = float(pixel_scale[1]) * DBZ_BLOCK

    lats, lons = geotiff.latlon_mesh(bbox, (height, width))
    east, north = tm35fin_forward(lats, lons)
    col = np.floor((east - x0) / cell_x).astype(np.int64)
    row = np.floor((y0 - north) / cell_y).astype(np.int64)
    inside = (row >= 0) & (row < blocks.shape[0]) & (col >= 0) & (col < blocks.shape[1])

    values = np.full((height, width), np.nan)
    values[inside] = blocks[row[inside], col[inside]]
    return values


def _projected_epsg(geokeys) -> Optional[int]:
    if not geokeys or len(geokeys) < 4:
        return None
    count = int(geokeys[3])
    for i in range(count):
        key, location, _, value = geokeys[4 + 4 * i : 8 + 4 * i]
        if key == PROJECTED_CS_TYPE_KEY and location == 0:
            return int(value)
    return None


def _block_mean(raw: np.ndarray, table: np.ndarray, block: int) -> np.ndarray:
    """Mean rain rate over block x block cells, NaN where most cells lack data.

    Runs in row stripes so the float expansion of the 250 m grid never exists
    all at once.
    """
    rows = raw.shape[0] // block
    cols = raw.shape[1] // block
    out = np.empty((rows, cols), dtype=np.float32)
    table32 = table.astype(np.float32)
    stripe = 64
    for r0 in range(0, rows, stripe):
        r1 = min(rows, r0 + stripe)
        chunk = raw[r0 * block : r1 * block, : cols * block]
        rate = table32[chunk].reshape(r1 - r0, block, cols, block)
        valid = ~np.isnan(rate)
        count = valid.sum(axis=(1, 3))
        total = np.where(valid, rate, 0.0).sum(axis=(1, 3))
        with np.errstate(invalid="ignore", divide="ignore"):
            mean = total / count
        mean[count * 2 < block * block] = np.nan
        out[r0:r1] = mean
    return out


# GRS80 / EUREF-FIN; EUREF-FIN and WGS84 agree to well under a radar cell.
_A = 6378137.0
_F = 1 / 298.257222101
_LON0 = math.radians(27.0)
_K0 = 0.9996
_FALSE_EASTING = 500000.0


def tm35fin_forward(lat_deg: np.ndarray, lon_deg: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Geographic degrees -> TM35FIN (EPSG:3067) easting/northing in metres.

    Krüger series as in the Finnish JHS 154 recommendation (mm accuracy across
    Finland).
    """
    n = _F / (2 - _F)
    a1 = _A / (1 + n) * (1 + n**2 / 4 + n**4 / 64)
    e = math.sqrt(_F * (2 - _F))
    h = (
        n / 2 - 2 * n**2 / 3 + 5 * n**3 / 16 + 41 * n**4 / 180,
        13 * n**2 / 48 - 3 * n**3 / 5 + 557 * n**4 / 1440,
        61 * n**3 / 240 - 103 * n**4 / 140,
        49561 * n**4 / 161280,
    )

    phi = np.radians(lat_deg)
    lam = np.radians(lon_deg)
    q = np.arcsinh(np.tan(phi)) - e * np.arctanh(e * np.sin(phi))
    beta = np.arctan(np.sinh(q))
    eta0 = np.arctanh(np.cos(beta) * np.sin(lam - _LON0))
    xi0 = np.arcsin(np.sin(beta) * np.cosh(eta0))

    xi = xi0.copy()
    eta = eta0.copy()
    for i, hi in enumerate(h, start=1):
        xi += hi * np.sin(2 * i * xi0) * np.cosh(2 * i * eta0)
        eta += hi * np.cos(2 * i * xi0) * np.sinh(2 * i * eta0)

    north = a1 * xi * _K0
    east = a1 * eta * _K0 + _FALSE_EASTING
    return east, north
