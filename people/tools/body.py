"""Bodies and clothes, modelled in a given pose, with their colours.

Each part of a person is a Part: a closed surface with its own colours. Clothes
are the shape of the body plus some room, plus folds where cloth gathers.
"""
import numpy as np
from dataclasses import dataclass, field as dc_field
from typing import Callable
from field import F, v, length, smin, smax, step, mix, bump, ball, cone, box, path, noise, ridges, table, rot, along
from skeleton import Skeleton, standing, sitting, apply, unit

CLOTH, SKIN, HAIR, SHINY = 0.0, 0.35, 0.65, 1.0


@dataclass
class Part:
    name: str
    shape: Callable            # field for the mesh
    fine: Callable             # field with the small detail, for the normal map
    colour: Callable
    low: np.ndarray
    high: np.ndarray
    cell: float
    triangles: int             # at full detail
    bones: list
    kind: float = CLOTH
    tint: int = 0              # 0 fixed colours, 1 first colour, 2 second colour
    soft: float = .018         # how far bending spreads
    texels: float = 1.0        # share of texture compared with its size
    keep: Callable = None      # drops hidden triangles


def inv(m):
    r = np.eye(4)
    a = np.linalg.inv(m[:3, :3])
    r[:3, :3] = a
    r[:3, 3] = -a @ m[:3, 3]
    return r


def into(m, p):
    i = inv(m)
    return (p @ i[:3, :3].T + i[:3, 3]).astype(F)


# half width, front, back at heights as shares of body height
MAN = np.array([[.455, .058, .050, .060], [.480, .088, .057, .066], [.520, .0975, .060, .070], [.560, .0935, .060, .064], [.605, .0850, .060, .054],
                [.660, .0865, .063, .055], [.720, .0920, .067, .062], [.765, .0940, .066, .064], [.795, .088, .054, .060], [.820, .066, .042, .052],
                [.842, .044, .035, .043], [.870, .036, .033, .038]])
WOMAN = np.array([[.455, .058, .050, .064], [.480, .094, .059, .074], [.520, .1030, .062, .078], [.560, .0940, .061, .066], [.610, .0780, .057, .052],
                  [.660, .0800, .060, .051], [.710, .0840, .070, .056], [.735, .0855, .076, .058], [.770, .0840, .064, .059], [.795, .078, .050, .056], [.820, .058, .038, .048],
                  [.842, .039, .031, .039], [.870, .032, .030, .034]])


class Body:
    """Shape of one person in one pose."""

    def __init__(self, sk: Skeleton, seated=False, girth=1.0, belly=0.0, bust=1.0, seed=0):
        self.sk, self.seated, self.girth, self.belly, self.bust, self.seed = sk, seated, girth, belly, bust, seed
        self.pose = sitting(sk) if seated else standing(sk)
        self.g = sk.solve(self.pose)
        self.seat = .418
        t = (WOMAN if sk.woman else MAN).copy()
        t[:, 1:] *= girth * sk.h
        t[:, 0] *= sk.h
        t[:, 2] += belly * .055 * np.exp(-((t[:, 0] / sk.h - .60) / .055) ** 2) * sk.h
        t[:, 1] += belly * .018 * np.exp(-((t[:, 0] / sk.h - .59) / .06) ** 2) * sk.h
        if sk.woman:
            t[:, 2] += (bust - 1) * .02 * np.exp(-((t[:, 0] / sk.h - .735) / .03) ** 2) * sk.h
        self.tab = t
        self.off = np.array([0, 0, .010])

    # --- Frames ---

    def torso_space(self, p):
        """Points as if the body stood upright."""
        q = into(self.g["pelvis"], p) + self.sk.pelvis.astype(F)
        return q

    def loft(self, p, ease=0.0, q=None, tab=None, power=2.35):
        """Trunk without arms: rounded sections up the body."""
        q = self.torso_space(p) if q is None else q
        t = self.tab if tab is None else tab
        y = q[:, 1]
        z = q[:, 2] - .010
        w = table(y, t[:, 0], t[:, 1]) + ease
        f = table(y, t[:, 0], t[:, 2]) + ease
        b = table(y, t[:, 0], t[:, 3]) + ease
        d = np.where(z < 0, f, b)
        x = np.abs(q[:, 0])
        k = (np.power(x / w, power) + np.power(np.abs(z) / d, power)) ** (1 / power)
        r = length(np.stack([x, z], -1))
        e = r * (1 - 1 / np.maximum(k, 1e-3))
        e = np.where(k < .3, -.7 * np.minimum(w, d), e)
        e = np.maximum(e * .93, y - t[-1, 0])
        return np.maximum(e, t[0, 0] - y)

    def shoulders(self, p, ease):
        d = None
        for n, s in (("l", -1), ("r", 1)):
            a, b = self.g["clav_" + n][:3, 3], self.g["upper_" + n][:3, 3]
            r = .039 * self.sk.h / 1.66 * self.girth ** .5
            e = cone(p, mix(a, b, .1) + v(0, -.022, .010), b + v(-s * .014, -.019, .002), .038 + ease, r + ease)
            # Slope from the neck to the shoulder.
            top = apply(self.g["chest"], (self.sk.neck - self.sk.chest) + np.array([s * .024, .004, .012]))
            e = smin(e, cone(p, top, b + v(-s * .015, .004, .004), .030 + ease * .8, .036 * self.sk.h / 1.66 + ease), .03)
            d = e if d is None else np.minimum(d, e)
        return d

    def limb(self, p, n, kind):
        """Share along the limb (0 to 2, joint at 1), distance to its line and the angle round it."""
        names = ("upper_", "fore_", "hand_") if kind == "arm" else ("thigh_", "shin_", "foot_")
        a, b, c = (self.g[k + n][:3, 3] for k in names)
        t0, d0 = along(p, a, b)
        t1, d1 = along(p, b, b + (c - b) * 1.3)  # a little past the wrist or the ankle
        t1 = t1 * 1.3
        first = d0 < d1
        t = np.where(first, t0, 1 + t1)
        d = np.where(first, d0, d1)
        m0, m1 = self.g[names[0] + n], self.g[names[1] + n]
        w = step(-.012, .012, d1 - d0)
        q0, q1 = into(m0, p), into(m1, p)
        ang = np.arctan2(mix(q1[:, 0], q0[:, 0], w), mix(q1[:, 2], q0[:, 2], w))
        # Smooth distance across the joint.
        return t, smin(d0, d1, .02), ang

    def tube(self, p, n, kind, radii, front=1.0):
        """Limb with radii given at shares along it, and coordinates for folds and patterns."""
        t, d, ang = self.limb(p, n, kind)
        xs, ys = zip(*radii)
        r = table(t, np.array(xs), np.array(ys))
        lens = (self.sk.upper, self.sk.fore) if kind == "arm" else (self.sk.thigh, self.sk.shin)
        s = np.where(t < 1, t * lens[0], lens[0] + (t - 1) * lens[1])
        c = np.stack([ang * np.maximum(r, .03), s], -1)
        return d - r, t, s, c, ang

    def cut(self, p, n, kind, at):
        """Distance past a cut across the limb at share `at`, in metres. Positive beyond it."""
        names = ("upper_", "fore_", "hand_") if kind == "arm" else ("thigh_", "shin_", "foot_")
        i = 0 if at <= 1 else 1
        a, b = self.g[names[i] + n][:3, 3], self.g[names[i + 1] + n][:3, 3]
        o = mix(a, b, at - i)
        return ((p - o) @ unit(b - a)).astype(F)


def hollow(d, past, wall=.005, deep=.035):
    """Cuts a solid at `past` = 0 and opens it like a sleeve."""
    d = smax(d, past, .004)
    return np.maximum(d, -np.maximum(d + wall, -(past + deep)))


# --- Folds, all in metres ---

def crumple(c, size, seed):
    """Irregular folds in cloth coordinates (across, along)."""
    p3 = np.stack([c[:, 0], c[:, 1], np.zeros(len(c), F)], -1).astype(F)
    warp = noise(p3, .11, seed + 1) * .018
    p3[:, 1] += warp
    return ridges(p3, (size[0], size[1], 1.0), seed) - .35


def limb_folds(c, s, joint, wide, amp, seed, angle):
    """Folds that gather at a joint, deeper on the inside of the bend."""
    k = np.exp(-((s - joint) / wide) ** 2)
    diag = np.stack([c[:, 0] * .8 + (s - joint) * .35, (s - joint) + c[:, 0] * .45], -1)
    return amp * k * crumple(diag, (.075, .026), seed) * (1 + .5 * np.cos(angle))


# --- Clothes ---

def weave(p, seed=0):
    return .00016 * noise(p, .0016, seed)


