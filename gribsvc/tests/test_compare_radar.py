import numpy as np
import pytest

from app import compare_radar, geotiff


def test_zr_fit_recovers_coefficients():
    z = 10 ** (np.linspace(10, 50, 400) / 10)
    primary = (z / 223.0) ** (1 / 1.53)
    dbz_derived = (z / 200.0) ** (1 / 1.6)
    fit = compare_radar.zr_fit([primary], [dbz_derived], 200.0, 1.6)
    assert fit["a"] == pytest.approx(223.0, rel=1e-6)
    assert fit["b"] == pytest.approx(1.53, rel=1e-6)


def test_frame_stats_identical_frames_agree():
    a = np.array([[0.0, 0.5], [2.0, np.nan]])
    s = compare_radar.frame_stats(a, a.copy())
    assert s["csi_0.1"] == 1.0 and s["csi_1"] == 1.0
    assert s["coverage_both"] == 0.75


def test_report_pairs_frames(tmp_path):
    rng = np.random.default_rng(1)
    rate = rng.gamma(0.6, 1.0, size=(40, 20))
    bbox = [19.0, 59.0, 32.0, 71.5]
    geotiff.write_rr_frame(tmp_path / "radar_rr_20261201T1340Z.tif", rate, {"param": "rr", "time": "2026-12-01T13:40:00Z", "bbox": bbox, "source": "wms"})
    geotiff.write_rr_frame(
        tmp_path / "radar_cmp_rr_20261201T1340Z.tif", rate * 1.1,
        {"param": "rr", "time": "2026-12-01T13:40:00Z", "bbox": bbox, "source": "s3", "zr_a": 200.0, "zr_b": 1.6},
    )
    geotiff.write_rr_frame(tmp_path / "radar_rr_20261201T1345Z.tif", rate, {"param": "rr", "time": "2026-12-01T13:45:00Z", "bbox": bbox})

    html = compare_radar.report(tmp_path, images=1)

    assert "wms vs s3" in html
    assert "1 frame pairs" in html
    assert "20261201T1340Z" in html and "20261201T1345Z" not in html
    assert "would match wms best" in html
