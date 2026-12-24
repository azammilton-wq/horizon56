"""Movements: every clip is a list of poses, baked to one matrix per bone and frame.

Frame numbers are the same for all people, so the game needs one table only.
"""
import numpy as np
from skeleton import Skeleton, BONES, standing, sitting, unit, SOLE

STAND = [("idle", 32, 5.0), ("shift", 32, 7.0), ("phone", 24, 6.0), ("walk", 32, 1.0), ("strap_r", 24, 5.0), ("strap_l", 24, 5.0),
         ("pole", 24, 5.0), ("sit_down", 20, 1.3)]
SIT = [("sit", 24, 6.0), ("sit_phone", 24, 6.0), ("sit_high", 24, 6.0), ("sit_high_phone", 24, 6.0)]
STEP = .77          # length of a double step as a share of body height
STRAP_GRIP = 1.488  # height of the lower edge of a strap ring over the saloon floor
HIGH = .052         # the platform benches are this much higher than the seats


def wave(t, k=1, at=0.0):
    return np.sin(2 * np.pi * (k * t + at))


def grip(point, along, thumb, sk, s, a=8.6, c=-2.0):
    """Wrist position that puts the palm at a point."""
    al = unit(np.array(along, float)); th = np.array(thumb, float)
    th = unit(th - al * (al @ th))
    back = np.cross(al, th) * s
    return np.array(point, float) - (al * a + back * c) * sk.hand_scale


def hang(sk, s, swing=0.0, out=.035, bend=.03):
    """Arm hanging at the side. swing is forward in metres."""
    sh = sk.shoulder * np.array([s, 1, 1])
    n = (sk.upper + sk.fore) * .992
    x, z = out * sk.h, -.02 * sk.h - swing
    lift = max(swing, 0) * .22 + bend * .1
    y = -np.sqrt(max(n * n - x * x - z * z, .01)) + lift
    a = np.array([-s * .06, -1, -.12 - swing * 1.4])
    return dict(wrist=sh + np.array([s * x, y, z]), elbow=(s * .35, 0, 1.0), along=a, thumb=(-s * .35, -.1, -1), curl=12)


def feet(sk, wide=.056):
    return {("leg_l" if s < 0 else "leg_r"): dict(ankle=(s * wide * sk.h, sk.ankle_y, .030), knee=(s * .10, 0, -1), yaw=-s * 8.0) for s in (-1, 1)}


def idle(sk, t):
    p = feet(sk)
    p.update(at=(.006 * wave(t), -.004 * sk.h, 0), spine=(.4 * wave(t, 2), 0, 0), chest=(.8 * wave(t, 2, .1), .8 * wave(t), 0), head=(1.5 * wave(t, 1, .3), 2.5 * wave(t, 1, .6), 0))
    for n, s in (("l", -1), ("r", 1)):
        p["arm_" + n] = hang(sk, s, .006 * wave(t, 1, .2 * s))
    return p


def shift(sk, t):
    """Weight on one leg."""
    p = feet(sk, .066)
    k = 1.0
    p.update(at=(.028 * k + .004 * wave(t), -.012 * sk.h, 0), turn=(0, 4, -3.0), spine=(0, -1, 2.5), chest=(.8 * wave(t, 2), -2, 1.5), head=(1.0 * wave(t, 1, .2), 3 * wave(t), -1))
    p["leg_l"].update(ankle=(-.085 * sk.h, sk.ankle_y, -.030), yaw=16)
    p["arm_l"] = hang(sk, -1, .03 + .005 * wave(t), .042)
    p["arm_r"] = hang(sk, 1, -.004, .030)
    return p


def phone_arm(sk, p, y, z, x=.03, tilt=.62):
    along = (-.34, tilt, -1)
    thumb = (-1, .10, .45) if False else (.62, .75, .0)
    # Palm up and towards the face, thumb outwards for the right hand.
    p["arm_r"] = dict(wrist=grip((x, y, z), along, thumb, sk, 1), elbow=(.45, -1, .35), along=along, thumb=thumb, curl=24)
    p["phone"] = "r"


def phone(sk, t):
    p = feet(sk)
    h = sk.h
    p.update(at=(-.008, -.006 * h, 0), spine=(-1, 0, 0), chest=(-3 + .6 * wave(t, 2), 0, 0), neck=(-12, 0, 0), head=(-13 + .8 * wave(t), 2 * wave(t, 1, .4), 0))
    phone_arm(sk, p, .700 * h + .002 * wave(t, 2), -.185 * h)
    p["arm_l"] = hang(sk, -1, .004 * wave(t), .034)
    return p


