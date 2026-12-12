"""Camera offset from the unchanged EU4 map to the corrected orbital atlas.

Input grid coordinates run north to south. Output is a signed, normalized
atlas displacement from the camera's nominal (-60 to +80 degrees) latitude.
Neither the province geometry nor any simulation coordinate changes here.
"""
from pathlib import Path

import numpy as np
from PIL import Image

from balance_map import read_ids, sets
from balance_positions import _records
import globe_projection as geo


HEIGHT, WIDTH = 256, 512


def _anchors(game, balanced):
    vanilla, projected = _records(game), _records(balanced)
    config = sets(game, "default.map")
    excluded = config["sea_starts"] | config["lakes"] | sets(game, "climate.txt")["impassable"]
    provinces = np.array(sorted(set(np.unique(read_ids(game)).tolist()) - excluded))
    old = np.array([vanilla[i][0][0] for i in provinces])
    new = np.array([projected[i][0][0] for i in provinces])
    uv = old / (5632, 2048)
    uv[:, 1] = 1 - uv[:, 1]
    latitude = np.array([geo.z_to_latitude(z) for z in new[:, 1]])
    dx = new[:, 0] / geo.WIDTH - uv[:, 0]
    dy = (-60 + 140 * old[:, 1] / 2048 - latitude) / 180
    delta = np.column_stack((dx - np.round(dx), dy))
    if len(provinces) != 3272 or not np.isfinite(delta).all() or np.any((uv < 0) | (uv >= 1)):
        raise ValueError("Expected 3272 valid EU4 1.37.5 province centres")
    return provinces, uv, delta


def _taps(uv):
    # Match linear sampling of the centre-addressed texture. Longitude is
    # periodic, latitude is not. Reuse the same stencil for depositing data.
    grid = uv * (WIDTH, HEIGHT) - 0.5
    cell = np.floor(grid).astype(int)
    x, y = cell.T
    tx, ty = (grid - cell).T
    return [(np.clip(row, 0, HEIGHT - 1), col % WIDTH, (wx * wy)[:, None])
            for col, wx in ((x, 1 - tx), (x + 1, tx))
            for row, wy in ((y, 1 - ty), (y + 1, ty))]


def _sample(field, taps):
    return sum(field[y, x] * weight for y, x, weight in taps)


def _fit(uv, delta, scales):
    # Normalized Gaussian regression on residuals, coarse to fine. The
    # extra 0.7 sample of zero residual keeps sparse ocean areas close to
    # their smoother parent scale. Vertical zero padding prevents wrap.
    field = np.broadcast_to(np.median(delta, axis=0), (HEIGHT, WIDTH, 2)).copy()
    taps = _taps(uv)
    radius2 = (np.fft.fftfreq(2 * HEIGHT)[:, None] ** 2 +
               np.fft.rfftfreq(WIDTH)[None, :] ** 2)
    for sigma in scales:
        residual = np.column_stack((delta - _sample(field, taps), np.ones(len(uv))))
        bins = np.zeros((3, 2 * HEIGHT, WIDTH))
        for y, x, weight in taps:
            np.add.at(bins, (slice(None), y, x), (residual * weight).T)
        kernel = np.exp(-2 * np.pi ** 2 * sigma ** 2 * radius2)
        values = np.fft.irfft2(np.fft.rfft2(bins) * kernel)
        values = values[:, :HEIGHT].transpose(1, 2, 0) * (2 * np.pi * sigma ** 2)
        field += values[:, :, :2] / (values[:, :, 2:] + 0.7)
    return field


def _error(field, uv, delta):
    return np.linalg.norm((_sample(field, _taps(uv)) - delta) * (360, 180), axis=1)


def _target_ids(points, reference):
    x = np.floor(points[:, 0] * geo.WIDTH).astype(int) % geo.WIDTH
    y = np.floor([geo.HEIGHT - geo.latitude_to_z(90 - 180 * v) for v in points[:, 1]])
    return reference[y.astype(int), x]


def _interior(province, prediction, reference):
    # Reunited Finnmark's eastern town gives an anomalous offset. Choose
    # the nearest point inside its own land with two pixels of clearance.
    y, x = np.nonzero(reference == province)
    safe = np.ones(len(x), bool)
    for j in range(-2, 3):
        for i in range(-2, 3):
            safe &= ((y+j >= 0) & (y+j < geo.HEIGHT) &
                     (reference[np.clip(y+j, 0, geo.HEIGHT-1), (x+i) % geo.WIDTH] == province))
    if not np.any(safe):
        raise ValueError(f"No safe interior camera anchor for {province}")
    dx = (x + 0.5) / geo.WIDTH - prediction[0]
    dy = geo.HEIGHT - y - 0.5 - geo.latitude_to_z(90 - 180 * prediction[1])
    d = ((dx - np.round(dx)) * geo.WIDTH) ** 2 + dy ** 2
    i = np.argmin(np.where(safe, d, np.inf))
    return (prediction[0] + dx[i] - np.round(dx[i]),
            0.5 - geo.z_to_latitude(geo.HEIGHT - y[i] - 0.5) / 180)


