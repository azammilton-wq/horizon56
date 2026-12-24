"""Quick pictures of meshes in software, for looking at the models while shaping them."""
import numpy as np
from numba import njit


@njit(cache=True)
def _raster(tri, w, h, zb, ib, bc):
    for t in range(tri.shape[0]):
        a, b, c = tri[t, 0], tri[t, 1], tri[t, 2]
        area = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
        if area >= 0:
            continue
        x0 = max(int(min(a[0], b[0], c[0])), 0); x1 = min(int(max(a[0], b[0], c[0])) + 1, w - 1)
        y0 = max(int(min(a[1], b[1], c[1])), 0); y1 = min(int(max(a[1], b[1], c[1])) + 1, h - 1)
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                px, py = x + 0.5, y + 0.5
                w0 = ((b[0] - px) * (c[1] - py) - (b[1] - py) * (c[0] - px)) / area
                w1 = ((c[0] - px) * (a[1] - py) - (c[1] - py) * (a[0] - px)) / area
                w2 = 1 - w0 - w1
                if w0 < 0 or w1 < 0 or w2 < 0:
                    continue
                z = 1 / (w0 / a[2] + w1 / b[2] + w2 / c[2])
                if z < zb[y, x]:
                    zb[y, x] = z
                    ib[y, x] = t
                    bc[y, x, 0] = w0 / a[2] * z; bc[y, x, 1] = w1 / b[2] * z; bc[y, x, 2] = w2 / c[2] * z


def picture(parts, eye, target, size=(480, 640), fov=20.0, sky=(0.60, 0.63, 0.66)):
    """parts: list of (vertices, faces, shade) where shade(points) gives (normal, colour)."""
    w, h = size
    eye, target = np.asarray(eye, float), np.asarray(target, float)
    fwd = target - eye; fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, [0, 1, 0]); right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    k = h / 2 / np.tan(np.radians(fov) / 2)
    img = np.ones((h, w, 3)) * np.array(sky)
    zb = np.full((h, w), 1e9)
    for verts, faces, shade in parts:
        q = verts - eye
        z = q @ fwd
        s = np.stack([w / 2 + k * (q @ right) / z, h / 2 - k * (q @ up) / z, z], -1)
        ib = np.full((h, w), -1); bc = np.zeros((h, w, 3))
        tri = s[faces][:, ::-1] if False else s[faces]
        _raster(tri, w, h, zb, ib, bc)
        m = ib >= 0
        f = faces[ib[m]]
        p = np.einsum("ij,ijk->ik", bc[m], verts[f])
        n, col = shade(p.astype(np.float32))
        img[m] = light(p, n, col, eye)
    img = np.clip(img, 0, 1) ** (1 / 2.2)
    return (img * 255).astype(np.uint8)


def light(p, n, col, eye):
    key = np.array([-0.5, 0.75, -0.65]); key /= np.linalg.norm(key)
    rim = np.array([0.8, 0.3, -0.2]); rim /= np.linalg.norm(rim)
    d = np.maximum(n @ key, 0)[:, None] * np.array([1.0, 0.96, 0.9]) * 1.0
    d += np.maximum(n @ rim, 0)[:, None] * np.array([0.7, 0.8, 1.0]) * 0.25
    d += (0.45 + 0.25 * n[:, 1:2]) * np.array([0.85, 0.92, 1.0])
    v = eye - p; v /= np.linalg.norm(v, axis=1)[:, None]
    hv = v + key; hv /= np.linalg.norm(hv, axis=1)[:, None]
    s = np.maximum((n * hv).sum(1), 0) ** 24 * 0.10
    return col * d + s[:, None]
