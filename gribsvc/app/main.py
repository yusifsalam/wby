"""FastAPI app exposing GRIB2 extraction and rendering over HTTP/JSON.

Endpoints:
  GET  /health           liveness
  GET  /grib/datasets    list local files + their parameters/times
  POST /grib/extract     numeric values at points or over a bbox
  POST /grib/extract_series  one bbox grid per requested hour, in one file pass
  POST /grib/extract_raster  one bbox grid as a binary float32 raster (see raster.py)
  POST /grib/extract_raster_series  the series as concatenated float32 frames
  POST /grib/render      colormapped PNG tile of a field over a bbox
  POST /nowcast/run      extrapolate radar frames into nowcast frames
  POST /radar/ingest     decode a raw radar download into a standard frame
"""

import os
import re
import threading
from typing import Optional

from fastapi import FastAPI, HTTPException
from fastapi.responses import Response
from pydantic import BaseModel, Field, model_validator

from . import geotiff, grib, nowcast, radar, raster, render, sources

app = FastAPI(title="gribsvc", version="0.1.0")

# Extraction is CPU- and memory-bound Python; running requests forty-wide
# under the GIL makes every one of them slow and lets memory stack up to the
# container cap. Queue them instead.
_work_slots = threading.BoundedSemaphore(int(os.environ.get("GRIBSVC_MAX_CONCURRENT", "2")))


def _backend(path):
    """Pick the parser module by file type: radar GeoTIFFs vs GRIB."""
    return geotiff if geotiff.is_geotiff(path) else grib


class Point(BaseModel):
    lat: float
    lon: float


class BBox(BaseModel):
    min_lon: float
    min_lat: float
    max_lon: float
    max_lat: float

    def as_tuple(self) -> tuple[float, float, float, float]:
        return (self.min_lon, self.min_lat, self.max_lon, self.max_lat)


class ExtractRequest(BaseModel):
    file: str
    param: str
    time: Optional[str] = None
    points: Optional[list[Point]] = None
    bbox: Optional[BBox] = None
    step: int = 1

    @model_validator(mode="after")
    def _exactly_one_target(self):
        if bool(self.points) == bool(self.bbox):
            raise ValueError("provide exactly one of 'points' or 'bbox'")
        return self


class RenderRequest(BaseModel):
    file: str
    param: str
    time: Optional[str] = None
    bbox: BBox
    width: int = 256
    height: int = 256
    colormap: str = "jet"
    vmin: Optional[float] = None
    vmax: Optional[float] = None


@app.get("/health")
def health():
    return {"status": "ok"}


@app.get("/grib/datasets")
def datasets():
    out = []
    for name in sources.list_files():
        path = sources.resolve(name)
        try:
            params = _backend(path).list_params(path)
        except grib.GribError as exc:
            out.append({"file": name, "error": str(exc)})
            continue
        out.append({"file": name, "messages": params})
    return {"data_dir": str(sources.config.grib_data_dir), "datasets": out}


@app.post("/grib/extract")
def extract(req: ExtractRequest):
    try:
        path = sources.resolve(req.file)
        at = grib.parse_time(req.time)
        backend = _backend(path)
        with _work_slots:
            if req.points:
                pts = [(p.lat, p.lon) for p in req.points]
                return backend.extract_points(path, req.param, pts, at)
            return backend.extract_bbox(path, req.param, req.bbox.as_tuple(), req.step, at)
    except sources.SourceError as exc:
        raise HTTPException(status_code=404, detail=str(exc))
    except grib.GribError as exc:
        raise HTTPException(status_code=422, detail=str(exc))
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))


class ExtractRasterRequest(BaseModel):
    file: str
    param: str
    time: Optional[str] = None
    bbox: BBox
    step: int = 1


@app.post("/grib/extract_raster")
def extract_raster(req: ExtractRasterRequest):
    """The bbox extract as little-endian float32 cells (NaN = masked), row-major
    north-to-south, with the grid geometry in X-Grid-* headers. Same soft-miss
    statuses as /grib/extract; a fraction of its CPU and payload."""
    try:
        path = sources.resolve(req.file)
        at = grib.parse_time(req.time)
        with _work_slots:
            grid = _backend(path).extract_bbox_raster(
                path, req.param, req.bbox.as_tuple(), req.step, at
            )
    except sources.SourceError as exc:
        raise HTTPException(status_code=404, detail=str(exc))
    except grib.GribError as exc:
        raise HTTPException(status_code=422, detail=str(exc))
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    return Response(
        content=raster.encode(grid), media_type=raster.MEDIA_TYPE, headers=raster.headers(grid)
    )