class Wardrobe:
    """Makes the parts of one dressed person."""

    def __init__(self, body: Body, head, look):
        self.b, self.head, self.look = body, head, look
        self.sk = body.sk
        self.parts = []

    trouser_top = 9.0
    trouser_top_front = 9.0

    def lim(self, *names, grow=.12):
        pts = np.array([self.b.g[n][:3, 3] for n in names])
        return pts.min(0) - grow, pts.max(0) + grow

    # Skin

    def add_head(self):
        b, h = self.b, self.head
        m = b.g["head"].copy()
        # Head space: centimetres, +Z out of the face.
        s = self.sk.head_scale
        off = self.sk.eyes - self.sk.skull
        base = np.eye(4)
        base[:3, :3] = np.diag([s, s, -s])
        base[:3, 3] = off
        self.head_m = m @ base
        to = lambda p: into(self.head_m, p)
        centre = apply(self.head_m, [0, 0, 0])
        neck = apply(b.g["neck"], [0, -.05, 0])
        cut = lambda p, d: np.maximum(d, neck[1] - p[:, 1])
        lo = np.array([centre[0] - .11, neck[1] - .01, centre[2] - .15])
        hi = np.array([centre[0] + .11, centre[1] + .135, centre[2] + .15])
        cover = self.look.get("cover")  # a scarf hides the hair and the ears
        def shown(p, cover=cover):
            q = to(p)
            if cover:
                return (q[:, 2] > -1.0) & (q[:, 1] > -14) & (np.abs(q[:, 0]) < 7.6)
            # Skin under the hair is never seen.
            deep = h.hair != "none"
            return ~(deep & (h.hairline(np.abs(q) * v(1, 0, 0) + q * v(0, 1, 1)) > 2.6) & (np.abs(q[:, 0]) < 7.4)) if h.hair != "thin" else np.ones(len(p), bool)
        self.parts.append(Part("face", lambda p: cut(p, h.skin_field(to(p)) * s), lambda p: h.skin_field(to(p), True) * s,
                               lambda p: h.skin_colour(to(p)), lo, hi, .0019, 4600, ["head", "neck", "chest"], SKIN, 0, .012, 2.6, shown))
        self.parts.append(Part("eyes", lambda p: h.eye_field(to(p)) * s, lambda p: h.eye_field(to(p)) * s, lambda p: h.eye_colour(to(p)),
                               centre - v(.055, .016, .085), centre + v(.055, .016, -.03), .0014, 260, ["head"], SHINY, 0, .01, 3.4,
                               lambda p: to(p)[:, 2] > 5.9))
        if h.hair != "none" and not cover:
            deep = .48 if h.hair in ("braid", "tail") else .10
            self.parts.append(Part("hair", lambda p: h.hair_field(to(p)) * s, lambda p: h.hair_field(to(p), True) * s, lambda p: h.hair_colour(to(p)),
                                   centre - v(.12, deep, .13), centre + v(.12, .145, .18), .0026, 2000, ["head"] if deep < .2 else ["head", "neck", "chest", "spine"], HAIR, 0, .03, 1.4,
                                   lambda p: h.skin_field(to(p)) > -.45))
        if h.beard_long > 0 or h.moustache > 0:
            self.parts.append(Part("beard", lambda p: h.beard_field(to(p)) * s, lambda p: h.beard_field(to(p), True) * s, lambda p: h.beard_colour(to(p)),
                                   centre - v(.09, .175, .13), centre + v(.09, .0, .03), .0021, 1100, ["head"], HAIR, 0, .01, 1.6,
                                   lambda p: h.skin_field(to(p)) > .02))
        if self.look.get("glasses"):
            self._glasses(to, centre, s)

    def _glasses(self, to, centre, s):
        def f(p):
            q = to(p)
            x = np.abs(q[:, 0])
            r = np.stack([x - 3.15, (q[:, 1] + .15) * 1.22, np.zeros(len(q), F)], -1)
            sq = (np.abs(r[:, 0]) ** 3 + np.abs(r[:, 1]) ** 3) ** (1 / 3) - 2.25
            face = q[:, 2] - (9.05 - .055 * x ** 2)
            d = np.sqrt(sq ** 2 + face ** 2) - .15
            d = np.minimum(d, cone(np.stack([x, q[:, 1], q[:, 2]], -1), (0, .75, 9.25), (1.1, .55, 9.0), .13, .13))
            d = np.minimum(d, path(np.stack([x, q[:, 1], q[:, 2]], -1), [v(5.3, .3, 7.5), v(7.35, .4, 5.4), v(7.75, .35, -1.2), v(7.5, -1.2, -3.0)], [.16, .14, .13, .13]))
            return d * s
        self.parts.append(Part("glasses", f, f, lambda p: np.full((len(p), 3), .012, F), centre - v(.09, .03, .11), centre + v(.09, .03, .04), .0011, 700,
                               ["head"], SHINY, 0, .01, .5))

    def add_hands(self, bare=.30):
        """Hands and the part of the arm that short sleeves show."""
        b, sk = self.b, self.sk
        for n, s in (("l", -1), ("r", 1)):
            m = b.g["hand_" + n]
            hs = sk.hand_scale
            slim = .90 if sk.woman else 1.0
            tone = np.array(self.head.skin, F)
            def hand_d(p, fine=False, m=m):
                q = into(m, p) / hs
                return hand_shape(q, slim, b.seated, fine) * hs
            def shape(p, fine=False, n=n, hand_d=hand_d):
                d, t, _, c, _ = b.tube(p, n, "arm", self.arm_radii())
                d = smin(d, hand_d(p, fine), .018)
                d = np.maximum(d, -b.cut(p, n, "arm", bare))
                return d
            def colour(p, m=m, tone=tone):
                q = into(m, p) / hs
                return hand_colour(q, tone, slim, b.seated)
            lo, hi = self.lim("hand_" + n, "fingers_" + n, "fore_" + n, "upper_" + n, grow=.12)
            tip = apply(m, [19 * hs, 0, 0])
            lo, hi = np.minimum(lo, tip - .05), np.maximum(hi, tip + .05)
            self.parts.append(Part("hand_" + n, shape, lambda p, f=shape: f(p, True), colour, lo, hi, .0025, 1500 if bare < 1.2 else 1250,
                                   ["upper_" + n, "fore_" + n, "hand_" + n, "fingers_" + n], SKIN, 0, .012, 1.5))

    def arm_radii(self, k=1.0):
        g = self.b.girth ** .7 * self.sk.h / 1.66 * k * (.88 if self.sk.woman else 1.0)
        return [(0, .046 * g), (.45, .043 * g), (.95, .037 * g), (1.0, .037 * g), (1.25, .039 * g), (1.7, .029 * g), (2.0, .0255 * g)]

    def add_shoes(self, kind="shoe", tone=(.03, .022, .018)):
        sk = self.sk
        k = sk.h / 1.66 * (1.0 if not sk.woman else .97)
        def one(n, s):
            m = self.b.g["foot_" + n]
            base = -sk.ankle_y
            def q_of(p, m=m, s=s):
                q = into(m, p)
                q[:, 1] -= base
                q[:, 0] *= s
                return q / k
            def sole_line(q):
                """Half width and middle of the sole at z."""
                t = np.clip((.065 - q[:, 2]) / .262, 0, 1)
                w = table(t, np.array([0, .08, .25, .45, .68, .85, 1.0]), np.array([.018, .031, .034, .036, .046, .040, .010]))
                mid = -.006 * bump(t, .45, .2) * 1.0 - .004 * t
                return t, w, mid
            def shape(p, fine=False, kind=kind):
                q = q_of(p)
                t, w, mid = sole_line(q)
                x = np.abs(q[:, 0] - mid)
                plan = np.maximum(x - w, np.maximum(-.197 - q[:, 2], q[:, 2] - .065)) * .9
                sole = np.maximum(plan, np.maximum(-q[:, 1] + .001, q[:, 1] - .019))
                top = table(t, np.array([0, .2, .42, .62, .8, 1.0]), np.array([.078, .086, .082, .058, .043, .026]))
                e = (np.abs(x / (w * .97)) ** 2.4 + np.abs((q[:, 1] - .010) / np.maximum(top - .010, .01)) ** 2.4) ** (1 / 2.4)
                up = (e - 1) * np.minimum(w, .035) * .8
                up = np.maximum(np.maximum(up, np.maximum(-.194 - q[:, 2], q[:, 2] - .062)), .008 - q[:, 1])
                if kind == "sandal":
                    foot = smin(up + .004, cone(q, (0, .07, .010), (0, .15, .004), .032, .034), .02)
                    # Toes.
                    for i in range(4):
                        tx = -.020 + i * .0135
                        foot = foot + .0022 * np.exp(-((q[:, 0] + tx - .006) / .0022) ** 2) * step(-.135, -.160, q[:, 2]) * (q[:, 1] > .018)
                    strap = np.abs(up) - .003
                    s1 = np.maximum(strap, np.abs(q[:, 2] + .085 + (q[:, 0]) * .25) - .017)
                    s2 = np.maximum(strap, np.abs(q[:, 2] - .035) - .008)
                    d = np.minimum(np.minimum(foot, sole), np.minimum(s1, s2))
                else:
                    leg = cone(q, (0, .07, .010), (0, .15, .004), .035, .036)
                    d = smin(up, leg, .015)
                    lip = np.abs(q[:, 1] - (.072 + .02 * step(-.02, .06, q[:, 2])))
                    d = d - .0022 * np.exp(-(lip / .004) ** 2)
                    if kind == "sneaker":
                        d = d - .003 * step(.03, .026, q[:, 1])
                        lace = np.sin((q[:, 2]) * 420) * step(.018, .010, x) * step(-.02, -.04, q[:, 2]) * step(-.12, -.10, q[:, 2]) * (q[:, 1] > .03)
                        d = d - .0016 * lace
                    elif fine:
                        cap = np.abs(q[:, 2] + .128 + .5 * x ** 2 * 8)
                        d = d + .0006 * np.exp(-(cap / .0015) ** 2)
                    d = smin(d, sole - (.002 if kind == "sneaker" else .0005), .003)
                return d * k
            def colour(p, tone=np.array(tone, F), kind=kind):
                q = q_of(p)
                t, w, mid = sole_line(q)
                c = np.broadcast_to(tone, (len(p), 3)).copy()
                sole = step(.021, .018, q[:, 1])
                c = mix(c, np.array([.55, .54, .50]) if kind == "sneaker" else np.array([.012, .011, .010]), sole[:, None])
                if kind == "sandal":
                    d = shape(p)
                    q2 = np.abs(q[:, 2] + .085 + q[:, 0] * .25) < .0175
                    q3 = np.abs(q[:, 2] - .035) < .0085
                    bare = ~(q2 | q3) & (q[:, 1] > .021)
                    c[bare] = np.array(self.head.skin, F) * .92
                elif kind == "sneaker":
                    lace = (np.abs(q[:, 0] - mid) < .016) & (q[:, 2] < -.02) & (q[:, 2] > -.115) & (q[:, 1] > .03)
                    c[lace] = .5
                else:
                    sock = step(.082, .087, q[:, 1] - .02 * step(-.02, .06, q[:, 2]))
                    c = mix(c, np.array([.02, .02, .025]), sock[:, None])
                return c * (1 + .12 * noise(p, .02, 5))[:, None]
            lo, hi = m[:3, 3] - v(.075, .10, .22), m[:3, 3] + v(.075, .10, .10)
            self.parts.append(Part("shoe_" + n, shape, lambda p, f=shape: f(p, True), colour, lo, hi, .0030, 520, ["foot_" + n, "shin_" + n],
                                   SKIN if kind == "sandal" else SHINY * .8, 0, .01, .8))
        one("l", -1)
        one("r", 1)

    # Trousers

    def trousers(self, tone, cut="straight", waist=.600, tint=2, belt=True, hem=2.05, jeans=False, shown_from=None):
        b, sk = self.b, self.sk
        k = b.girth ** .7 * sk.h / 1.66 * (.97 if sk.woman else 1.0)
        rad = {"straight": [(0, .090), (.5, .077), (1, .063), (1.4, .061), (2, .061)],
               "slim": [(0, .090), (.5, .073), (1, .057), (1.35, .057), (2, .046)],
               "loose": [(0, .100), (.5, .096), (1, .090), (1.5, .090), (2, .086)],
               "churidar": [(0, .098), (.5, .090), (1, .066), (1.35, .056), (2, .040)],
               "salwar": [(0, .105), (.5, .110), (1, .104), (1.5, .098), (1.85, .072), (2, .052)]}[cut]
        rad = [(x, r * k * (.88 if b.seated and cut in ('salwar', 'loose') else 1)) for x, r in rad]
        b.thigh_r = max(r for _, r in rad[:3])
        if shown_from is None:
            # Not under a shirt that hangs over them: a walking leg would come through it.
            def shown_from(p):
                q = b.torso_space(p)
                side = np.abs(q[:, 0]) > .080 * sk.h  # seen through the slits
                return q[:, 1] < np.where(side, self.trouser_top, self.trouser_top_front)
        top = waist * sk.h
        amp = {"straight": .0045, "slim": .0050, "loose": .010, "churidar": .004, "salwar": .013}[cut]
        def shape(p, fine=False):
            q = b.torso_space(p)
            d = None
            for n, s in (("l", -1), ("r", 1)):
                e, t, along_s, c, ang = b.tube(p, n, "leg", rad)
                j = sk.thigh
                e -= limb_folds(c, along_s, j, .07, amp * 1.5, b.seed + 3 + s, ang + np.pi)
                e -= limb_folds(c, along_s, j + sk.shin * .93, .07 if cut != "salwar" else .12, amp * 2.0, b.seed + 7 + s, ang)
                e -= limb_folds(c, along_s, .05, .10, amp * 1.4, b.seed + 11 + s, ang)
                e -= amp * .8 * crumple(c, (.05, .20), b.seed + 15 + s)
                if cut == "straight":  # ironed crease down the front
                    a = np.abs(np.arctan2(np.sin(ang), np.cos(ang)))
                    front = np.where(b.seated, a, a)
                    e -= .0055 * np.exp(-((np.pi - front) / .10) ** 2) * step(.1, .4, t)
                e = hollow(e, b.cut(p, n, "leg", hem), .005, .03)
                d = e if d is None else smin(d, e, .018)
            seat = b.loft(p, .010 * k, q)
            seat = np.maximum(seat, q[:, 1] - top - .01)
            for s in (-1, 1):
                hipball = ball(q, (s * .045 * sk.h, .510 * sk.h, .034 * sk.h), (.055 * sk.h * k ** .5, .060 * sk.h, .050 * sk.h))
                seat = smin(seat, hipball, .04)
            d = smin(d, seat, .035)
            if b.seated:
                d = smax(d, b.seat - .012 - p[:, 1] - (p[:, 2] < -sk.thigh + .14) * 9, .02)
                x = np.abs(p[:, 0])
                lapf = np.exp(-((q[:, 1] - .535 * sk.h) / .025) ** 2) * (q[:, 2] < 0)
                d = d - .008 * lapf * (crumple(np.stack([p[:, 1] * 1.0, p[:, 0]], -1), (.02, .1), b.seed + 19) + .3)
            else:
                # Wide legs touch, but stay two legs.
                d = np.maximum(d, np.minimum(.004 - np.abs(q[:, 0]), .445 * sk.h - q[:, 1]))
                # Creases that fan out from the crotch.
                fan = np.arctan2(q[:, 0], q[:, 1] - .46 * sk.h)
                near = np.exp(-(((q[:, 1] - .50 * sk.h) / .05) ** 2 + (q[:, 0] / .09) ** 2)) * (q[:, 2] < .02)
                d = d - .0045 * near * noise(np.stack([fan * 6, q[:, 1] * 3, np.abs(q[:, 0]) * 0], -1), .8, b.seed + 21)
            if fine:
                d = d + weave(p) * (2.2 if jeans else 1.0) + self._trouser_seams(p, q, top, rad, jeans)
            return d
        def colour(p, tone=np.array(tone, F)):
            q = b.torso_space(p)
            c = np.broadcast_to(tone, (len(p), 3)) * (1 + .10 * noise(p, .05, 3) + .10 * noise(p, .0022, 4))[:, None]
            if jeans:
                for n in "lr":
                    t, d, ang = b.limb(p, n, "leg")
                    fr = np.cos(ang + np.pi) * .5 + .5
                    worn = np.exp(-((t - .55) / .45) ** 2) * fr ** 2 * step(.13, .08, d)
                    c = c * (1 + .75 * worn[:, None] * np.array([1.0, .9, .7]))
                c = c * (1 + .18 * noise(p * v(1, .2, 1), .0025, 8))[:, None]
            if belt:
                band = step(.004, .001, np.abs(q[:, 1] - top + .012) - .016)
                c = mix(c, np.array([.022, .015, .011]), band[:, None])
                buckle = band * step(.021, .019, np.abs(q[:, 0])) * (q[:, 2] < 0)
                c = mix(c, np.array([.45, .42, .36]), buckle[:, None])
            return np.clip(c, .003, 1)
        lo, hi = self.lim("thigh_l", "thigh_r", "shin_l", "shin_r", "foot_l", "foot_r", "pelvis", grow=.17)
        lo[1] = .02
        self.parts.append(Part("trousers", shape, lambda p: shape(p, True), colour, lo, hi, .0036, 2100,
                               ["pelvis", "thigh_l", "shin_l", "thigh_r", "shin_r"], CLOTH, tint, .030, .75, shown_from))

    def _trouser_seams(self, p, q, top, rad, jeans):
        d = np.zeros(len(p), F)
        # Belt, fly and slanted pockets.
        d -= .0022 * step(.003, .0, np.abs(q[:, 1] - top + .012) - .015)
        front = q[:, 2] < 0
        x = np.abs(q[:, 0])
        line = np.abs(x - .055 * self.sk.h / 1.0 - (top - .035 - q[:, 1]) * .32)
        d += .0015 * np.exp(-(line / .0016) ** 2) * front * step(top - .17, top - .16, q[:, 1]) * step(top - .03, top - .035, q[:, 1])
        fly = np.abs(q[:, 0] - .004)
        d += .0010 * np.exp(-(fly / .0016) ** 2) * front * step(top - .20, top - .18, q[:, 1]) * step(top - .025, top - .03, q[:, 1])
        return d

    # Shirts, panjabi, kameez, abaya: one builder

    def coat(self, name, tone, hem, ease=.014, flare=0.0, sleeve=1.97, sleeve_wide=0.0, neck="collar", tint=1, pattern=None,
             tucked=None, slit=0.0, placket=True, amp=1.0, pocket=False, triangles=3200, buttons=(.75, .74, .70), trim=None, cuffs=True, extra=None):
        """hem is the height of the lower edge as a share of body height."""
        b, sk, h = self.b, self.sk, self.sk.h
        g = b.girth ** .7 * h / 1.66 * (.90 if sk.woman else 1.0)
        rad = [(0, .047 * g), (.35, .054 * g), (.95, .049 * g + sleeve_wide * .4), (1.05, .049 * g + sleeve_wide * .5), (1.5, .043 * g + sleeve_wide * .8), (2.0, .034 * g + sleeve_wide)]
        if sleeve < 1:
            rad = [(0, .051 * g), (.4, .060 * g), (.8, .057 * g + sleeve_wide), (1.2, .055 * g + sleeve_wide)]
        long = hem < .50
        if not tucked and not b.seated:
            self.trouser_top = (max(hem, slit) + .015) * h
            self.trouser_top_front = (hem + .030) * h
        tab = b.tab.copy()
        if long:
            low = np.array([[hem * h - .02, (.112 + flare) * h * g ** .5, (.074 + flare * .7) * h, (.080 + flare * .8) * h],
                            [.47 * h, (.1085 + flare * .3) * h * g ** .5, .070 * h + b.belly * .01, (.082 + flare * .25) * h]])
            tab = np.concatenate([low, tab[tab[:, 0] > .51 * h]])
        else:
            tab[tab[:, 0] < .60 * h, 1:] *= 1.0
        hem_y = tucked * h - .025 if tucked else hem * h
        waist_h = .605 * h
        def drop_folds(q):
            """Folds that hang down from the chest and the hips."""
            ang = np.arctan2(q[:, 0], -q[:, 2])
            c = np.stack([ang * .15, q[:, 1]], -1)
            grow = .30 + .70 * step(.70 * h, .45 * h, q[:, 1])
            e = .0052 * amp * grow * crumple(c, (.055, .42), b.seed + 31)
            if long:
                w = noise(np.stack([ang * 1.2, q[:, 1] * .7, ang * 0], -1).astype(F), 1.0, b.seed + 33)
                e += (.007 + flare * .22) * amp * step(.56 * h, .36 * h, q[:, 1]) * np.sin(ang * 9 + w * 2.6)
            # Pulls from the armpits towards the middle.
            x = np.abs(q[:, 0])
            u = (q[:, 1] - .775 * h) + (.10 * h - x) * .55
            pull = np.stack([u, x], -1)
            near = np.exp(-(((x - .085 * h) / .045) ** 2 + ((q[:, 1] - .755 * h) / .055) ** 2))
            e += .0052 * amp * near * crumple(pull, (.021, .13), b.seed + 35)
            # Soft roll at the waist.
            roll = np.stack([(q[:, 1] - waist_h) + .02 * np.sin(ang * 2 + b.seed), ang * .15], -1)
            e += .0045 * amp * np.exp(-((q[:, 1] - waist_h) / .05) ** 2) * crumple(roll, (.024, .10), b.seed + 37)
            return e
        def shape(p, fine=False):
            q = b.torso_space(p)
            trunk = b.loft(p, ease, q, tab)
            if tucked:  # blouses a little over the belt
                trunk = trunk - .010 * np.exp(-((q[:, 1] - (tucked * h + .035)) / .030) ** 2)
            if sk.woman:
                for s in (-1, 1):
                    trunk = smin(trunk, ball(q, (s * .043 * h, .738 * h, -.040 * h), .043 * h * b.bust ** .5 + ease * .6), .045)
            trunk = trunk - drop_folds(q)
            if long and b.seated:
                trunk = np.maximum(trunk, .505 * h - q[:, 1])
                trunk = smin(trunk, self._lap(p, hem, flare, amp, slit > 0), .035)
            else:
                cut = hem_y - q[:, 1]
                if not tucked and not long:
                    cut = cut + .02 * np.cos(np.arctan2(q[:, 0], -q[:, 2]) * 2)
                trunk = hollow(trunk, cut, .005, .05) if not tucked else np.maximum(trunk, cut)
            d = smin(trunk, b.shoulders(p, .010 + ease * .4), .035)
            for n, s in (("l", -1), ("r", 1)):
                e, t, along_s, c, ang = b.tube(p, n, "arm", rad)
                e -= limb_folds(c, along_s, sk.upper, .055, .0062 * amp, b.seed + 41 + s, ang)
                e -= limb_folds(c, along_s, .05, .06, .0045 * amp, b.seed + 45 + s, ang)
                if sleeve > 1:
                    e -= limb_folds(c, along_s, sk.upper + sk.fore * .82, .045, .0050 * amp, b.seed + 47 + s, ang)
                e -= .0035 * amp * crumple(c, (.045, .16), b.seed + 49 + s)
                past = b.cut(p, n, "arm", sleeve)
                if fine and cuffs:
                    e -= .0013 * step(-.056, -.054, past) if sleeve > 1 else .0010 * step(-.024, -.022, past)
                e = hollow(e, past, .005, .03)
                d = smin(d, e, .028)
            if neck == "stand":
                y = q[:, 1] - self._collar_line(q)
                ring = b.loft(p, .010, q)
                band = np.maximum(np.abs(ring) - .0036, np.maximum(-y - .012, y - .030))
                d = smin(self._neck_hole(q, d, y - .006, ring), band, .008)
            elif neck == "collar":
                d = self._collar(p, q, d)
            else:
                d = np.maximum(d, self._scoop(p, q, neck))
            if b.seated:
                d = smax(d, b.seat - .012 - p[:, 1] - (p[:, 2] < -sk.thigh + .14) * 9, .02)
            if extra is not None:
                d = extra(p, q, d)
            if fine:
                d = d + weave(p) + self._shirt_seams(q, hem_y, placket, pocket, slit, long)
            return d
        def colour(p, tone=np.array(tone, F)):
            q = b.torso_space(p)
            uv = self.cloth_uv(p, q)
            c = np.broadcast_to(tone, (len(p), 3)).copy()
            if pattern is not None:
                c = pattern(uv, c, q, p)
            c = c * (1 + .05 * noise(p, .06, 3) + .07 * noise(p, .0022, 4))[:, None]
            if trim is not None:
                if long and not b.seated:
                    e = step(.034, .030, q[:, 1] - hem_y)
                elif long:
                    e = step(.034, .030, p[:, 1] - self._lap_hem(hem)) * (p[:, 2] < -.2)
                else:
                    e = np.zeros(len(p), F)
                for n in "lr":
                    if sleeve > 0:
                        e = np.maximum(e, step(-.034, -.030, b.cut(p, n, "arm", sleeve)) * step(.09, .08, b.limb(p, n, "arm")[1]))
                c = mix(c, np.array(trim, F) * (1 + .35 * np.sign(np.sin(uv[:, 0] * 420) * np.sin((uv[:, 1]) * 420)))[:, None], e[:, None])
            if placket:
                c = self._buttons(q, c, np.array(buttons, F), hem_y, long)
            return np.clip(c, .003, 1)
        lo, hi = self.lim("clav_l", "upper_l", "fore_l", "hand_l", "clav_r", "upper_r", "fore_r", "hand_r", "chest", "pelvis", grow=.17)
        if long:
            if b.seated:
                l2, h2 = self.lim("shin_l", "shin_r", "foot_l", "foot_r", grow=.15)
                lo, hi = np.minimum(lo, l2), np.maximum(hi, h2)
                lo[1] = max(self._lap_hem(hem) - .03, .02)
            else:
                lo[1] = hem * h - .03
                lo[0] -= flare * .3; hi[0] += flare * .3
                lo[2] -= .05 + flare * .4; hi[2] += .05 + flare * .4
        else:
            lo[1] = min(hem_y - .06, b.g["hand_l"][1, 3] - .06) if not b.seated else lo[1]
        hi[1] = b.g["neck"][1, 3] + .09
        bones = ["pelvis", "spine", "chest", "clav_l", "clav_r", "upper_l", "upper_r", "fore_l", "fore_r"]
        if long:
            bones += ["thigh_l", "thigh_r"] + (["shin_l", "shin_r"] if hem < .33 else [])
        self.parts.append(Part(name, shape, lambda p: shape(p, True), colour, lo, hi, .0036, triangles, bones, CLOTH, tint, .026, .75))
        self.coat_shape = shape

    def _lap_hem(self, hem):
        """Height at which a long garment ends when its wearer sits."""
        over = (.520 - hem) * self.sk.h  # length below the hips
        return max(self.b.seat + .13 - max(over - self.sk.thigh * .93, .03), .07)

    def _lap(self, p, hem, flare, amp, open_sides):
        """Skirt of a long garment over the thighs of a sitting person."""
        b, sk = self.b, self.sk
        d = None
        for n in "lr":
            a, k = b.g["thigh_" + n][:3, 3], b.g["shin_" + n][:3, 3]
            e = cone(p, a, k + v(0, .004, -.012), max(.090, getattr(b, 'thigh_r', 0) + .012), max(.069, getattr(b, 'thigh_r', 0) * .88 + .006))
            d = e if d is None else smin(d, e, .06)
        kl, kr = b.g["shin_l"][:3, 3], b.g["shin_r"][:3, 3]
        mid = (kl + kr) / 2
        half = abs(kr[0] - kl[0]) / 2
        over = (.520 - hem) * sk.h
        reach = min(1.0, over / (sk.thigh * 1.0))
        # Cloth bridges the gap between the thighs.
        web = box(p, (0, b.seat + .075, mid[2] * .5), (half, .040, abs(mid[2]) * .5), .035)
        d = smin(d, web, .05)
        d = np.maximum(d, (mid[2] * reach - .045) - p[:, 2])
        x = p[:, 0]
        folds = .0075 * amp * (crumple(np.stack([x + .1 * p[:, 2], p[:, 2]], -1), (.040, .30), b.seed + 61)) \
            + .004 * amp * crumple(np.stack([p[:, 2], x], -1), (.05, .12), b.seed + 63) * step(-.05, -.25, p[:, 2])
        d = d - folds * step(b.seat, b.seat + .06, p[:, 1])
        if reach >= 1.0:
            foot = self._lap_hem(hem)
            y = p[:, 1]
            low = np.clip((mid[1] - y) / .35, 0, 1)
            front = mid[2] - .085 + .035 * low + .010 * np.sin(x * 75 + 1.5 * noise(np.stack([x, y * .4, x * 0], -1).astype(F), .10, b.seed + 65)) * (.35 + low) * amp
            deep = .15 if not open_sides else .07
            w = half + .078 + flare * .22 * low
            sheet = np.maximum(np.maximum(front - p[:, 2], p[:, 2] - front - deep), np.abs(x) - w)
            sheet = np.maximum(sheet, y - mid[1] - .02)
            sheet = smax(sheet, np.abs(x) - w + .02 * np.clip((p[:, 2] - front) / deep, 0, 1), .03)
            sheet = hollow(sheet, foot - y, .005, .04)
            d = smin(d, sheet, .045)
        return d

    def _collar_line(self, q):
        """Height of the base of the neck, lower at the front."""
        return .838 * self.sk.h - .022 * step(.03, -.07, q[:, 2] - .01)

    def _scoop(self, p, q, kind):
        h = self.sk.h
        wide = .062 if kind != "crew" else .056
        low = {"round": .052, "crew": .030, "wide": .072}[kind]
        y = q[:, 1] - (.846 * h - low * step(.045, -.06, q[:, 2]) - (.0 if kind != "wide" else .01))
        r = np.sqrt((q[:, 0] / (wide / .062)) ** 2 + ((q[:, 2] - .012) * 1.02) ** 2) - .067 * h / 1.6
        # Close to the neck at the sides and at the back, wider in front.
        r = mix(np.maximum(self.b.loft(p, .005, q), r), r, step(-.015, -.055, q[:, 2]))
        rr = .052 * h + .018 - np.sqrt(q[:, 0] ** 2 + (q[:, 2] - .015) ** 2)
        return np.maximum(-smax(-y, r, .012), np.minimum(y - .010, rr))

    def _neck_hole(self, q, d, y, ring):
        """Removes cloth above the base of the neck inside the collar, and what would climb over it."""
        r = np.sqrt(q[:, 0] ** 2 + (q[:, 2] - .015) ** 2) - .052 * self.sk.h
        d = np.maximum(d, np.minimum(y, -ring))
        return smax(d, np.minimum(y - .016, .016 - r), .006)

    def _collar(self, p, q, d):
        """Folded shirt collar with points, open at the top button."""
        h = self.sk.h
        line = self._collar_line(q)
        y = q[:, 1] - line
        x = np.abs(q[:, 0])
        ring = self.b.loft(p, .008, q)
        d = self._neck_hole(q, d, y - .004, ring)
        # Open V at the front.
        gap = np.maximum(-(x - np.clip(y + .012, 0, 1) * .55 - .002), q[:, 2] - .0)
        stand = np.maximum(np.maximum(np.abs(ring) - .0034, np.maximum(-y - .015, y - .034)), gap)
        # The fall lies over the stand and ends in two points.
        front = step(.0, -.055, q[:, 2])
        depth = .014 + .034 * front * step(.075, .030, x) * step(.0, .018, x)
        out = ring - .004 - .006 * np.clip((.036 - y) / .04, 0, 1.6)
        fall = np.maximum(np.maximum(np.abs(out) - .0036, np.maximum(y - .036, -y - depth)), gap)
        c = smin(stand, fall, .003)
        return smin(d, c, .004)

    def _shirt_seams(self, q, hem_y, placket, pocket, slit, long):
        h = self.sk.h
        d = np.zeros(len(q), F)
        front = q[:, 2] < 0
        x, y = q[:, 0], q[:, 1]
        if placket:
            low = hem_y if not long else .60 * h
            on = front * (y < .825 * h) * (y > low)
            d -= .0016 * step(.0175, .0155, np.abs(x)) * on
            d += .0008 * np.exp(-((np.abs(x) - .0125) / .0009) ** 2) * on
        if pocket:
            px, py = x + .048 * h, y - .735 * h
            e = np.maximum(np.abs(px) - .030 * h, np.abs(py) - .036 * h)
            d -= .0018 * step(.001, -.001, e) * front
            d += .0008 * np.exp(-((e + .003) / .0009) ** 2) * front
        # Yoke and shoulder seam, hem stitching.
        d += .0010 * np.exp(-((y - .795 * h) / .0012) ** 2) * (~front)
        d += .0009 * np.exp(-((y - hem_y - .016) / .0010) ** 2)
        if slit > 0 and long:
            side = np.abs(q[:, 2] - .01)
            d += .006 * np.exp(-(side / .006) ** 2) * step(.0, -.02, y - slit * h) * (np.abs(x) > .05)
        return d

    def _buttons(self, q, c, tone, hem_y, long):
        h = self.sk.h
        y0, gap = .812 * h, .088 if not long else .055
        k = np.round((y0 - q[:, 1]) / gap)
        ok = (k >= 0) & (k < (9 if not long else 4)) & (q[:, 2] < 0) & (y0 - k * gap > hem_y + .03)
        r = np.sqrt(q[:, 0] ** 2 + (q[:, 1] - (y0 - k * gap)) ** 2)
        m = step(.0062, .0050, r) * ok
        c = mix(c, tone, m[:, None])
        return c * (1 - .35 * np.exp(-((r - .0062) / .0012) ** 2) * ok)[:, None]

    def cloth_uv(self, p, q):
        """Cloth coordinates in metres for patterns: across, along."""
        b = self.b
        ang = np.arctan2(q[:, 0], -(q[:, 2] - .010))
        uv = np.stack([ang * .135, q[:, 1]], -1)
        best = b.loft(p, .0, q) + .02
        if b.seated:
            lap = (p[:, 1] < b.seat + .20) & (p[:, 2] < -.10)
            uv[lap] = np.stack([p[lap, 0], .5 + p[lap, 2] + p[lap, 1]], -1)
        for n in "lr":
            t, d, a = b.limb(p, n, "arm")
            s = np.where(t < 1, t * self.sk.upper, self.sk.upper + (t - 1) * self.sk.fore)
            on = d - .055 < best
            uv[on] = np.stack([a[on] * .05, s[on]], -1)
        return uv