def walk(sk, t):
    h = sk.h
    L = STEP * h
    stand = .62
    p = dict(at=(.014 * wave(t, 1, .02), -.018 * h + .015 * h * np.cos(4 * np.pi * (t - .30)), -.006 * h), turn=(-2.5, 5 * wave(t, 1, .27), 1.6 * wave(t, 1, 0)),
             spine=(0, -4 * wave(t, 1, .27), -1.2 * wave(t)), chest=(-.5, -6 * wave(t, 1, .27), 0), neck=(1, 3 * wave(t, 1, .27), 0), head=(2, 2 * wave(t, 1, .27), 0))
    heel, ball = np.array([0, -sk.ankle_y, .050]), np.array([0, -sk.ankle_y, -.112])
    from field import rot
    def planted(z, pitch, pivot):
        """Ankle for a sole that touches the floor at the pivot. z is where the ankle would be flat."""
        r = rot(pitch, 0, 0)
        return (np.array([0, sk.ankle_y, z]) + pivot) - r @ pivot
    for n, s, off in (("l", -1, 0.0), ("r", 1, .5)):
        u = (t + off) % 1.0
        def stance(v_):
            z = -stand * L / 2 + v_ * L
            if v_ < .10:
                return planted(z, 17 * (1 - v_ / .10), heel), 17 * (1 - v_ / .10)
            if v_ < .36:
                return planted(z, 0, heel), 0.0
            k = (v_ - .36) / (stand - .36)
            a = -46 * k ** 1.7
            return planted(z, a, ball), a
        if u < stand:
            at, pitch = stance(u)
        else:
            k = (u - stand) / (1 - stand)
            a0, p0 = stance(stand - 1e-6)
            a1, p1 = stance(0.0)
            e = k * k * (3 - 2 * k)
            at = a0 + (a1 - a0) * e
            at[1] += .045 * h * np.sin(np.pi * k) ** 1.2 * .55
            pitch = p0 * (1 - min(k / .55, 1)) ** 1.3 + p1 * max((k - .45) / .55, 0) + 4 * np.sin(np.pi * k)
        p["leg_" + n] = dict(ankle=(s * .036 * h, max(at[1], sk.ankle_y * .98), at[2]), pitch=pitch, yaw=-s * 5, knee=(s * .04, 0, -1))
        p["arm_" + n] = hang(sk, s, (.105 if not sk.woman else .080) * h * np.cos(2 * np.pi * (t + off + .5)) + .01, .038, .1)
    return p


def strap(sk, t, side):
    h = sk.h
    s = 1 if side == "r" else -1
    p = feet(sk, .070)
    p.update(at=(.010 * wave(t) - s * .004, -.008 * h, .004 * wave(t, 1, .3)), turn=(0, 0, 1.0 * wave(t)), chest=(.6 * wave(t, 2), s * 3, 0), head=(2 + 1.2 * wave(t, 1, .3), 4 * wave(t, 1, .1), 0))
    along, thumb = (0, 1, -.18), (-s, 0, 0)
    q = grip((s * .115, STRAP_GRIP, -.32), along, thumb, sk, s, a=9.2, c=-1.9)
    p["arm_" + side] = dict(wrist=q, elbow=(s * 1.0, -.55, .15), along=along, thumb=thumb, curl=78)
    p["shrug_" + side] = (13, 4)
    o = "l" if side == "r" else "r"
    p["arm_" + o] = hang(sk, -s, .008 * wave(t), .036)
    return p


def pole(sk, t):
    h = sk.h
    p = feet(sk, .068)
    p.update(at=(.012 * wave(t), -.008 * h, 0), chest=(.6 * wave(t, 2), -3, 0), head=(1 + wave(t, 1, .3), 4 * wave(t, 1, .1), 0))
    along, thumb = (-.75, .25, -1), (0, 1, .25)
    p["arm_r"] = dict(wrist=grip((.10, .735 * h, -.33), along, thumb, sk, 1, a=8.8, c=-2.4), elbow=(.6, -1, .3), along=along, thumb=thumb, curl=74)
    p["arm_l"] = hang(sk, -1, .008 * wave(t), .036)
    return p


