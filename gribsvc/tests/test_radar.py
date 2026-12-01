"""Radar ingest tests on synthetic WMS palette and S3 dBZ GeoTIFFs."""

import json

import numpy as np
import pytest
from fastapi.testclient import TestClient
from PIL import Image, TiffImagePlugin

from app import geotiff, radar
from app.grib import GribError
from app.main import app

# gdaltransform -s_srs EPSG:4326 -t_srs EPSG:3067
TM35FIN_REFERENCE = [
    ((60.1699, 24.9384), (385611.316684942, 6672118.38020209)),
    ((59.0, 19.0), (41085.7679895714, 6567582.74146556)),
    ((71.5, 32.0), (676894.606937617, 7940488.36237091)),
    ((65.0, 27.0), (500000.0, 7208454.58154133)),
    ((64.2, 29.5), (621381.723973698, 7121685.71300402)),
]


def test_tm35fin_forward_matches_gdal():
    lats = np.array([p[0][0] for p in TM35FIN_REFERENCE])
    lons = np.array([p[0][1] for p in TM35FIN_REFERENCE])
    east, north = radar.tm35fin_forward(lats, lons)
    for k, (_, (want_e, want_n)) in enumerate(TM35FIN_REFERENCE):
        assert east[k] == pytest.approx(want_e, abs=0.01)
        assert north[k] == pytest.approx(want_n, abs=0.01)


def _rate_lut() -> list:
    lut = [None] * 256
    lut[1] = 0.0
    for g in range(2, 255):
        lut[g] = g / 10.0
    return lut


def _write_palette_tiff(path, indices: np.ndarray, gray_of_index: list[int], nodata: int):
    im = Image.fromarray(indices.astype(np.uint8), mode="P")
    palette = []
    for g in gray_of_index:
        palette += [g, g, g]
    im.putpalette(palette)
    ifd = TiffImagePlugin.ImageFileDirectory_v2()
    ifd[radar.GDAL_NODATA_TAG] = str(nodata)
    ifd.tagtype[radar.GDAL_NODATA_TAG] = 2
    im.save(path, format="TIFF", tiffinfo=ifd)


def test_decode_palette_lut_uses_palette_gray_and_nodata_index(tmp_path):
    # Index 0 is the nodata slot even though its color is white (as GeoServer
    # writes it); indices map to scrambled gray levels.
    gray_of_index = [255, 1, 20, 7] + [0] * 252
    indices = np.array([[0, 1], [2, 3]])
    src = tmp_path / "wms.tif"
    _write_palette_tiff(src, indices, gray_of_index, nodata=0)

    values = radar.decode_palette_lut(src, _rate_lut(), width=2, height=2)

    assert np.isnan(values[0, 0])
    assert values[0, 1] == 0.0
    assert values[1, 0] == pytest.approx(2.0)
    assert values[1, 1] == pytest.approx(0.7)


def test_decode_palette_lut_rejects_wrong_size(tmp_path):
    src = tmp_path / "wms.tif"
    _write_palette_tiff(src, np.zeros((2, 2)), [0] * 256, nodata=0)
    with pytest.raises(GribError):
        radar.decode_palette_lut(src, _rate_lut(), width=3, height=2)


def _write_tm35fin_tiff(path, raw: np.ndarray, x0: float, y0: float, cell: float, epsg=3067):
    im = Image.fromarray(raw.astype(np.uint8), mode="L")
    ifd = TiffImagePlugin.ImageFileDirectory_v2()
    ifd[radar.MODEL_TIEPOINT_TAG] = (0.0, 0.0, 0.0, x0, y0, 0.0)
    ifd.tagtype[radar.MODEL_TIEPOINT_TAG] = 12
    ifd[radar.MODEL_PIXEL_SCALE_TAG] = (cell, cell, 0.0)
    ifd.tagtype[radar.MODEL_PIXEL_SCALE_TAG] = 12
    ifd[radar.GEO_KEY_DIRECTORY_TAG] = (1, 1, 0, 2, 1024, 0, 1, 1, radar.PROJECTED_CS_TYPE_KEY, 0, 1, epsg)
    ifd.tagtype[radar.GEO_KEY_DIRECTORY_TAG] = 3
    im.save(path, format="TIFF", tiffinfo=ifd)


DBZ_ENCODING = {
    "kind": "dbz_tm35fin",
    "gain": 0.5,
    "offset": -32.0,
    "nodata": 255,
    "undetect": 0,
    "zr_a": 200.0,
    "zr_b": 1.6,
}


def _expected_rate(byte: int) -> float:
    dbz = -32.0 + 0.5 * byte
    return (10 ** (dbz / 10) / 200.0) ** (1 / 1.6)