# --- Draped cloth, bags and small things ---

class Extras(Wardrobe):

    def upper_surface(self, p, ease=.022, neck=False):
        """Distance to the clothed trunk with shoulders, on which drapes lie."""
        b = self.b
        q = b.torso_space(p)
        d = b.loft(p, ease, q)
        if not neck:
            d = smax(d, (q[:, 1] - self._collar_line(q) - ease * .4), .03)
        if self.sk.woman:
            h = self.sk.h
            for s in (-1, 1):
                d = smin(d, ball(q, (s * .043 * h, .738 * h, -.040 * h), .043 * h * b.bust ** .5 + ease * .6), .045)
        d = smin(d, b.shoulders(p, .004 + ease), .04)
        for n in "lr":  # over the upper arms too
            t, a, _ = b.limb(p, n, "arm")
            d = smin(d, a - (.046 * self.sk.h / 1.6 + ease) - (t > 1) * .03, .04)
        return d, q

    def drape_front(self, name, tone, tint=2, border=None, pattern=None, low=.735, wide=.050, ends=True):
        """Orna: a long scarf lying in a curve over the chest, its ends hanging down the back."""
        b, h = self.b, self.sk.h
        def curve(q):
            x = np.abs(q[:, 0])
            t = np.clip(x / (.090 * h), 0, 1.15)
            return (low + (.845 - low) * t ** 1.9) * h
        def shape(p, fine=False):
            d, q = self.upper_surface(p, .018)
            line = curve(q)
            across = q[:, 1] - line
            front = q[:, 2] < .02
            w = (wide - .012 * np.clip(np.abs(q[:, 0]) / (.09 * h), 0, 1)) * h / 1.55
            folds = .0050 * ridges(np.stack([q[:, 0] * .35, across * 1.0, q[:, 2] * 0], -1), (.09, .017, 1), b.seed + 71)
            lay = np.maximum(np.abs(d - .004) - .0045 - folds, np.abs(across) - w)
            lay = np.maximum(lay, q[:, 2] - .012)
            lay = np.maximum(lay, np.abs(q[:, 0]) - .095 * h)
            lay = smax(lay, np.minimum(q[:, 1] - .805 * h, .056 * h - np.abs(q[:, 0])), .006)
            out = lay
            if ends:
                # Over the shoulders and down the back.
                for s, end in ((-1, .56), (1, .50)):
                    x = q[:, 0] - s * (.076 * h + .012 * step(.8 * h, .6 * h, q[:, 1]))
                    f2 = .006 * ridges(np.stack([x, q[:, 1] * .16, q[:, 2] * 0], -1), (.016, .09, 1), b.seed + 73 + s)
                    back = np.maximum(np.abs(d - .004) - .0045 - f2, np.abs(x) - .040 * h / 1.55 * (1 - .15 * step(.8 * h, .84 * h, q[:, 1])))
                    back = np.maximum(np.maximum(back, -q[:, 2] - .0), end * h - q[:, 1])
                    back = smax(back, np.minimum(q[:, 1] - .805 * h, .056 * h - np.abs(q[:, 0])), .006)
                    if b.seated:
                        back = np.maximum(back, b.seat + .03 - p[:, 1])
                    out = smin(out, back, .012)
            return out + (weave(p, 5) if fine else 0)
        def colour(p, tone=np.array(tone, F)):
            q = b.torso_space(p)
            c = np.broadcast_to(tone, (len(p), 3)).copy()
            across = q[:, 1] - curve(q)
            uv = np.stack([q[:, 0], np.where(q[:, 2] < .012, across, q[:, 1])], -1)
            if pattern is not None:
                c = pattern(uv, c, q, p)
            if border is not None:
                w = wide * h / 1.55
                e = step(w - .016, w - .012, np.abs(across)) * (q[:, 2] < .01)
                c = mix(c, np.array(border, F), e[:, None])
            return np.clip(c * (1 + .06 * noise(p, .003, 4))[:, None], .003, 1)
        lo, hi = self.lim("clav_l", "upper_l", "clav_r", "upper_r", "chest", "spine", grow=.16)
        lo[1] = min(lo[1], b.g["pelvis"][1, 3] - .10)
        self.parts.append(Part(name, shape, lambda p: shape(p, True), colour, lo, hi, .0030, 1900,
                               ["chest", "spine", "pelvis", "clav_l", "clav_r", "upper_l", "upper_r"], CLOTH, tint, .03, .8))

    def scarf(self, tone, cape=.74, tint=2, veil=False, pin=True, amp=1.0):
        """Hijab: cloth round the head and the neck, lying on the shoulders. Face space in centimetres."""
        b, h, head = self.b, self.sk.h, self.head
        s = self.sk.head_scale
        to = lambda p: into(self.head_m, p)
        def opening(q):
            """Negative inside the opening for the face."""
            x, y = q[:, 0], q[:, 1]
            r = np.sqrt((x / mix(6.05, 4.6, step(0, -9, y))) ** 2 + ((y + 1.9) / np.where(y > -1.9, 7.3, 8.6)) ** 2)
            return (r - 1) * 5.5
        def shape(p, fine=False):
            q = to(p)
            m = q.copy(); m[:, 0] = np.abs(m[:, 0])
            skull = head.bone(head.warp(m))
            # The bun or the braid under the cloth.
            skull = smin(skull, ball(q, (0, .8, -8.8), (4.6, 4.8, 4.0)), 3.0)
            skull = smin(skull, ball(q, (0, 4.5, -2.0), (7.6, 7.2, 8.6)), 2.0)
            o = opening(q)
            y = q[:, 1]
            wrap = np.arctan2(q[:, 0], q[:, 2] + 4)
            f = np.stack([o * .55 + wrap * .8, wrap * 3.0, y * .15], -1).astype(F)
            folds = .62 * amp * ridges(f, (1.1, 5.5, 3.0), b.seed + 81) * step(-.2, 3.5, o)
            shell = skull - .62 - folds - .16 * np.exp(-((o - .35) / .35) ** 2)
            # Under the chin and round the neck.
            neck = cone(q, (0, -8.5, -1.2), (0, -17.5, -3.6), 6.4, 8.4)
            cowl = np.stack([y * .9 + np.abs(q[:, 0]) * .42 + 1.0 * np.sin(wrap * 1.0 + b.seed), wrap * 3.2, q[:, 2] * .05], -1).astype(F)
            neck = neck - 1.15 * amp * ridges(cowl, (1.9, 6.0, 9.0), b.seed + 83)
            shell = smin(shell, neck, 2.4)
            shell = smax(shell, -np.maximum(o, 1.0 - q[:, 2]), .35)
            d = shell * s
            # The part on the shoulders and the chest.
            up, t = self.upper_surface(p, .020)
            ang = np.arctan2(t[:, 0], -t[:, 2])
            edge = (cape + .035 * np.cos(ang * 2) - .03 * np.exp(-((ang + .5) / .5) ** 2)) * h
            f2 = np.stack([ang * .15 + .15 * t[:, 1], t[:, 1] * .30, t[:, 2] * 0], -1)
            cf = .012 * amp * ridges(f2, (.030, .10, 1), b.seed + 85)
            sheet = np.maximum(up - .010 - cf, edge - t[:, 1])
            sheet = np.maximum(sheet, -np.maximum(up + .004 - cf * .3, -(t[:, 1] - edge - .03)))
            sheet = smax(sheet, t[:, 1] - .90 * h, .02)
            d = smin(d, sheet, .030)
            hole = np.maximum(np.maximum(o + .35, 2.0 - q[:, 2]), -13.0 - y) * s
            d = np.maximum(d, -hole)
            if veil:  # niqab from the bridge of the nose down
                face = head.skin_field(p=q) if False else head.bone(head.warp(m)) - .75
                nose = ball(q, (0, -3.2, 8.2), (1.6, 2.6, 2.6))
                v_ = smin(face, nose, 2.5) - .10
                v_ = v_ - .28 * ridges(np.stack([q[:, 0], y * .2, q[:, 2] * 0], -1), (1.5, 7, 1), b.seed + 87) * step(-3, -8, y)
                v_ = np.maximum(np.maximum(v_, y + 1.15 + .035 * q[:, 0] ** 2 * .6), 1.5 - q[:, 2])
                low = np.maximum(cone(q, (0, -7, 3.2), (0, -19, 3.4), 6.2, 7.6), 2.0 - q[:, 2])
                v_ = smin(v_, np.maximum(low, y + 7), 2.0)
                d = smin(d, v_ * s, .004)
            return d + (weave(p, 5) * .8 if fine else 0)
        def colour(p, tone=np.array(tone, F)):
            q = to(p)
            c = np.broadcast_to(tone, (len(p), 3)) * (1 + .05 * noise(p, .003, 4) + .05 * noise(p, .05, 6))[:, None]
            if pin:
                r = length(q - v(-5.6, -6.6, 3.4))
                c = mix(c, np.array([.65, .60, .45]), step(.45, .35, r)[:, None])
            return np.clip(c, .003, 1)
        c0 = apply(self.head_m, [0, 0, 0])
        lo, hi = self.lim("clav_l", "upper_l", "clav_r", "upper_r", "chest", grow=.15)
        lo = np.minimum(lo, c0 - .16); hi = np.maximum(hi, c0 + .15)
        lo[1] = b.g["pelvis"][1, 3] + (cape - .545 - .09) * h
        self.parts.append(Part("scarf", shape, lambda p: shape(p, True), colour, lo, hi, .0032, 3000,
                               ["head", "neck", "chest", "clav_l", "clav_r", "upper_l", "upper_r"], CLOTH, tint, .035, .85))

    def saree(self, tone, border, pattern=None, over_head=False, tint=1):
        """Skirt with pleats at the front, and the long end over the left shoulder."""
        b, h = self.b, self.sk.h
        sk = self.sk
        hem = .040
        gold = np.array(border, F)
        top = .600 * h
        tab = b.tab.copy()
        low = np.array([[hem * h - .02, .118 * h, .098 * h, .100 * h], [.25 * h, .108 * h, .078 * h, .086 * h], [.42 * h, .108 * h, .068 * h, .084 * h]])
        tab = np.concatenate([low, tab[tab[:, 0] > .47 * h]])
        def diagonal(q):
            """Distance across the end of the saree, which climbs from the right hip to the left shoulder."""
            # Front: from (+hip, waist) to (-shoulder, top). Below zero is under the band.
            a, c = np.array([.085 * h, .600 * h]), np.array([-.066 * h, .845 * h])
            w = unit(c - a)
            u = (q[:, 0] - a[0]) * w[0] + (q[:, 1] - a[1]) * w[1]
            d = (q[:, 0] - a[0]) * w[1] - (q[:, 1] - a[1]) * w[0]
            return u, d
        def shape(p, fine=False):
            q = b.torso_space(p)
            ang = np.arctan2(q[:, 0], -q[:, 2])
            if b.seated:
                skirt = np.maximum(b.loft(p, .016, q), q[:, 1] - top)
                skirt = np.maximum(skirt, .505 * h - q[:, 1])
                skirt = smin(skirt, self._lap(p, .02, .05, 1.0, False), .04)
                x = p[:, 0]
                mid = b.g["shin_l"][:3, 3][2]
                pl = np.exp(-((x + .02) / .07) ** 2) * step(b.seat - .02, b.seat - .12, p[:, 1]) * (p[:, 2] < mid + .03)
                skirt = skirt - .010 * pl * np.abs(np.sin(x * 130)) ** .7
                skirt = smax(skirt, b.seat - .012 - p[:, 1] - (p[:, 2] < -sk.thigh + .14) * 9, .02)
            else:
                skirt = b.loft(p, .016, q, tab)
                down = step(.60 * h, .30 * h, q[:, 1])
                skirt = skirt - (.004 + .010 * down) * np.sin(ang * 7 + 2.2 * noise(np.stack([ang, q[:, 1] * .8, ang * 0], -1).astype(F), 1.0, b.seed + 91)) * down
                skirt = skirt - .006 * crumple(np.stack([ang * .15 + q[:, 1] * .25, q[:, 1]], -1), (.035, .35), b.seed + 92)
                pl = np.exp(-((q[:, 0] + .015) / .055) ** 2) * (q[:, 2] < 0)
                skirt = skirt - (.006 + .020 * down) * pl * np.abs(np.sin((q[:, 0] + .015) * (105 - 35 * down))) ** .7 - .010 * pl * down
                skirt = np.maximum(skirt, q[:, 1] - top)
                skirt = hollow(skirt, hem * h - q[:, 1], .005, .05)
            # The end over the shoulder.
            up, _ = self.upper_surface(p, .020)
            u, w = diagonal(q)
            front = q[:, 2] < .015
            f = .0085 * ridges(np.stack([w, u * .16, u * 0], -1), (.020, .085, 1), b.seed + 93)
            band = np.maximum(np.abs(up - .005) - .005 - f, np.abs(w + .010) - .068 * h / 1.55)
            band = np.maximum(np.maximum(band, q[:, 2] - .02), -u - .03)
            x = q[:, 0] + .066 * h
            f2 = .010 * ridges(np.stack([x, q[:, 1] * .16, q[:, 2] * 0], -1), (.020, .09, 1), b.seed + 95)
            back = np.maximum(np.abs(up - .005) - .005 - f2, np.abs(x) - .060 * h / 1.55)
            endy = .36 * h if not b.seated else .56 * h
            tail = np.abs(q[:, 2] - (.095 * h / 1.55 + .03)) - .006 - f2 * .8
            tail = np.maximum(tail, np.abs(x) - .066 * h / 1.55)
            back = np.where(q[:, 1] < .585 * h, 9, back)
            back = smin(back, np.maximum(tail, q[:, 1] - .62 * h), .03)
            back = np.maximum(np.maximum(back, -q[:, 2] - .0), endy - q[:, 1])
            if b.seated:
                back = np.maximum(back, b.seat + .03 - p[:, 1])
            d = smin(skirt, smin(band, back, .02), .014)
            if over_head:
                d = smin(d, self._head_cloth(p, q, up), .02)
            return d + (weave(p, 5) if fine else 0)
        def colour(p, tone=np.array(tone, F)):
            q = b.torso_space(p)
            u, w = diagonal(q)
            c = np.broadcast_to(tone, (len(p), 3)).copy()
            ang = np.arctan2(q[:, 0], -q[:, 2])
            upper = q[:, 1] > .60 * h
            uv = np.stack([np.where(upper, w, ang * .15), np.where(upper, u, q[:, 1])], -1)
            if b.seated:
                lap = p[:, 2] < -.12
                uv[lap] = np.stack([p[lap, 0], p[lap, 1] - p[lap, 2]], -1)
            if pattern is not None:
                c = pattern(uv, c, q, p)
            # Woven border with a darker line.
            y = p[:, 1]
            hemline = hem * h if not b.seated else self._lap_hem(.02)
            e = np.maximum(step(.052, .049, y - hemline) * (y < .3), 0)
            side = np.abs(np.abs(w + .010) - (.068 * h / 1.55 - .016))
            e = np.maximum(e, step(.017, .014, side) * upper * (q[:, 2] < .012) * (u > -.02))
            x = q[:, 0] + .066 * h
            side2 = np.abs(np.abs(x) - (.060 * h / 1.55 - .013))
            e = np.maximum(e, step(.015, .012, side2) * (q[:, 2] > .03) * (q[:, 1] > .37 * h) * upper)
            work = .72 + .28 * np.sign(np.sin(uv[:, 0] * 300) * np.sin(uv[:, 1] * 300))
            c = mix(c, gold * work[:, None], e[:, None])
            return np.clip(c * (1 + .06 * noise(p, .003, 4))[:, None], .003, 1)
        lo, hi = self.lim("clav_l", "upper_l", "clav_r", "upper_r", "chest", "pelvis", "shin_l", "shin_r", "foot_l", "foot_r", grow=.16)
        lo[1] = .02
        if over_head:
            hi[1] = b.g["head"][1, 3] + .24
            hi[2] += .04
        self.parts.append(Part("saree", shape, lambda p: shape(p, True), colour, lo, hi, .0034, 4600,
                               ["pelvis", "spine", "chest", "clav_l", "thigh_l", "thigh_r", "shin_l", "shin_r"] + (["head", "neck"] if over_head else []), CLOTH, tint, .035, .8))

    def _head_cloth(self, p, q, up):
        """The end of the saree drawn over the back of the head."""
        s = self.sk.head_scale
        c = into(self.head_m, p)
        m = c.copy(); m[:, 0] = np.abs(m[:, 0])
        skull = smin(self.head.bone(m), ball(c, (0, 1.0, -9.0), (4.4, 4.4, 3.6)), 2.5)
        edge = c[:, 2] - (1.2 + .22 * c[:, 1])
        f = .55 * ridges(np.stack([edge, m[:, 0] * .25, c[:, 1] * .25], -1), (1.6, 3, 3), self.b.seed + 97)
        shell = np.abs(skull - 1.35 - f * .5) - .30 - f * .4
        shell = np.maximum(np.maximum(shell, edge), -7.5 - c[:, 1])
        fall = cone(c, (0, -6, -5.0), (0, -21, -7.0), 8.0, 10.5)
        fall = np.maximum(np.abs(fall - f) - .4, np.maximum(c[:, 2] + 1.5 + .1 * c[:, 1], c[:, 1] + 4))
        d = smin(shell, fall, 1.6) * s
        return np.maximum(d, .80 * self.sk.h - q[:, 1])

    def backpack(self, tone, tint=0, low=.60):
        b, h = self.b, self.sk.h
        def straps(p, q):
            up, _ = self.upper_surface(p, .016)
            x = np.abs(q[:, 0]) - (.066 * h - .010 * step(.80 * h, .70 * h, q[:, 1]))
            st = np.maximum(np.abs(up - .003) - .006, np.abs(x) - .019)
            return np.maximum(np.maximum(st, .675 * h - q[:, 1]), q[:, 2] - .10)
        def shape(p, fine=False):
            q = b.torso_space(p)
            z0 = .165 + .01
            c = (0, (low + .115) * h, z0 + .02)
            half = v(.145, .205, .078)
            bag = box(q, c, half, .055) + .012 * step(.0, .2, q[:, 1] - c[1]) * (q[:, 2] - z0) * 3
            bag = bag - .006 * noise(q, .11, b.seed + 101)
            pocket = box(q, (0, c[1] - .075, z0 + .095), (.115, .095, .030), .028)
            bag = smin(bag, pocket, .010)
            if fine:
                zipp = np.abs(q[:, 1] - c[1] - .055 - .10 * np.sqrt(np.clip(1 - (q[:, 0] / .13) ** 2, 0, 1)))
                bag = bag + .0022 * np.exp(-(zipp / .0025) ** 2) * (q[:, 2] > z0 + .03)
                zp = np.abs(q[:, 1] - c[1] - .005) + 9 * (np.abs(q[:, 0]) > .10)
                bag = bag + .0020 * np.exp(-(zp / .0025) ** 2)
                bag = bag + .0004 * noise(p, .003, 7)
            loop = path(q, [v(-.03, c[1] + .20, z0 - .02), v(-.02, c[1] + .235, z0 - .02), v(.02, c[1] + .235, z0 - .02), v(.03, c[1] + .20, z0 - .02)], [.006] * 4)
            d = np.minimum(np.minimum(bag, loop), straps(p, q))
            return d
        def colour(p, tone=np.array(tone, F)):
            q = b.torso_space(p)
            c = np.broadcast_to(tone, (len(p), 3)) * (1 + .10 * noise(p, .003, 4))[:, None]
            dark = straps(p, q) < .004
            c[dark] *= .55
            return np.clip(c, .003, 1)
        lo, hi = self.lim("clav_l", "clav_r", "chest", "pelvis", grow=.20)
        hi[2] += .16
        self.parts.append(Part("backpack", shape, lambda p: shape(p, True), colour, lo, hi, .0036, 900, ["chest"], CLOTH, tint, .02, .6))

    def shoulder_bag(self, tone, side=1, tint=0):
        """Handbag under the arm on a strap over the same shoulder. On the lap when sitting."""
        b, h = self.b, self.sk.h
        def shape(p, fine=False):
            q = b.torso_space(p)
            if b.seated:
                c = v(0, b.seat + .245, -.255)
                bag = box(turned_x(p, c, -12), (0, 0, 0), (.118, .082, .042), .034)
                bag = bag - .004 * noise(p, .09, b.seed + 111)
                loop = path(p, [c + v(-.07, .07, 0), c + v(-.05, .12, .02), c + v(.05, .12, .02), c + v(.07, .07, 0)], [.006] * 4, .01)
                return np.minimum(bag, loop)
            x0 = side * (.128 * h)
            c = v(x0, .585 * h, .045)
            bag = box(q, c, (.046, .090, .120), .034) - .005 * noise(q, .09, b.seed + 111)
            pts = [c + v(0, .10, -.10), v(side * .108 * h, .70 * h, -.055), v(side * .080 * h, .845 * h, .0), v(side * .108 * h, .70 * h, .075), c + v(0, .10, .10)]
            strap = path(q, pts, [.007] * 5, .02)
            return np.minimum(bag, strap)
        def colour(p, tone=np.array(tone, F)):
            c = np.broadcast_to(tone, (len(p), 3)) * (1 + .12 * noise(p, .02, 4) + .08 * noise(p, .003, 5))[:, None]
            return np.clip(c, .003, 1)
        lo, hi = self.lim("clav_l", "clav_r", "chest", "pelvis", "hand_l", "hand_r", grow=.16)
        self.parts.append(Part("bag", shape, lambda p: shape(p, True), colour, lo, hi, .0034, 700, ["chest", "spine"] if not b.seated else ["pelvis"], SHINY * .8, tint, .03, .6))

    def cap(self, tone=(.62, .60, .55)):
        """Round prayer cap."""
        s = self.sk.head_scale
        def shape(p, fine=False):
            q = into(self.head_m, p)
            m = q.copy(); m[:, 0] = np.abs(m[:, 0])
            y = q[:, 1] - .10 * (-q[:, 2])
            d = self.head.bone(m) - .75
            d = smax(d, y - 10.6, .8)
            d = np.maximum(d, 6.0 - y)
            if fine:
                a = np.arctan2(q[:, 0], q[:, 2])
                d = d + .035 * np.sin(a * 60) * np.sin(y * 9) - .05 * np.exp(-((y - 6.5) / .10) ** 2)
            return d * s
        def colour(p):
            q = into(self.head_m, p)
            a = np.arctan2(q[:, 0], q[:, 2])
            k = .86 + .14 * np.sign(np.sin(a * 60) * np.sin((q[:, 1] + .1 * q[:, 2]) * 9))
            return np.array(tone, F) * k[:, None]
        c = apply(self.head_m, [0, 0, 0])
        self.parts.append(Part("cap", shape, lambda p: shape(p, True), colour, c + v(-.11, .03, -.13), c + v(.11, .14, .13), .0026, 500, ["head"], CLOTH, 0, .01, 1.2))

    def lanyard(self, tone=(.05, .10, .30)):
        """Office pass on a ribbon."""
        b, h = self.b, self.sk.h
        def ribbon(p, q):
            up, _ = self.upper_surface(p, .016)
            x = np.abs(q[:, 0])
            t = np.clip((q[:, 1] - .665 * h) / (.18 * h), 0, 1)
            line = np.abs(x - .052 * h * t ** 1.15) - .0065
            return np.maximum(np.maximum(np.abs(up - .005) - .0030, line), np.maximum(np.maximum(.665 * h - q[:, 1], q[:, 1] - self._collar_line(q) - .006), q[:, 2] - .03))
        def card(p, q):
            z = -table(np.array([.63 * h]), b.tab[:, 0], b.tab[:, 2])[0] - .024 - b.belly * .012
            return box(q, (0, .638 * h, z), (.028, .044, .0032), .003)
        def shape(p, fine=False):
            q = b.torso_space(p)
            return np.minimum(ribbon(p, q), card(p, q))
        def colour(p, tone=np.array(tone, F)):
            q = b.torso_space(p)
            c = np.broadcast_to(tone, (len(p), 3)).copy()
            on = card(p, q) < .003
            white = np.broadcast_to(np.array([.62, .63, .64], F), (len(p), 3)).copy()
            x, y = q[:, 0], q[:, 1] - .638 * h
            white[(y > .026)] = np.array([.03, .16, .11])
            photo = (np.abs(x) < .011) & (np.abs(y - .006) < .014)
            white[photo] = np.array([.22, .17, .14])
            text = (y < -.014) & (np.abs(x) < .020) & (np.sin(y * 900) > .2)
            white[text] = .12
            c[on] = white[on]
            return c
        lo, hi = self.lim("clav_l", "clav_r", "chest", "spine", grow=.12)
        lo[2] -= .10
        self.parts.append(Part("pass", shape, lambda p: shape(p, True), colour, lo, hi, .0028, 420, ["chest", "spine"], SHINY * .8, 0, .02, 1.2))

    def phone(self):
        """A telephone in a hand. The phone bone makes it vanish when nobody uses it."""
        m = np.eye(4)
        m[:3, 3] = (0, .9, .3)  # out of the way in the model; people.py moves it to the hand
        def shape(p, fine=False):
            q = into(m, p)
            return box(q, (0, 0, 0), (.037, .0045, .078), .004)
        def colour(p):
            q = into(m, p)
            c = np.full((len(p), 3), .018, F)
            on = (q[:, 1] > .003) & (np.abs(q[:, 0]) < .034) & (np.abs(q[:, 2]) < .072)
            c[on] = np.array([.20, .26, .33])
            lines = on & (np.sin(q[:, 2] * 420) > .3) & (np.abs(q[:, 0]) < .026)
            c[lines] = np.array([.42, .46, .50])
            return c
        o = m[:3, 3]
        self.parts.append(Part("phone", shape, shape, colour, o - v(.05, .02, .09), o + v(.05, .02, .09), .0022, 60, ["phone"], SHINY, 0, .01, 1.0))


