"""Continue the playable coast and water colour into the decorative polar artwork."""
import numpy as np
from PIL import Image


def _edge_profile(image, north, width, resampling):
    # Read the actual edge row before stretching longitude to atlas resolution.
    y = 0 if north else image.height - 1
    return np.asarray(image.crop((0, y, image.width, y + 1))
                      .resize((width, 1), resampling), dtype=np.float32)[0]


def _extend_material(colors, valid, fallback):
    # The projected coast can move by several pixels between adjacent parallels.
    # Fill missing colours from the nearest samples of that SAME material so
    # the peninsula carries parchment and the surrounding sea carries blue.
    xs = np.arange(len(valid))
    if not valid.any():
        return np.broadcast_to(fallback, (len(valid), 3))
    return np.column_stack([np.interp(xs, xs[valid], channel[valid], period=len(xs))
                            for channel in colors.T])


def _smooth(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def prepare(polar, northing, ground, land, water):
    """Return the replacement geographic RGBA polar plate in the supplied longitude frame.

    The caller pastes the playable rows over this plate afterwards. Work only
    outside that crop. Keep the polar coverage, with a two-row shoreline join
    to the playable peninsula at the south edge.
    """
    pixels = np.array(polar.convert("RGBA"))
    rows, width = pixels.shape[:2]
    edges = np.asarray(northing)
    if len(edges) != rows + 1 or ground.size != land.size:
        raise ValueError("Polar chart and native map dimensions disagree")
    north_rows = np.flatnonzero(np.minimum(edges[:-1], edges[1:]) >= land.height)[::-1]
    south_rows = np.flatnonzero(np.maximum(edges[:-1], edges[1:]) <= 0)
    for north, indices in ((True, north_rows), (False, south_rows)):
        if not len(indices):
            continue
        coast = _edge_profile(land, north, width, Image.Resampling.BILINEAR) / 255
        terrain = _edge_profile(ground, north, width, Image.Resampling.BILINEAR)
        blue = _edge_profile(water, north, width, Image.Resampling.BILINEAR)
        sea_edge = _extend_material(blue, coast < 0.02, np.median(blue, axis=0))
        land_edge = _extend_material(terrain, coast > 0.98, np.median(terrain, axis=0))
        near = pixels[indices[:3]]
        ocean = near[..., :3][near[..., 3] < 8]
        if not ocean.size:
            raise ValueError("Missing exterior ocean at polar chart join")
        old_blue = np.median(ocean, axis=0)
        shift = np.median(sea_edge, axis=0) - old_blue
        for distance, y in enumerate(indices):
            row = pixels[y]
            rgb = row[:, :3].astype(np.float32)
            coverage = row[:, 3:4].astype(np.float32) / 255
            if not north:
                # Caesar's southern seas are turquoise. Retint the original
                # dark open water, leaving white sea ice and land relief intact.
                ice = np.clip((rgb.mean(axis=1, keepdims=True) - old_blue.mean())
                              / max(1, 220 - old_blue.mean()), 0, 1)
                rgb += (1 - ice) * (1 - coverage) * shift
                # Reconcile slight raster differences for the first two rows.
                shore_mix = _smooth((distance + 0.5) / 2)
                coverage = coast[:, None] * (1 - shore_mix) + coverage * shore_mix
                row[:, 3] = (coverage[:, 0] * 255).round().astype(np.uint8)
            colour_mix = _smooth((distance + 0.5) / (rows * 3.5 / 180))
            native = land_edge * coverage + sea_edge * (1 - coverage)
            rgb = native * (1 - colour_mix) + rgb * colour_mix
            row[:, :3] = np.clip(rgb, 0, 255).round().astype(np.uint8)
    return Image.fromarray(pixels)