@pytest.fixture
def s3_tiff(tmp_path):
    # 80 x 80 cells of 250 m centered on (65 N, 27 E): four 1 km blocks per
    # quadrant row/col pair. Quadrants: NW rain 30 dBZ, NE undetect, SW
    # nodata, SE mixed (one nodata cell per 4x4 block, rest 20 dBZ).
    east, north = radar.tm35fin_forward(np.array([65.0]), np.array([27.0]))
    x0 = float(east[0]) - 40 * 250.0
    y0 = float(north[0]) + 40 * 250.0
    raw = np.zeros((80, 80), dtype=np.uint8)
    raw[:40, :40] = 124
    raw[:40, 40:] = 0
    raw[40:, :40] = 255
    raw[40:, 40:] = 104
    raw[40::4, 40::4] = 255
    src = tmp_path / "s3.tif"
    _write_tm35fin_tiff(src, raw, x0, y0, 250.0)
    return src


def test_decode_dbz_tm35fin_quadrants(s3_tiff):
    bbox = [26.9, 64.95, 27.1, 65.05]
    values = radar.decode_dbz_tm35fin(s3_tiff, DBZ_ENCODING, bbox, width=4, height=4)

    assert values[0, 0] == pytest.approx(_expected_rate(124), rel=1e-5)
    assert values[0, 3] == 0.0
    assert np.isnan(values[3, 0])
    assert values[3, 3] == pytest.approx(_expected_rate(104), rel=1e-5)


def test_decode_dbz_tm35fin_outside_grid_is_nodata(s3_tiff):
    values = radar.decode_dbz_tm35fin(s3_tiff, DBZ_ENCODING, [20.0, 60.0, 21.0, 61.0], width=2, height=2)
    assert np.isnan(values).all()


def test_decode_dbz_tm35fin_rejects_other_crs(tmp_path):
    src = tmp_path / "s3.tif"
    _write_tm35fin_tiff(src, np.zeros((8, 8)), 0.0, 0.0, 250.0, epsg=3857)
    with pytest.raises(GribError):
        radar.decode_dbz_tm35fin(src, DBZ_ENCODING, [26.9, 64.95, 27.1, 65.05], 2, 2)


def test_ingest_writes_standard_frame(tmp_path):
    gray_of_index = list(range(256))
    indices = np.array([[1, 12], [254, 0]])
    src = tmp_path / ".radar_src_x"
    _write_palette_tiff(src, indices, gray_of_index, nodata=0)
    out = tmp_path / "radar_rr_20261201T1340Z.tif"

    summary = radar.ingest(
        src, out, "2026-12-01T13:40:00Z", [19.0, 59.0, 32.0, 71.5], 2, 2,
        {"kind": "palette_lut", "lut": _rate_lut()}, source="wms",
    )

    assert summary["file"] == out.name
    values, meta = geotiff._load(out)
    assert meta["source"] == "wms"
    assert meta["time"] == "2026-12-01T13:40:00Z"
    assert values[0, 0] == 0.0
    assert values[0, 1] == pytest.approx(1.2)
    assert values[1, 0] == pytest.approx(25.4)
    assert np.isnan(values[1, 1])


def test_ingest_endpoint_rejects_unexpected_frame_name(tmp_path, monkeypatch):
    monkeypatch.setenv("GRIB_DATA_DIR", str(tmp_path))
    (tmp_path / ".radar_src_x").write_bytes(b"x")
    client = TestClient(app)
    resp = client.post(
        "/radar/ingest",
        json={
            "src": ".radar_src_x",
            "out": "../harmonie_surface.grib2",
            "time": "2026-12-01T13:40:00Z",
            "bbox": [19.0, 59.0, 32.0, 71.5],
            "width": 2,
            "height": 2,
            "encoding": {"kind": "palette_lut", "lut": []},
        },
    )
    assert resp.status_code == 400


def test_ingest_endpoint_unknown_encoding_is_422(tmp_path, monkeypatch):
    monkeypatch.setenv("GRIB_DATA_DIR", str(tmp_path))
    _write_palette_tiff(tmp_path / ".radar_src_x", np.zeros((2, 2)), [0] * 256, nodata=0)
    client = TestClient(app)
    resp = client.post(
        "/radar/ingest",
        json={
            "src": ".radar_src_x",
            "out": "radar_cmp_rr_20261201T1340Z.tif",
            "time": "2026-12-01T13:40:00Z",
            "bbox": [19.0, 59.0, 32.0, 71.5],
            "width": 2,
            "height": 2,
            "encoding": {"kind": "mystery"},
        },
    )
    assert resp.status_code == 422
    assert json.loads(resp.text)["detail"].startswith("unknown radar encoding")