def turned_x(p, c, deg):
    return ((p - c) @ rot(deg, 0, 0)).astype(F)


# --- Hands ---

FINGERS = [  # base (a, b, c), lengths, radius, sideways turn
    ((9.3, 2.95, .10), (4.3, 2.6, 2.2), .86, 5),
    ((9.7, 1.00, .22), (4.8, 3.0, 2.4), .88, 1),
    ((9.4, -.90, .12), (4.4, 2.8, 2.3), .83, -3),
    ((8.6, -2.65, -.10), (3.4, 2.1, 2.0), .73, -8)]


def finger_line(i, flat):
    """Joints of a finger, curled as in a hand at rest."""
    base, lens, r, turn = FINGERS[i]
    bend = [16 + 3 * i, 26 + 3 * i, 16] if not flat else [8 + 2 * i, 16, 10]
    pts = [np.array(base, float)]
    a = 0.0
    for l, k in zip(lens, bend):
        a += np.radians(k)
        way = np.array([np.cos(a) * np.cos(np.radians(turn)), np.cos(a) * np.sin(np.radians(turn)), -np.sin(a)])
        pts.append(pts[-1] + way * l)
    return pts, r


THUMB = [np.array(x, float) for x in ((2.3, 2.7, -.7), (5.4, 4.7, -1.7), (8.4, 5.4, -2.3), (10.9, 5.6, -2.9))]