class ExtractSeriesRequest(BaseModel):
    file: str
    param: str
    bbox: BBox
    step: int = 1
    times: Optional[list[str]] = None


@app.post("/grib/extract_series")
def extract_series(req: ExtractSeriesRequest):
    try:
        path = sources.resolve(req.file)
        times = [grib.parse_time(t) for t in req.times] if req.times else None
        with _work_slots:
            return grib.extract_bbox_series(path, req.param, req.bbox.as_tuple(), req.step, times)
    except sources.SourceError as exc:
        raise HTTPException(status_code=404, detail=str(exc))
    except grib.GribError as exc:
        raise HTTPException(status_code=422, detail=str(exc))
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))


@app.post("/grib/extract_raster_series")
def extract_raster_series(req: ExtractSeriesRequest):
    """extract_series as binary: every frame's float32 cells concatenated in
    X-Valid-Times order (X-Grid-Frames of them), geometry in X-Grid-* headers."""
    try:
        path = sources.resolve(req.file)
        times = [grib.parse_time(t) for t in req.times] if req.times else None
        with _work_slots:
            grid = grib.extract_bbox_series_raster(
                path, req.param, req.bbox.as_tuple(), req.step, times
            )
    except sources.SourceError as exc:
        raise HTTPException(status_code=404, detail=str(exc))
    except grib.GribError as exc:
        raise HTTPException(status_code=422, detail=str(exc))
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    return Response(
        content=raster.encode(grid),
        media_type=raster.MEDIA_TYPE,
        headers=raster.series_headers(grid),
    )


class NowcastRequest(BaseModel):
    leads: int = nowcast.DEFAULT_LEADS


@app.post("/nowcast/run")
def nowcast_run(req: Optional[NowcastRequest] = None):
    leads = req.leads if req else nowcast.DEFAULT_LEADS
    try:
        with _work_slots:
            return nowcast.run(leads=leads)
    except grib.GribError as exc:
        raise HTTPException(status_code=422, detail=str(exc))


_RADAR_FRAME_NAME = re.compile(r"radar_(cmp_)?rr_\d{8}T\d{4}Z\.tif")


class RadarIngestRequest(BaseModel):
    src: str
    out: str
    time: str
    bbox: list[float] = Field(min_length=4, max_length=4)
    width: int = Field(gt=0, le=4096)
    height: int = Field(gt=0, le=4096)
    encoding: dict
    source: Optional[str] = None


@app.post("/radar/ingest")
def radar_ingest(req: RadarIngestRequest):
    if not _RADAR_FRAME_NAME.fullmatch(req.out):
        raise HTTPException(status_code=400, detail=f"invalid frame name {req.out!r}")
    try:
        src = sources.resolve(req.src)
        with _work_slots:
            return radar.ingest(
                src,
                src.parent / req.out,
                req.time,
                req.bbox,
                req.width,
                req.height,
                req.encoding,
                req.source,
            )
    except sources.SourceError as exc:
        raise HTTPException(status_code=404, detail=str(exc))
    except grib.GribError as exc:
        raise HTTPException(status_code=422, detail=str(exc))


@app.post("/grib/render")
def render_tile(req: RenderRequest):
    try:
        path = sources.resolve(req.file)
        at = grib.parse_time(req.time)
        with _work_slots:
            values, lats, lons, meta = _backend(path).field_grid(path, req.param, at)
            png = render.render_png(
                values, lats, lons, req.bbox.as_tuple(),
                req.width, req.height, req.colormap, req.vmin, req.vmax,
            )
    except sources.SourceError as exc:
        raise HTTPException(status_code=404, detail=str(exc))
    except grib.GribError as exc:
        raise HTTPException(status_code=422, detail=str(exc))
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=str(exc))

    headers = {"Cache-Control": "public, max-age=120"}
    if meta.get("valid_time"):
        headers["X-Data-Time"] = meta["valid_time"]
    return Response(content=png, media_type="image/png", headers=headers)
