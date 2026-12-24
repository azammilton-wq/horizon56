"""Models the people and bakes them: meshes in three sizes, textures and movements.

    python bake.py OUT [name ...]

Writes raw files that people/tools/pack.gd turns into Godot resources. Needs numpy,
scipy, scikit-image, fast-simplification, xatlas, numba and Pillow. Takes about two
minutes for each person and pose. The game only loads the results.
"""
import json, os, sys, time
import numpy as np
from numba import njit
from PIL import Image
from scipy import ndimage
import fast_simplification, xatlas
from field import F, length, grad, polygonise, project, chunked, step, noise
from skeleton import BONES, INDEX
import folk, clips

# name, share of the triangles, texture size
LEVELS = [("near", 1.0, 1024), ("mid", .20, 512), ("far", .045, 128)]
SMALL = {"mid": {"glasses": 0.12, "pass": .25, "phone": 1.0, "eyes": .45}, "far": {"glasses": 0, "phone": 0, "pass": 0, "beard": .06, "eyes": .10}}


def normals_of(v, t):
    n = np.zeros_like(v)
    f = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
    for k in range(3):
        np.add.at(n, t[:, k], f)
    return n / np.maximum(length(n)[:, None], 1e-12)


def biggest(v, t, least=.02):
    """Drops crumbs: loose pieces with a small share of the triangles."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    n = len(v)
    g = coo_matrix((np.ones(len(t) * 2), (np.r_[t[:, 0], t[:, 1]], np.r_[t[:, 1], t[:, 2]])), (n, n))
    _, lab = connected_components(g, directed=False)
    size = np.bincount(lab[t[:, 0]], minlength=lab.max() + 1)
    keep = size[lab[t[:, 0]]] > least * len(t)
    return compact(v, t[keep])


def compact(v, t):
    used, back = np.unique(t, return_inverse=True)
    return v[used], back.reshape(t.shape).astype(np.int32)


def reduce(v, t, count):
    if len(t) <= count:
        return v, t
    # Unwelded inputs make holes, so weld first.
    for agg in (2, 5, 8):  # gently first, harder when it gets stuck
        a, b = fast_simplification.simplify(v.astype(np.float32), t.astype(np.int32), target_count=int(count), agg=agg)
        if len(b) < count * 1.1 + 4:
            break
    a, b = np.asarray(a, F), np.asarray(b, np.int32)
    e = np.cross(a[b[:, 1]] - a[b[:, 0]], a[b[:, 2]] - a[b[:, 0]])
    return compact(a, b[length(e) > 1e-12])


SEGMENTS = {"pelvis": ("pelvis", "spine"), "spine": ("spine", "chest"), "chest": ("chest", "neck"), "neck": ("neck", "head"), "head": ("head", None),
            "clav": ("clav", "upper"), "upper": ("upper", "fore"), "fore": ("fore", "hand"), "hand": ("hand", "fingers"), "fingers": ("fingers", None),
            "thigh": ("thigh", "shin"), "shin": ("shin", "foot"), "foot": ("foot", None), "phone": ("phone", None)}
THICK = {"pelvis": .085, "spine": .080, "chest": .085, "neck": .04, "head": .085, "clav": .035, "upper": .035, "fore": .028, "hand": .03, "fingers": .012,
         "thigh": .062, "shin": .045, "foot": .035, "phone": .05}


def weights(part, v, body):
    """Up to four bones for each point, by the distance to their lines."""
    g = body.g
    if part.bones == ["phone"]:
        i = np.zeros((len(v), 4), np.uint8); i[:, 0] = INDEX["phone"]
        w = np.zeros((len(v), 4)); w[:, 0] = 1
        return i, w
    d = []
    for b in part.bones:
        base, side = (b[:-2], b[-2:]) if b[-2:] in ("_l", "_r") else (b, "")
        a, c = SEGMENTS[base]
        p0 = g[a + side][:3, 3]
        if c is None:
            m = g[a + side]
            p1 = p0 + {"head": m[:3, 1] * .14, "fingers": m[:3, 0] * .08, "foot": -m[:3, 2] * .12, "phone": m[:3, 1] * .01}[base]
        else:
            key = c + side if c + side in g else c
            p1 = g[key][:3, 3]
        q = v - p0
        e = p1 - p0
        t = np.clip(q @ e / (e @ e), 0, 1)
        d.append(length(q - t[:, None] * e) - THICK[base])
    d = np.stack(d, 1)
    # Skirts: the two legs share the cloth between them, and the hips hold its upper part.
    w = np.exp(-(d - d.min(1, keepdims=True)) / part.soft)
    names = part.bones
    if "thigh_l" in names and part.name not in ("trousers",):
        for k in ("thigh", "shin"):
            if k + "_l" in names:
                l, r = names.index(k + "_l"), names.index(k + "_r")
                both = w[:, l] + w[:, r]
                x = v[:, 0]
                s = step(-.10, .10, x)
                w[:, l], w[:, r] = both * (1 - s), both * s
    if "chest" in names and any(n.startswith("upper") for n in names):
        # The trunk does not follow a lifted arm: cloth belongs to the surface it lies on.
        trunk = body.loft(v.astype(np.float32), .014)
        for s in ("_l", "_r"):
            if "upper" + s not in names:
                continue
            t, a, _ = body.limb(v.astype(np.float32), s[1:], "arm")
            on = step(-.016, .016, trunk - (a - .050))
            on = np.maximum(on, step(.34, .06, t))
            if part.name not in ("shirt", "panjabi", "blouse", "kameez", "kurti", "abaya"):
                on = on * .25 * step(.6, .1, t)  # scarves and straps lie on the shoulder and do not go up with the arm
            for k in ("upper", "fore", "hand"):
                if k + s in names:
                    w[:, names.index(k + s)] *= on
            off = 1 - on * step(.20, .55, t)
            for k in ("pelvis", "spine", "chest"):
                if k in names:
                    w[:, names.index(k)] *= off
    if part.name == "trousers" and not body.seated:
        h = body.sk.h
        own = step(.47 * h, .43 * h, v[:, 1])
        for s, way in (("_l", -1), ("_r", 1)):
            for k in ("thigh", "shin"):
                w[:, names.index(k + s)] *= 1 - own * (v[:, 0] * way < 0)
    if part.name.startswith("hand"):
        # Only the fingers bend at the knuckles, not the thumb.
        s = part.name[-2:]
        m = np.linalg.inv(g["hand" + s])
        q = (v @ m[:3, :3].T + m[:3, 3]) / body.sk.hand_scale
        f = step(8.4, 10.4, q[:, 0]) * step(3.9, 3.4, np.abs(q[:, 1]) + np.clip(q[:, 2] * 0, 0, 0)) * (q[:, 1] < 4.6)
        thumb = (q[:, 1] > 3.6) & (q[:, 0] < 12) & (q[:, 2] < -1.4)
        f = np.where(thumb, 0, np.where(q[:, 0] > 10.4, 1, f))
        i, h = names.index("fingers" + s), names.index("hand" + s)
        both = w[:, i] + w[:, h]
        far = q[:, 0] > 3
        w[:, i] = np.where(far, both * f, 0)
        w[:, h] = np.where(far, both * (1 - f), both)
        w[far, names.index("fore" + s)] *= .0
        w[far & (both < 1e-6), h] = 1
    if part.name in ("face", "hair", "beard", "eyes", "scarf", "saree", "cap", "glasses") and "head" in names:
        m = np.linalg.inv(g["head"])
        q = v @ m[:3, :3].T + m[:3, 3]
        h = names.index("head")
        k = step(-.075, -.015, q[:, 1] + .30 * np.clip(-q[:, 2], 0, .1))
        rest = w.copy(); rest[:, h] = 0
        s = rest.sum(1, keepdims=True)
        rest = np.where(s > 1e-9, rest / np.maximum(s, 1e-9), 0)
        if len(names) > 1:
            w = rest * (1 - k[:, None])
            w[:, h] = k
            w[(s[:, 0] < 1e-9), h] = 1
    order = np.argsort(-w, 1)[:, :4]
    ww = np.take_along_axis(w, order, 1)
    if ww.shape[1] < 4:
        ww = np.pad(ww, ((0, 0), (0, 4 - ww.shape[1])))
        order = np.pad(order, ((0, 0), (0, 4 - order.shape[1])))
    ww = ww / np.maximum(ww.sum(1, keepdims=True), 1e-12)
    ids = np.array([INDEX[b] for b in names], np.uint8)[order]
    return ids, ww


@njit(cache=True)
def _fill(uv, tri, size, tid, bary):
    for t in range(tri.shape[0]):
        a, b, c = uv[tri[t, 0]], uv[tri[t, 1]], uv[tri[t, 2]]
        area = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
        if abs(area) < 1e-12:
            continue
        x0 = max(int(min(a[0], b[0], c[0])) - 1, 0); x1 = min(int(max(a[0], b[0], c[0])) + 2, size)
        y0 = max(int(min(a[1], b[1], c[1])) - 1, 0); y1 = min(int(max(a[1], b[1], c[1])) + 2, size)
        for y in range(y0, y1):
            for x in range(x0, x1):
                px, py = x + .5, y + .5
                w0 = ((b[0] - px) * (c[1] - py) - (b[1] - py) * (c[0] - px)) / area
                w1 = ((c[0] - px) * (a[1] - py) - (c[1] - py) * (a[0] - px)) / area
                w2 = 1 - w0 - w1
                if min(w0, w1, w2) >= -1e-4:
                    tid[y, x] = t
                    bary[y, x, 0] = w0; bary[y, x, 1] = w1; bary[y, x, 2] = w2


def tangents(v, n, uv, t):
    """Tangents along +U, with the sign that Godot wants (green up)."""
    e1, e2 = v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]
    d1, d2 = uv[t[:, 1]] - uv[t[:, 0]], uv[t[:, 2]] - uv[t[:, 0]]
    r = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    r = np.where(np.abs(r) < 1e-14, 1e-14, r)
    tu = (e1 * d2[:, 1:2] - e2 * d1[:, 1:2]) / r[:, None]
    tv = (e2 * d1[:, 0:1] - e1 * d2[:, 0:1]) / r[:, None]
    area = np.abs(length(np.cross(e1, e2)))[:, None]
    tu = tu / np.maximum(length(tu)[:, None], 1e-12) * area
    tv = tv / np.maximum(length(tv)[:, None], 1e-12) * area
    a, b = np.zeros_like(v), np.zeros_like(v)
    for k in range(3):
        np.add.at(a, t[:, k], tu); np.add.at(b, t[:, k], tv)
    a = a - n * (a * n).sum(1, keepdims=True)
    bad = length(a) < 1e-9
    a[bad] = np.cross(n[bad], [0.31, .8, .5])
    a /= np.maximum(length(a)[:, None], 1e-12)
    w = np.where((np.cross(n, a) * -b).sum(1) < 0, -1.0, 1.0)
    return a, w


def make_level(parts, dense, body, share, size, level, shapes_all):
    """One mesh of all parts with one texture."""
    small = SMALL.get(level, {})
    pieces = []
    for part, (v, t) in zip(parts, dense):
        k = small.get(part.name, share)
        if k == 0:
            continue
        a, b = reduce(v, t, max(part.triangles * k, 8))
        a = project(part.shape, a, normals_of(a, b), .004 if level == "near" else .010, 4)
        n = grad(part.shape, a, .0015 if level == "near" else .005 if level == "mid" else .015)
        flat = normals_of(a, b)
        wrong = (n * flat).sum(1) < .2
        n[wrong] = flat[wrong]
        pieces.append((part, a, b, n))
    atlas = xatlas.Atlas()
    for part, a, b, n in pieces:
        k = part.texels ** .5
        atlas.add_mesh((a * k).astype(np.float32), b.astype(np.uint32), n.astype(np.float32))
    co, po = xatlas.ChartOptions(), xatlas.PackOptions()
    co.max_cost = 4.0 if level == "near" else 6.0
    co.normal_deviation_weight = 1.2
    po.resolution = size
    po.padding = {"near": 4, "mid": 3, "far": 2}[level]
    po.bilinear = True
    po.bruteForce = False
    # Largest scale that still fits one page.
    area = sum(length(np.cross(a[b[:, 1]] - a[b[:, 0]], a[b[:, 2]] - a[b[:, 0]])).sum() / 2 * p.texels for p, a, b, _ in pieces)
    scale = np.sqrt(size * size * .74 / area)
    for _ in range(14):
        po.texels_per_unit = float(scale)
        atlas.generate(co, po)
        if atlas.atlas_count == 1 and max(atlas.width, atlas.height) <= size:
            break
        scale *= .955
    W = np.array([atlas.width, atlas.height], float)
    V, N, T, UV, PID = [], [], [], [], []
    at = 0
    for i, (part, a, b, n) in enumerate(pieces):
        m, t, uv = atlas[i]
        V.append(a[m]); N.append(n[m]); T.append(t.astype(np.int64) + at); UV.append(uv * W); PID.append(np.full(len(m), i))
        at += len(m)
    V, N, T, UV, PID = np.concatenate(V).astype(F), np.concatenate(N).astype(F), np.concatenate(T), np.concatenate(UV), np.concatenate(PID)
    TAN, SIGN = tangents(V, N, UV * np.array([1, 1.0]), T)
    # Texels
    tid = np.full((size, size), -1, np.int64); bary = np.zeros((size, size, 3))
    _fill(UV, T, size, tid, bary)
    on = tid >= 0
    f = T[tid[on]]; w = bary[on][:, :, None]
    P = (V[f] * w).sum(1).astype(F)
    n = (N[f] * w).sum(1); n /= np.maximum(length(n)[:, None], 1e-9)
    ta = (TAN[f] * w).sum(1); ta /= np.maximum(length(ta)[:, None], 1e-9)
    sg = SIGN[f[:, 0]]
    pid = PID[f[:, 0]]
    col, nt = np.zeros_like(P), np.zeros_like(P)
    for i, (part, *_x) in enumerate(pieces):
        m = pid == i
        if not m.any():
            continue
        g = n[m].astype(F)
        p = project(part.shape, P[m], g, {"near": .005, "mid": .012, "far": .025}[level], 5)
        e = {"near": .0006 if part.cell < .003 else .0011, "mid": .0025, "far": .008}[level]
        q = np.concatenate([grad(part.fine, p[j:j + 200000], e) for j in range(0, len(p), 200000)])
        turned_away = (q * g).sum(1) < .15
        q[turned_away] = g[turned_away]
        nt[m] = q
        c = np.concatenate([part.colour(p[j:j + 200000]) for j in range(0, len(p), 200000)])
        # Hollows of the cloth and the face are a little darker.
        h = .007
        cave = np.clip((h - chunked(part.shape, p + q * h)) / h, 0, 1)
        col[m] = c * (1 - .55 * cave)[:, None]
    bi = np.cross(n, ta) * sg[:, None]
    nx, ny, nz = (nt * ta).sum(1), (nt * bi).sum(1), (nt * n).sum(1)
    s = 1 / np.maximum(np.sqrt(nx ** 2 + ny ** 2 + nz ** 2), 1e-9)
    nim = np.full((size, size, 3), [127.5, 127.5, 255.0])
    nim[on] = np.stack([nx * s, ny * s, np.maximum(nz * s, 0)], -1) * 127.5 + 127.5
    srgb = np.where(col <= .0031308, col * 12.92, 1.055 * np.power(np.clip(col, 1e-6, 1), 1 / 2.4) - .055)
    cim = np.zeros((size, size, 3)); cim[on] = np.clip(srgb, 0, 1) * 255
    # Colours run on past the seams, so that small mip levels stay clean.
    _, (iy, ix) = ndimage.distance_transform_edt(~on, return_indices=True)
    cim, nim = cim[iy, ix], nim[iy, ix]
    # Shade from the other parts, for each vertex.
    ao = np.ones(len(V))
    for h, k in ((.012, .22), (.035, .40), (.090, .45), (.18, .30)):
        p = (V + N * h).astype(F)
        d = np.full(len(V), 9.0, F)
        for part in shapes_all:
            box = np.all((p > part.low - h) & (p < part.high + h), 1)
            if box.any():
                d[box] = np.minimum(d[box], chunked(part.shape, p[box]))
        ao -= k * np.clip((h - d) / h, 0, 1) * .8
    ao = np.clip(ao, .12, 1)
    B, WT, COL = np.zeros((len(V), 4), np.uint8), np.zeros((len(V), 4)), np.zeros((len(V), 4))
    for i, (part, *_x) in enumerate(pieces):
        m = PID == i
        B[m], WT[m] = weights(part, V[m], body)
        COL[m] = [part.tint == 1, part.tint == 2, part.kind, 1]
    COL[:, 3] = ao
    return dict(v=V, n=N, t=T, uv=UV / size, tan=np.concatenate([TAN, SIGN[:, None]], 1), bones=B, weights=WT, col=COL), cim.astype(np.uint8), np.clip(nim, 0, 255).astype(np.uint8)


def person(name, seated, out, quick=False):
    t0 = time.time()
    w, body = folk.make(name, seated)
    parts = [p for p in w.parts]
    dense = []
    for p in parts:
        v, t = polygonise(p.shape, p.low, p.high, p.cell * (1.5 if quick else 1.0))
        if p.keep is not None:
            t = t[p.keep(v)[t].any(1)]
        v, t = biggest(*compact(v, t), least=.02 if p.name != "phone" else 0)
        # A first cut keeps what follows quick.
        v, t = reduce(v, t, max(p.triangles * 7, 400))
        dense.append((v, t))
    tag = name + ("_sit" if seated else "")
    info = dict(name=name, seated=seated, levels={}, head=[float(x) for x in body.g["head"][:3, 3]], height=body.sk.h)
    for level, share, size in LEVELS:
        m, c, n = make_level(parts, dense, body, share, size, level, parts)
        info["levels"][level] = dict(vertices=len(m["v"]), triangles=len(m["t"]))
        with open(f"{out}/{tag}_{level}.bin", "wb") as f:
            f.write(np.array([len(m["v"]), len(m["t"])], np.int32).tobytes())
            f.write(m["v"].astype("<f4").tobytes()); f.write(m["n"].astype("<f4").tobytes())
            f.write(m["tan"].astype("<f4").tobytes()); f.write(m["uv"].astype("<f4").tobytes())
            f.write(m["col"].astype("<f4").tobytes())
            f.write(m["bones"].astype(np.uint8).tobytes())
            f.write(np.clip(np.round(m["weights"] * 255), 0, 255).astype(np.uint8).tobytes())
            f.write(m["t"][:, ::-1].astype("<i4").tobytes())  # Godot's front faces are clockwise
        Image.fromarray(c).save(f"{out}/{tag}_{level}_a.webp", quality=90, method=6)
        if level != "far":
            Image.fromarray(n).save(f"{out}/{tag}_{level}_n.webp", lossless=True, method=4)
    clips.bake(body.sk, seated, body.g).astype("<f4").tofile(f"{out}/{tag}_moves.bin")
    json.dump(info, open(f"{out}/{tag}.json", "w"))
    print(tag, info["levels"], "%.0f s" % (time.time() - t0), flush=True)


if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    json.dump(dict(stand=clips.table_of(clips.STAND), sit=clips.table_of(clips.SIT), bones=len(BONES), step=clips.STEP), open(out + "/clips.json", "w"))
    for a in sys.argv[2:] or list(folk.PEOPLE):
        name, _, pose = a.partition(":")
        for seated in (False, True):
            if pose in ("", "sit" if seated else "stand"):
                person(name, seated, out, quick="QUICK" in os.environ)