def hand_shape(q, slim, flat, fine=False):
    q = q * v(1, 1, 1)
    d = box(q, (5.0, .15, -.05), (4.6, 3.45 * slim, 1.05), 1.0)
    d = smin(d, box(q, (8.0, .15, .0), (1.6, 3.65 * slim, .95), .9), 1.0)
    d = smin(d, ball(q, (4.0, 2.4 * slim, -1.0), (3.0, 1.5, 1.25)), 1.2)   # ball of the thumb
    d = smin(d, ball(q, (4.2, -2.3 * slim, -.8), (3.4, 1.3, 1.15)), 1.0)
    d = smin(d, cone(q, (-3.5, 0, 0), (1.5, 0, 0), 2.35 * slim, 2.45 * slim) + .25 * (np.abs(q[:, 2]) - .8), 1.6)
    for i in range(4):
        pts, r = finger_line(i, flat)
        r = r * slim
        pts = [x * v(1, slim, 1) for x in pts]
        e = path(q, pts, [r, r * .92, r * .86, r * .70], .25)
        # Knuckles.
        e = smin(e, ball(q, pts[0] + v(-.1, 0, .25), (1.0, .80 * slim, .72)), .5)
        for k in (1, 2):
            e = e - .07 * np.exp(-(length(q - pts[k]) / (r * 1.05)) ** 2)
        d = smin(d, e, .38)
        if fine:
            for k in (1, 2):
                back = q[:, 2] > pts[k][2]
                w = along(q, pts[k - 1], pts[k + 1])[0]
                for o in (-.05, 0, .05):
                    d = d + .035 * np.exp(-((w - .5 - o) / .012) ** 2) * (length(q - pts[k]) < r * 1.7) * back
        # Nail.
        tip = pts[3]
        way = unit(pts[3] - pts[2])
        up = unit(np.array([0, 0, 1.0]) - way * way[2])
        n = q - (tip - way * .25 + up * r * .62)
        nail = np.maximum(np.abs(n @ way.astype(F)) - .62, np.abs(np.cross(way, up) @ n.T) - r * .60)
        d = d + .05 * np.exp(-(nail / .07) ** 2) * ((n @ up.astype(F)) > -.15)
    t = [x * v(1, slim, 1) for x in THUMB]
    e = path(q, t, [1.25 * slim, 1.02 * slim, .98 * slim, .74 * slim], .4)
    d = smin(d, e, .7)
    if fine:  # tendons, veins
        d = d - .05 * np.exp(-((np.abs(q[:, 1] - .15) % 1.9 - .95) / .28) ** 2) * step(1, 6, q[:, 0]) * step(9.5, 7, q[:, 0]) * (q[:, 2] > 0)
        d = d + .02 * noise(q, .5, 91)
    return d


