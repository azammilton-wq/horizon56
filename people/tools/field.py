"""Distance fields: the clay from which the people are modelled.

A field is a function of points (N, 3) that gives the distance to a surface,
negative inside. Shapes are joined with soft unions, so skin and cloth flow
into each other. Everything here is plain numpy.
"""
import numpy as np
from scipy import ndimage

F = np.float32


def v(*a):
    return np.array(a, F)


def length(a):
    return np.sqrt(np.einsum("...i,...i->...", a, a))


def smin(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0.0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def smax(a, b, k):
    return -smin(-a, -b, k)


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mix(a, b, t):
    return a + (b - a) * t


def bump(x, at, wide):
    """A soft hill of height 1 at `at`."""
    return np.exp(-((x - at) / wide) ** 2)


def ball(p, c, r):
    """Ellipsoid with centre c. r is one radius or three."""
    r = np.broadcast_to(np.asarray(r, F), (3,))
    q = p - np.asarray(c, F)
    k0 = length(q / r)
    k1 = length(q / (r * r))
    return k0 * (k0 - 1.0) / np.maximum(k1, 1e-6)


def turned(p, c, x=0.0, y=0.0, z=0.0):
    """Points in a frame at c, turned by degrees about its axes."""
    return (p - np.asarray(c, F)) @ rot(x, y, z).astype(F)


def rot(x=0.0, y=0.0, z=0.0):
    x, y, z = np.radians([x, y, z])
    rx = np.array([[1, 0, 0], [0, np.cos(x), -np.sin(x)], [0, np.sin(x), np.cos(x)]])
    ry = np.array([[np.cos(y), 0, np.sin(y)], [0, 1, 0], [-np.sin(y), 0, np.cos(y)]])
    rz = np.array([[np.cos(z), -np.sin(z), 0], [np.sin(z), np.cos(z), 0], [0, 0, 1]])
    return ry @ rx @ rz


def along(p, a, b):
    """Share of the way from a to b (0 to 1) and the distance to that line."""
    a = np.asarray(a, F)
    d = np.asarray(b, F) - a
    q = p - a
    t = np.clip(q @ d / (d @ d), 0.0, 1.0)
    return t, length(q - t[..., None] * d)


def cone(p, a, b, r0, r1):
    """Capsule whose radius goes from r0 to r1."""
    t, d = along(p, a, b)
    return d - (r0 + (r1 - r0) * t)


def box(p, c, half, r=0.0):
    q = np.abs(p - np.asarray(c, F)) - (np.asarray(half, F) - r)
    return length(np.maximum(q, 0.0)) + np.minimum(q.max(-1), 0.0) - r


def path(p, points, radii, soft=0.0):
    """Tube along a line of points."""
    d = None
    for i in range(len(points) - 1):
        e = cone(p, points[i], points[i + 1], radii[i], radii[i + 1])
        d = e if d is None else (smin(d, e, soft) if soft > 0 else np.minimum(d, e))
    return d


def table(x, xs, ys):
    """Smooth curve through a table of numbers."""
    from scipy.interpolate import PchipInterpolator
    f = PchipInterpolator(xs, ys)
    return f(np.clip(x, xs[0], xs[-1])).astype(F)


# --- Noise ---

_rng = np.random.default_rng(6)
_N = 32
_lattice = ndimage.gaussian_filter(_rng.normal(size=(_N, _N, _N)), 0.55, mode="wrap").astype(F)
_lattice /= _lattice.std() * 2.2


def noise(p, size=1.0, seed=0):
    """Smooth noise, about -1 to 1, with features of `size` (one number or three)."""
    q = p / np.asarray(size, F) + seed * 7.31
    return ndimage.map_coordinates(_lattice, np.moveaxis(q % _N, -1, 0), order=1 if len(p) > 3e6 else 2,
                                   mode="grid-wrap", prefilter=False).astype(F)


def ridges(p, size=1.0, seed=0):
    """Rounded ridges between creases, 0 to 1, as cloth has them."""
    a = 1.0 - np.minimum(np.abs(noise(p, size, seed)) * 1.6, 1.0)
    return a * a


# --- Surfaces ---

def grad(f, p, e):
    """Outward normals of a field, by tetrahedral differences."""
    n = np.zeros_like(p)
    for k in ((1, -1, -1), (-1, -1, 1), (-1, 1, -1), (1, 1, 1)):
        k = np.array(k, F)
        n += k * f(p + k * e)[:, None]
    return n / np.maximum(length(n)[:, None], 1e-9)


def polygonise(f, low, high, h, coarse=4, slack=1.0):
    """Mesh of the zero surface inside a box, with cells of size h."""
    from skimage.measure import marching_cubes
    low, high = np.asarray(low, float), np.asarray(high, float)
    n = np.ceil((high - low) / (h * coarse)).astype(int) + 1
    H = h * coarse
    axes = [low[i] + np.arange(n[i]) * H for i in range(3)]
    g = np.stack(np.meshgrid(*axes, indexing="ij"), -1).astype(F)
    c = chunked(f, g.reshape(-1, 3)).reshape(n)
    m = (n - 1) * coarse + 1
    grid = [np.arange(m[i]) / coarse for i in range(3)]
    near = ndimage.binary_dilation(np.abs(c) < H * (1.0 + slack), iterations=1)
    fine = ndimage.zoom(c, m / n, order=1, grid_mode=False, mode="nearest").astype(F)
    active = np.zeros(m, bool)
    for i, j, k in np.argwhere(near[:-1, :-1, :-1]):
        active[i * coarse:(i + 1) * coarse + 1, j * coarse:(j + 1) * coarse + 1, k * coarse:(k + 1) * coarse + 1] = True
    idx = np.argwhere(active)
    pts = (low + idx * h).astype(F)
    fine[active] = chunked(f, pts)
    if fine.min() > 0 or fine.max() < 0:
        raise ValueError("nothing in the box")
    # Close the surface at the edge of the box.
    for a in range(3):
        s = [slice(None)] * 3
        for e in (0, -1):
            s[a] = e
            fine[tuple(s)] = np.maximum(fine[tuple(s)], h)
    verts, faces, _, _ = marching_cubes(fine, 0.0)
    return (low + verts * h).astype(F), faces.astype(np.int32)


def chunked(f, p, size=400000):
    if len(p) <= size:
        return np.asarray(f(p), F)
    from concurrent.futures import ThreadPoolExecutor
    parts = [p[i:i + size] for i in range(0, len(p), size)]
    with ThreadPoolExecutor(3) as pool:
        return np.concatenate([np.asarray(a, F) for a in pool.map(f, parts)])


def project(f, p, n, reach, steps=6):
    """Moves points onto the surface along their normals."""
    q = p.copy()
    moved = np.zeros(len(p), F)
    for _ in range(steps):
        d = np.clip(chunked(f, q), -reach, reach) * 0.85
        moved = np.clip(moved - d, -reach, reach)
        q = p + n * moved[:, None]
    return q