def encode(field):
    values = np.rint((field.astype(float) + (0.046875,0.125)) * (65536,32768)).astype(np.int32)
    if (values < 0).any() or (values >= (2048,8192)).any():
        raise ValueError("Out-of-range orbital camera offset")
    return values


def _align(provinces, uv, delta, keep, reference, scales):
    base = np.column_stack((uv[:, 0], 0.5 - (80 - 140 * uv[:, 1]) / 180))
    first = _fit(uv[keep], delta[keep], scales)
    predicted = base + _sample(first, _taps(uv))
    adjusted = delta.copy()
    for i in np.flatnonzero(~keep):
        adjusted[i] = _interior(provinces[i], predicted[i], reference) - base[i]

    # Near a border, rounding to an atlas texel can land on the wrong side
    # even if the continuous camera coordinate hits the correct province.
    # Test both the float field and its packed DDS equivalent. Retarget
    # only the misses to nearby texel centres and fit one smooth field.
    size = np.array((5632, 2048))
    window = np.indices((9, 9)).reshape(2, -1).T - 4
    taps = _taps(uv)
    for _ in range(3):
        field = _fit(uv, adjusted, scales).astype(np.float32)
        packed = encode(field) / (65536,32768) - (0.046875,0.125)
        hits = np.ones(len(provinces), bool)
        focus = base + _sample(field, taps)
        for points in (focus, base + _sample(packed, taps)):
            texels = (np.floor(points * size) + 0.5) / size
            hits &= (_target_ids(points, reference) == provinces)
            hits &= (_target_ids(texels, reference) == provinces)
        if hits.all():
            _check_grid(packed)
            return field
        for i in np.flatnonzero(~hits):
            candidates = (np.floor(focus[i] * size) + window + 0.5) / size
            valid = _target_ids(candidates, reference) == provinces[i]
            if not valid.any():
                raise ValueError(f"No nearby atlas anchor for {provinces[i]}")
            d = ((candidates - (base[i] + delta[i])) ** 2).sum(axis=1)
            adjusted[i] += candidates[np.argmin(np.where(valid, d, np.inf))] - focus[i]
    raise ValueError(f"Camera tracking missed provinces {provinces[~hits]}")


def _check_grid(field):
    # Bilinear interpolation has an affine Jacobian determinant in each
    # cell. A positive value at all four corners rules out local folding.
    du = (np.roll(field, -1, axis=1) - field) * WIDTH + (1, 0)
    dv = np.diff(field, axis=0) * HEIGHT + (0, 140 / 180)
    for u in (du[:-1], du[1:]):
        for v in (dv, np.roll(dv, -1, axis=1)):
            if np.any(u[..., 0] * v[..., 1] <= u[..., 1] * v[..., 0]):
                raise ValueError("Fold in orbital focus interpolation")


def make(game: Path, balanced: Path) -> np.ndarray:
    """Return float32 [256, 512, 2] (dx, dy) for top-left vanilla UVs."""
    provinces, uv, delta = _anchors(game, balanced)
    scales = (64, 32, 16, 8, 4)
    # Displaced town markers in reunited provinces can pull their whole
    # neighbourhood in the wrong direction. Reject a >1.5 degree residual
    # at the four-cell scale before fitting the final higher resolution.
    keep = _error(_fit(uv, delta, scales), uv, delta) <= 1.5
    reference = read_ids(balanced)
    with Image.open(balanced / "map/terrain.bmp") as image:
        reference[np.isin(np.asarray(image), (15, 17))] = 0
    field = _align(provinces, uv, delta, keep, reference,
                   scales + (2, 1.5, 1.35, 1.2, 1.1, 1.0))
    if not np.isfinite(field).all() or np.abs(field).max() >= 0.125:
        raise ValueError("Orbital focus displacement outside the signed atlas range")
    _check_grid(field)
    error = _error(field, uv[keep], delta[keep])
    print(f"Focus: {keep.sum()} towns, interior fallback {provinces[~keep].tolist()}, "
          f"angular residual median {np.median(error):.3f}, "
          f"p95 {np.percentile(error, 95):.3f}, max {error.max():.3f} degrees", flush=True)
    return np.ascontiguousarray(field)