def hand_colour(q, tone, slim, flat):
    c = np.broadcast_to(tone, (len(q), 3)).copy()
    palm = step(.2, -.5, q[:, 2] + np.clip(q[:, 0] - 9, 0, 9) * .22) * step(-1.5, 1.0, q[:, 0])
    c = mix(c, np.minimum(tone * np.array([1.25, 1.22, 1.22]), .8), palm[:, None] * .8)
    for i in range(4):
        pts, r = finger_line(i, flat)
        pts = [x * v(1, slim, 1) for x in pts]
        r = r * slim
        for k in range(3):
            c = c * (1 - .20 * np.exp(-(length(q - pts[k]) / (r * 1.1)) ** 2) * (q[:, 2] > pts[k][2]))[:, None]
        way = unit(pts[3] - pts[2])
        up = unit(np.array([0, 0, 1.0]) - way * way[2])
        n = q - (pts[3] - way * .25 + up * r * .62)
        e = np.maximum(np.abs(n @ way.astype(F)) - .60, np.abs(np.cross(way, up).astype(F) @ n.T) - r * .58)
        nail = step(.05, -.05, e) * ((n @ up.astype(F)) > -.15)
        c = mix(c, tone * np.array([1.35, 1.22, 1.25]) + .04, nail[:, None] * .85)
    c = c * (1 + .06 * noise(q, 1.4, 92) + .05 * noise(q, .3, 93))[:, None]
    return np.clip(c, .004, 1)