def sit(sk, t, high=False, tel=False):
    p = sitting(sk)
    up = HIGH if high else 0.0
    x, y, z = p["at"]
    p["at"] = (x, y + up, z)
    for n in "lr":
        a = p["arm_" + n]
        a["wrist"] = np.array(a["wrist"], float) + np.array([0, up + .001 * wave(t, 2), 0])
        if high:
            l = p["leg_" + n]
            l["ankle"] = (l["ankle"][0], l["ankle"][1], l["ankle"][2] + .030)
    p["chest"] = (-3 + .7 * wave(t, 2), 0, 0)
    p["head"] = (3 + 1.2 * wave(t, 1, .2), 3 * wave(t), 0)
    if tel:
        p["neck"] = (-13, 0, 0)
        p["head"] = (-9 + .8 * wave(t), 1.5 * wave(t, 1, .3), 0)
        phone_arm(sk, p, .418 + up + .285 + .002 * wave(t, 2), -.30, .02, .75)
        p["arm_l"].update(wrist=np.array([-.075, .418 + up + .215, -.17]), along=(.55, -.18, -1), thumb=(1, .3, 0))
    return p


def blend(a, b, k):
    """Pose between two poses."""
    out = {}
    for key in set(a) | set(b):
        if key == "phone":
            continue
        x, y = a.get(key), b.get(key)
        if isinstance(x, dict) or isinstance(y, dict):
            out[key] = {}
            for i in set(x) | set(y):
                d = dict(along=(0, -1, 0), thumb=(0, 0, -1), curl=0.0, pitch=0.0)
                u, w = x.get(i, d.get(i)), y.get(i, d.get(i))
                out[key][i] = np.array(u, float) * (1 - k) + np.array(w, float) * k if not np.isscalar(u) else u * (1 - k) + w * k
        else:
            zero = (0, 0, 0) if not key.startswith("shrug") else (0, 0)
            out[key] = tuple(np.array(x if x is not None else zero, float) * (1 - k) + np.array(y if y is not None else zero, float) * k)
    return out


def sit_down(sk, t):
    """From standing in front of the seat, facing away from it. The feet stay where they are,
    so the origin moves from between the feet to below the hips."""
    a, b = idle(sk, 0.0), sit(sk, 0.0)
    # The seated feet are this far ahead of the seated origin.
    ahead = .5 * (b["leg_l"]["ankle"][2] + b["leg_r"]["ankle"][2]) - .030
    a["at"] = (a["at"][0], a["at"][1], a["at"][2] + ahead)
    for n in "lr":
        a["leg_" + n]["ankle"] = tuple(np.array(a["leg_" + n]["ankle"]) + np.array([0, 0, ahead]))
        a["arm_" + n]["wrist"] = np.array(a["arm_" + n]["wrist"]) + np.array([0, 0, ahead])
    k = t * t * (3 - 2 * t)
    p = blend(a, b, k)
    lean = np.sin(np.pi * k)
    p["turn"] = tuple(np.array(p["turn"]) + np.array([-24 * lean, 0, 0]))
    p["neck"] = tuple(np.array(p.get("neck", (0, 0, 0))) + np.array([9 * lean, 0, 0]))
    # Hips go back early, then down.
    at = np.array(p["at"])
    at[1] = a["at"][1] + (b["at"][1] - a["at"][1]) * k ** 1.25
    at[2] = a["at"][2] + (b["at"][2] - a["at"][2]) * min(k * 1.15, 1) - .05 * lean
    p["at"] = tuple(at)
    for n in "lr":
        p["arm_" + n]["wrist"] = np.array(p["arm_" + n]["wrist"]) + np.array([0, .02 * lean, -.10 * lean])
    return p


MAKERS = {"idle": idle, "shift": shift, "phone": phone, "walk": walk, "strap_r": lambda s, t: strap(s, t, "r"), "strap_l": lambda s, t: strap(s, t, "l"),
          "pole": pole, "sit_down": sit_down, "sit": sit, "sit_phone": lambda s, t: sit(s, t, False, True),
          "sit_high": lambda s, t: sit(s, t, True), "sit_high_phone": lambda s, t: sit(s, t, True, True)}
LOOPS = lambda n: n != "sit_down"


def bake(sk, seated, bind):
    """Array (frames, bones * 3, 4) of skinning matrices. Loops end with a copy of their first frame."""
    bind = dict(bind)
    m = np.eye(4); m[:3, 3] = (0, .9, .3)
    bind["phone"] = m
    inv = {b: np.linalg.inv(bind[b]) for b in BONES}
    rows = []
    for name, n, _ in (SIT if seated else STAND):
        for i in range(n + 1):
            t = i / n
            if i == n and LOOPS(name):
                t = 0.0
            g = sk.solve(MAKERS[name](sk, t))
            rows.append(np.concatenate([(g[b] @ inv[b])[:3] for b in BONES]))
    return np.array(rows, np.float32)


def table_of(clips):
    out, at = {}, 0
    for name, n, secs in clips:
        out[name] = [at, n, secs]
        at += n + 1
    return out
