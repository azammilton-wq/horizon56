"""Heads: skull, face, ears, hair and beards, with their colours.

Everything here is in centimetres, with the origin between the eyes at eye level
and in the middle of the head. +Y up, +Z out of the face.
"""
import numpy as np
from field import F, v, length, smin, smax, step, mix, bump, ball, turned, rot, along, cone, path, noise, ridges, table

EYE = v(3.12, 0.0, 6.25)
EYE_R = 1.22

BASE = dict(
    woman=False, age=30, weight=0.0,  # weight -1 thin to 1 heavy
    jaw=1.0, chin=0.0, cheek=1.0, nose=1.0, nose_long=0.0, nose_wide=1.0, bridge=0.0,
    lips=1.0, brow=1.0, eye_open=1.0, eye_tilt=0.0, ear=1.0, mouth_wide=1.0, smile=0.0,
    long=1.0,
    skin=(0.42, 0.25, 0.155), hair_tone=(0.020, 0.015, 0.013), grey=0.0,
    beard=0.0, moustache=0.0, stubble=0.0, beard_long=0.0,
    hair="short", brow_dark=1.0, kajal=0.0, lipstick=0.0, tip=False,
)


class Head:
    def __init__(self, seed=1, **over):
        self.a = dict(BASE, **over)
        self.seed = seed

    def __getattr__(self, name):
        try:
            return self.__dict__["a"][name]
        except KeyError:
            raise AttributeError(name)

    # --- Skin ---

    def _mirror(self, p):
        q = p.copy()
        q[:, 0] = np.abs(q[:, 0])
        return q

    def warp(self, p):
        """Longer or shorter lower face."""
        q = p.copy()
        low = q[:, 1] < 0
        q[low, 1] /= self.long
        return q

    def bone(self, q):
        """Skull, jaw and neck without features. q is mirrored."""
        w = self.weight
        f = 0.94 if self.woman else 1.0
        d = ball(q, (0, 2.7, -1.2), (7.45 * mix(1, f, .6), 8.55, 9.15))
        # Forehead is flatter than the skull behind it.
        d = smin(d, ball(q, (0, 3.2, 2.4), (6.1, 5.9, 5.75)), 1.6)
        # Middle of the face and cheeks.
        d = smin(d, ball(q, (0, -2.6, 1.9), (6.05 + .35 * w, 5.8, 5.75)), 1.8)
        d = smin(d, ball(q, (4.55, -2.05, 4.15), (1.75, 1.65, 1.85 * self.cheek)), 1.9)
        d = smin(d, ball(q, (3.6, -4.9, 4.3 + .1 * w), (2.1 + .35 * w, 2.6, 2.1 + .55 * w)), 1.8)
        # Jaw: from the corner below the ear to the chin.
        j = self.jaw * (0.93 if self.woman else 1.0)
        corner = v(4.75 * j + .3 * w, -6.2, 0.1)
        d = smin(d, cone(q, corner, (2.0 * j, -9.6 + self.chin * -.4, 5.6), 1.25 + .3 * w, 1.35), 2.2)
        d = smin(d, cone(q, (5.5, -1.0, -0.4), corner, 1.2, 1.25 + .3 * w), 2.4)
        chin_z = 6.35 + .5 * self.chin
        d = smin(d, ball(q, (0, -9.75 - .4 * self.chin, chin_z), (1.95 * j + .2, 1.55, 1.75)), 1.6)
        # Floor of the mouth, with a double chin when heavy.
        d = smin(d, ball(q, (0, -7.6 - .6 * max(w, 0), 2.6), (4.2, 2.6 + .5 * max(w, 0), 4.6)), 1.8)
        return d

    def neck(self, q):
        r = (4.35 if self.woman else 5.2) + .5 * self.weight
        d = cone(q * v(1, 1, .95), (0, -6.5, -2.6), (0, -19.5, -4.4), r, r * 1.10)
        # The two cords from behind the ears to the collar bone.
        d = smin(d, cone(q, (4.9, -5.0, -2.6), (1.3, -18.5, 1.3), .8, .75), 2.6)
        if not self.woman:
            d = smin(d, ball(q, (0, -13.4, 2.35), (.85, 1.2, .9)), 1.5)
        return d

    def nose_field(self, q):
        n, w = self.nose, self.nose_wide
        tip = v(0, -3.75 - .35 * self.nose_long, 8.55 + 1.0 * n)
        root = v(0, 0.35, 7.45 + .25 * self.bridge)
        mid = mix(root, tip, .55) + v(0, .1, .22 * self.bridge)
        d = path(q, [root, mid, tip], [.58, .72 * w ** .5, .84 * w ** .5], .8)
        d = smin(d, ball(q, tip + v(.40 * w, -.05, -.25), .70), .6)
        # Sides of the nose slope into the cheeks.
        d = smin(d, cone(q, (0.55, -.6, 6.9), (1.0 * w, -3.7, 7.6), .75, 1.0), 1.3)
        wing = v(1.42 * w, -4.15 - .15 * self.nose_long, 8.05)
        d = smin(d, ball(turned(q, wing, y=-14), (0, 0, 0), (.62, .78, .98)), .45)
        # Column between the nostrils.
        d = smin(d, cone(q, tip + v(0, -.55, -.35), (0, -4.95 - .2 * self.nose_long, 7.7), .36, .42), .5)
        return d

    def nostril(self, q):
        w = self.nose_wide
        c = v(.80 * w, -4.88 - .28 * self.nose_long, 8.45)
        return ball(turned(q, c, x=-18, y=-22), (0, 0, 0), (.33, .42, .62))

    def lid_curves(self, x):
        """Height of the upper and the lower lid edge at x."""
        t = (x - EYE[0]) / 1.52
        inside = np.clip(1 - np.abs(t) ** 2.15, 0, 1)
        o = self.eye_open * (.96 if self.woman else .88)
        line = (.10 + self.eye_tilt) * t
        up = line + .50 * o * inside ** .72 + .05 * o * inside * (t < 0)
        low = line - .36 * o * inside ** .8
        return up, low

    def skin_field(self, p, fine=False):
        q = self.warp(p)
        side = q[:, 0].copy()
        q[:, 0] = np.abs(q[:, 0])
        q[:, 1] -= .10 * noise(p, 14.0, self.seed) * np.tanh(side / 2.5)  # no face is quite symmetric
        d = self.bone(q)
        d = smin(d, self.neck(q), 1.5)
        near = q[:, 2] > 3.0
        if near.any():
            f = q[near]
            d[near] = self._features(f, d[near], fine)
        d = self._ears(q, d)
        return d

    def _features(self, q, d, fine):
        old = np.clip((self.age - 32) / 35, 0, 1)
        man = 0.0 if self.woman else 1.0
        # Eye sockets, below the brow and beside the nose.
        d = smax(d, -ball(q, (3.05, -.15, 9.55), (2.15, 1.45, 2.45)), 1.5)
        # Brow ridge.
        d = smin(d, cone(q, (1.5, 1.75, 7.15), (4.6, 1.95, 5.35), .62 + .16 * man * self.brow, .5), 1.0)
        d = smin(d, self.nose_field(q), .75)
        # Mouth stands a little forward over the teeth.
        d = smin(d, ball(q, (0, -6.7, 5.35), (3.0, 2.5, 3.05)), 1.4)
        m = self.mouth_wide * (.95 if self.woman else 1.0)
        full = self.lips * (1.06 if self.woman else .95)
        lift = .35 * self.smile
        corner = v(2.45 * m, -6.92 + lift, 6.95)
        up = path(q, [v(0, -6.42, 8.38), v(.55, -6.30, 8.33), v(1.45 * m, -6.58 + .3 * lift, 7.85), corner],
                  [.33 * full, .40 * full, .33 * full, .12], .25)
        lo = path(q, [v(0, -7.42, 8.12), v(1.0, -7.38, 7.98), v(1.75 * m, -7.12 + .4 * lift, 7.55), corner],
                  [.50 * full, .46 * full, .30 * full, .10], .3)
        d = smin(d, up, .42)
        d = smin(d, lo, .5)
        slit = path(q, [v(0, -6.86, 8.95), v(.6, -6.83, 8.85), v(1.5 * m, -6.90 + .35 * lift, 8.2), corner + v(.1, 0, .25)], [.10, .09, .09, .12])
        d = smax(d, -slit, .34)
        # Under the lower lip, and the groove above the upper lip.
        d = smax(d, -cone(q, (0, -8.45, 9.0), (1.3, -8.35, 8.4), .62, .45), .8)
        d = smax(d, -cone(q, (0, -5.35, 9.05), (0, -6.0, 9.05), .22, .26), .55)
        d = smax(d, -self.nostril(q), .22)
        # Fold behind the wing of the nose, running to the corner of the mouth.
        deep = .10 + .20 * old + .06 * max(self.weight, 0) + .10 * self.smile
        fold = path(q, [v(1.75, -3.9, 8.0), v(2.35, -5.2, 7.75), v(3.05 * m, -6.8, 6.95)], [.12, .16, .12])
        d = d + deep * np.exp(-(np.maximum(fold, 0) / .33) ** 2)
        # Bag below the eye.
        bag = path(q, [v(1.9, -1.15, 7.5), v(3.1, -1.6, 7.55), v(4.4, -1.15, 6.6)], [.1, .1, .1])
        d = d + (.03 + .10 * old) * np.exp(-(np.maximum(bag, 0) / .25) ** 2)
        if old > .3:
            for y in (4.2, 5.3, 6.4):
                line = np.abs(q[:, 1] - y - .25 * np.sin(q[:, 0] * .9) - .1 * noise(q, 2.0, 5))
                d = d + .045 * old * np.exp(-(line / .10) ** 2) * step(4.8, 3.0, q[:, 0])
        # Lids: a shell over the eyeball, cut open.
        c = EYE
        shell = length(q - c) - (EYE_R + .20)
        d = smin(d, shell, .5)
        up, low = self.lid_curves(q[:, 0])
        y = q[:, 1]
        gap = np.maximum(y - up, low - y)  # negative inside the opening
        reach = np.abs(q[:, 0] - c[0]) - 1.52
        opening = np.maximum(np.maximum(gap, reach), 6.0 - q[:, 2])
        d = smax(d, -opening, .10)
        # Crease of the upper lid.
        crease = y - (up + .30 + .02 * np.abs(q[:, 0] - c[0]))
        d = d + .075 * np.exp(-(crease / .085) ** 2) * step(1.6, .9, np.abs(q[:, 0] - c[0])) * (q[:, 2] > 5.8)
        if fine:
            d = d + .006 * noise(q, .16, 3) + .004 * noise(q, .09, 4)
        return d

    def _ears(self, q, d):
        near = (q[:, 0] > 5.0) & (np.abs(q[:, 1] + 1.0) < 5) & (np.abs(q[:, 2] + 1) < 4.5)
        if not near.any() or self.ear <= 0:
            return d
        p = q[near]
        e = turned(p, (7.35, -.9, -1.35), y=26, x=-8) / self.ear
        rim = []
        for i in range(12):
            a = np.radians(-55 + i * 25)
            rim.append(v(.35 * np.sin(np.radians(i * 14)), 2.55 * np.sin(a) + .35, -1.45 * np.cos(a) * (1.0 if np.sin(a) > -.3 else .75)))
        rim = [r * v(1, 1, 1) for r in rim]
        ring = path(e, rim, [.27] * 12, .1)
        plate = ball(e, (-.12, .35, -.1), (.34, 2.45, 1.45))
        ear = smin(ring, plate, .35)
        ear = smin(ear, ball(e, (-.05, -2.25, .25), (.33, .78, .62)), .45)  # lobe
        ear = smin(ear, path(e, [v(.05, 1.7, -.3), v(.22, .7, -.75), v(.15, -.9, -.5)], [.2, .26, .2], .1), .25)
        ear = smax(ear, -ball(e, (.55, -.15, .25), (.55, .95, .62)), .3)
        ear = smin(ear, ball(e, (.22, -.35, .92), (.25, .45, .25)), .25)
        d[near] = smin(d[near], ear * self.ear, .55)
        return d

    def eye_field(self, p):
        q = p.copy()
        q[:, 0] = np.abs(q[:, 0])
        d = length(q - EYE) - EYE_R
        return smin(d, length(q - EYE - v(0, 0, .52)) - .80, .12)

    # --- Skin colour ---

    def skin_colour(self, p):
        q = self.warp(p)
        q[:, 0] = np.abs(q[:, 0])
        x, y, z = q.T
        base = np.array(self.skin, F)
        col = np.broadcast_to(base, (len(p), 3)).copy()
        front = step(3.5, 6.5, z)
        # Warmer where blood is near: cheeks, nose, ears. Darker round the eyes and mouth.
        red = .55 * np.exp(-(((x - 4.6) / 2.0) ** 2 + ((y + 2.9) / 1.8) ** 2)) * front
        red += .5 * np.exp(-((x / 1.5) ** 2 + ((y + 3.9) / 1.2) ** 2)) * front + .5 * step(6.9, 7.6, x) * (np.abs(y) < 4)
        col *= 1 + red[:, None] * np.array([.12, -.05, -.07])
        dark = .30 * np.exp(-(((x - 3.0) / 1.9) ** 2 + ((y + .25) / 1.15) ** 2)) * front
        dark += .10 * np.exp(-((x / 3.4) ** 2 + ((y + 7.2) / 1.9) ** 2)) * front
        dark += .05 * step(3, 6, y)
        col *= 1 - dark[:, None] * np.array([.8, 1.0, .95])
        blotch = noise(p, 1.6, 11) * .05 + noise(p, .5, 12) * .035 + noise(p, .13, 13) * .04
        col *= 1 + blotch[:, None] * np.array([.7, 1.0, 1.0])
        old = np.clip((self.age - 45) / 25, 0, 1)
        if old > 0:
            spots = step(.55, .8, noise(p, .7, 21)) * .22 * old
            col *= 1 - spots[:, None]
        # Lips.
        up, lo = self._lip_mask(q)
        lip = np.maximum(up, lo)
        tone = base * np.array([.86, .56, .60]) + np.array([.035, .004, .008])
        if self.lipstick > 0:
            tone = mix(tone, np.array([.33, .045, .06]), self.lipstick)
        tone = tone * (1 + (.16 * noise(p * v(1, .25, .25), .22, 14))[:, None])
        col = mix(col, tone * mix(np.ones(len(p)), .80, up)[:, None], (lip * (.62 if not self.woman else .8))[:, None])
        # Line between the lips, nostrils.
        line = np.abs(y - (-6.86 + .04 * np.cos(x * 2.4))) + 10 * (x > 2.55 * self.mouth_wide)
        col *= 1 - (.75 * np.exp(-(line / .085) ** 2) * front)[:, None]
        col *= 1 - (.85 * step(.10, -.10, self.nostril(q)))[:, None]
        # Edges of the lids.
        ul, ll = self.lid_curves(x)
        t = np.abs(x - EYE[0]) / 1.6
        at_eye = (t < 1.12) & (z > 5.2)
        lash = np.exp(-(np.maximum(np.abs(y - ul - .05) - .05, 0) / .07) ** 2) * (.92 if self.woman else .74)
        lash_low = np.exp(-((y - ll + .06) / .06) ** 2) * (.40 + .5 * self.kajal)
        k = np.where(at_eye, np.maximum(lash, lash_low) * step(1.12, .9, t), 0)
        col = mix(col, np.array([.018, .012, .010]), k[:, None])
        # Brows: short hairs that lie outwards.
        col = self._brow(q, p, col)
        if self.tip:
            col = mix(col, np.array([.35, .01, .02]), (step(.34, .28, length((q - v(0, 2.2, 8.6)) * v(1, 1, .3))))[:, None])
        col = self._stubble(q, p, col)
        if self.hair != "none":  # roots show through at the edge of the hair
            c = self._flow(p)
            k = step(-.75, .55, self.hairline(q) + .8 * noise(c, .16, 58) + .25 * noise(p, 1.1, 57))
            k = k * step(.05, -.05, self.bone(q) - .22)  # not on the ears
            col = mix(col, np.array(self.hair_tone, F) * 1.3 + np.array([.42, .41, .4], F) * self.grey * .8, k[:, None])
        return np.clip(col, .004, 1)

    def _lip_mask(self, q):
        x, y, z = q.T
        m = self.mouth_wide * (.95 if self.woman else 1.0)
        f = self.lips * (1.06 if self.woman else .95)
        t = np.clip(x / (2.5 * m), 0, 1)
        e = np.sqrt(np.clip(1 - t ** 2.2, 0, 1))
        top = -6.86 + (.72 * f + .10 * bump(x, .55, .35) - .06 * bump(x, 0, .25)) * e
        low = -6.86 - .98 * f * e ** 1.2
        inside = (x < 2.5 * m) & (z > 5)
        up = step(.09, -.03, y - top) * (y > -6.86) * inside
        lo = step(.12, -.05, low - y) * (y <= -6.86) * inside
        return up.astype(F), lo.astype(F)

    def _brow_mask(self, q):
        x, y, z = q.T
        t = np.clip((x - 1.25) / 3.9, 0, 1)
        thin = .78 if self.woman else 1.0
        mid = 1.62 + .62 * np.sin(np.clip(t * 1.25, 0, 1) * np.pi * .72) - .42 * np.clip(t - .62, 0, 1) * 2.2 + (.12 if self.woman else 0)
        half = (.40 * thin * self.brow ** .5) * (1 - .72 * t ** 1.8) * step(-.02, .10, t + .02)
        d = np.abs(y - mid) - half
        return step(.10, -.16, d) * step(1.0, 1.45, x) * step(5.35, 4.7, x) * (z > 3)

    def _brow(self, q, p, col):
        m = self._brow_mask(q)
        on = m > .001
        if not on.any():
            return col
        s = q[on]
        hair = noise(np.stack([s[:, 0] * .5 + s[:, 1] * .9, s[:, 1] * 1.0 - s[:, 0] * .55, s[:, 2] * .3], -1), v(.42, .085, .5), 31)
        k = np.clip(m[on] * (1.02 + .75 * hair) * self.brow_dark, 0, .96)
        tone = mix(np.array(self.hair_tone, F), np.array([.42, .41, .40]), self.grey * .7) * 1.1
        col[on] = mix(col[on], tone, k[:, None])
        return col

    def beard_area(self, q):
        """1 where a beard grows. q is mirrored."""
        x, y, z = q.T
        cheek_line = mix(-5.6, -1.2, np.clip((x - 2.6) / 4.4, 0, 1) ** 1.25)
        a = step(.5, -.6, y - cheek_line)
        a *= step(-13.4, -11.2, y + .25 * np.minimum(z, 4)) * step(-.6, .9, z)
        a *= step(.80, 1.25, np.sqrt((x / 3.1) ** 2 + ((y + 6.95) / 1.35) ** 2))  # lips
        under_nose = np.maximum(-5.05 - y, 0)
        return a * step(0, .35, under_nose + (x > 1.9) * 9)

    def moustache_area(self, q):
        x, y, z = q.T
        t = np.clip(x / 3.0, 0, 1)
        d = np.maximum(np.abs(y + 5.72 + .75 * t ** 1.6) - (.52 - .22 * t), x - 3.0)
        return step(.15, -.12, d) * (z > 4)

    def _stubble(self, q, p, col):
        area = self.beard_area(q)
        m = self.moustache_area(q)
        shade = np.maximum(area * max(self.stubble, .9 * self.beard), m * max(self.stubble, .95 * self.moustache))
        if shade.max() <= 0:
            return col
        dots = noise(p, .085, 41)
        k = np.clip(shade * (.50 + .55 * dots), 0, .95)
        tone = mix(np.array(self.hair_tone), np.array([.55, .54, .52]), self.grey)
        # Shaven skin over a dark beard looks a little blue-grey.
        return mix(col, tone * 1.4 + np.array(self.skin) * .12, k[:, None])

    # --- Hair ---

    def hairline(self, q):
        """Positive where hair grows. q is mirrored. In cm from the edge."""
        x, y, z = q.T
        if self.woman:
            top = 6.2 - .012 * x ** 3
        else:
            back = np.clip((self.age - 35) / 40, 0, 1)
            top = 6.0 + 1.0 * back + .75 * np.exp(-((x - 4.3) / 1.5) ** 2) * (1 + 1.6 * back) - .10 * x - np.clip(x - 5.0, 0, 3) * 2.0
        front = y - top
        # Behind the temple the edge runs down in front of the ear and round it.
        side = np.minimum(.9 - z - .45 * np.clip(.5 - y, 0, 4), 9.0) if self.woman else np.minimum(1.9 - z, 9.0)
        ear = np.where(z > -2.8, y - (-1.9 if not self.woman else -3.0) - np.clip(-.3 - z, 0, 3) * 1.6, 9.0)
        nape = y - (-5.6 if not self.woman else -7.2)
        lower = np.minimum(np.minimum(side, ear), nape)
        if not self.woman:  # sideburns narrow downwards
            lower = np.minimum(lower, np.where(z > -2.8, (1.9 - z) - .55 * np.clip(1.5 - y, 0, 4), 9.0))
        return np.where(z > 1.4, np.maximum(front, np.minimum(lower, 3.0)), np.maximum(lower, front))

    def hair_field(self, p, fine=False):
        kind = self.hair
        q = self.warp(p)
        q[:, 0] = np.abs(q[:, 0])
        skull = self.bone(q)
        n = self._strands(p, fine)
        edge = self.hairline(q) + 1.6 * n + .25 * noise(p, 1.1, 57)
        if kind == "short":
            x, y, z = p.T
            thick = .22 + 1.0 * step(2.5, 8.0, y) + .75 * step(-1, 6, z) * step(5, 8.5, y) * (1 - .35 * step(0, 4, x))
            thick += .30 * noise(p, v(3.2, 2.5, 3.2), self.seed + 60) * step(3, 7, y)
            # A side parting, combed over.
            part = np.abs(x - 3.2 - .1 * z)
            thick -= .40 * np.exp(-(part / .28) ** 2) * step(4, 7, y) * step(-5, 0, z)
        elif kind == "crop":
            thick = .30 + .45 * step(2, 7, p[:, 1])
        elif kind == "full":
            x, y, z = p.T
            thick = .30 + 1.35 * step(2.0, 7.5, y) + 1.0 * step(0, 6, z) * step(5, 8, y)
            thick += .5 * noise(p, v(2.4, 2.0, 2.4), self.seed + 60) * step(2, 6, y)
        elif kind == "thin":
            crown = np.exp(-((q[:, 0] / 5.0) ** 2 + ((p[:, 2] + 2) / 7.0) ** 2)) * step(7, 9, p[:, 1])
            thick = .38 - .75 * crown
        else:  # women's hair, drawn back from a middle parting
            x, y, z = p.T
            thick = .55 + .35 * step(-4, 2, -np.abs(z + 2)) + .15 * step(3, 8, y)
            thick -= .38 * np.exp(-(x / .20) ** 2) * step(5.5, 7, y) * step(-6, -3, z)
        grow = step(-.25, 2.2, edge) ** .8
        if kind in ("short", "crop", "thin"):
            grow = .25 * step(-.25, .4, edge) + .75 * step(-.2, 3.6, edge)
        if kind in ("full",):
            grow = .35 * step(-.3, .4, edge) + .65 * step(-.2, 2.6, edge)
        d = skull - thick * grow + n * grow * .85 + (1 - step(-.6, .05, edge)) * .9
        if kind == "bun":
            b = turned(p, (0, 1.2, -11.6), x=12)
            ang = np.arctan2(b[:, 1], b[:, 0])
            coil = ball(b, (0, 0, 0), (3.5, 3.3, 2.7)) + .14 * np.sin(ang * 2 + length(b[:, :2]) * 3.2) + n * .7
            d = smin(d, coil, .8)
        if kind in ("braid", "tail"):
            d = smin(d, self._braid(p, kind == "braid") + n * .5, .7)
        return d

    def braid_line(self):
        return [v(0, .5, -10.3), v(0, -6, -10.8), v(.4, -14, -8.8), v(.8, -22, -10.2), v(1.0, -32, -11.4), v(1.0, -44, -11.6)]

    def _braid(self, p, plait):
        pts = self.braid_line()
        t = np.clip(-(p[:, 1] - .5) / 44.5, 0, 1)
        ys = [-q[1] for q in pts]
        cx = np.interp(-p[:, 1], ys, [q[0] for q in pts])
        cz = np.interp(-p[:, 1], ys, [q[2] for q in pts])
        r = mix(1.75, .85, t)
        if plait:
            w = p[:, 1] * 1.25
            d = None
            for k in range(3):
                a = w + k * 2.094
                ox, oz = np.sin(a) * .85 * r * .75, np.sin(2 * a) * .42 * r * .75
                e = np.sqrt((p[:, 0] - cx - ox) ** 2 + (p[:, 2] - cz - oz) ** 2) - r * .62
                d = e if d is None else smin(d, e, .15)
        else:
            d = np.sqrt((p[:, 0] - cx) ** 2 + ((p[:, 2] - cz) * 1.25) ** 2) - r * 1.1
        return np.maximum(np.maximum(d, p[:, 1] - 1.5), -44.0 - p[:, 1])

    def _flow(self, p):
        """Coordinates that run across the strands."""
        x, y, z = p.T
        if self.hair in ("bun", "braid", "tail"):
            # From the parting down and back.
            a = np.arctan2(y - 1.5, -(z + 9.0) + 14)
            return np.stack([a * 9, x * .12, z * .10], -1)
        # From the crown forwards and to the side.
        a = np.arctan2(x - 1.0, z + 5.5)
        return np.stack([a * 9, y * .16, length(p) * .10], -1)

    def _strands(self, p, fine):
        c = self._flow(p)
        n = .10 * noise(c, .55, 51) + .05 * noise(c, .22, 52)
        if fine:
            n = n + .030 * noise(c, .09, 53)
        return n

    def hair_colour(self, p):
        c = self._flow(p)
        s = noise(c, .10, 54) * .5 + noise(c, .3, 55) * .5
        tone = np.array(self.hair_tone, F) * (1 + .55 * s)[:, None] * 1.25
        g = np.clip(self.grey * 1.25 + .5 * noise(c, .12, 56) * min(1, self.grey * 4) - .12 + .3 * self.grey * step(2, -4, p[:, 1]), 0, 1)
        return np.clip(mix(tone, np.array([.36, .35, .335], F) * (1 + .35 * s)[:, None], g[:, None]), .003, 1)

    def beard_field(self, p, fine=False):
        q = self.warp(p)
        q[:, 0] = np.abs(q[:, 0])
        area = self.beard_area(q)
        x, y, z = q.T
        L = self.beard_long
        d = self.skin_field(p)
        thick = np.zeros(len(p), F)
        if self.beard > 0:
            thick = area ** 1.5 * (.10 + .34 * L + .35 * L * step(-6.5, -10.5, y))
        if self.moustache > 0:
            m = np.clip(self.moustache_area(q), 0, 1)
            thick = np.maximum(thick, m * (.20 + .12 * bump(x, .9, .8)) * self.moustache)
        c = np.stack([p[:, 0] * 1.0, p[:, 1] * .18, p[:, 2] * .8], -1)
        n = .13 * noise(c, .35, 71) + (.06 * noise(c, .13, 72) if fine else 0)
        body = d - thick + .07 * (1 - step(.02, .12, thick))
        if L > 0:  # hangs from the chin
            h = ball(turned(p, (0, -11.3 - 1.2 * L, 5.0 - .4 * L), x=8), (0, 0, 0), (3.6, 2.6 + 2.2 * L, 2.5)) + .8 * n
            body = smin(body, h, 1.6)
            body = np.where(z < .5, d - thick + .07, body)
        return body + n * np.minimum(thick * 3, 1)

    def beard_colour(self, p):
        c = np.stack([p[:, 0], p[:, 1] * .16, p[:, 2] * .8], -1)
        s = noise(c, .12, 73)
        tone = mix(np.array(self.hair_tone, F) * 1.3, np.array([.44, .43, .41], F), self.grey)
        return np.clip(tone * (1 + .5 * s)[:, None], .003, 1)

    def eye_colour(self, p):
        q = p.copy()
        side = np.sign(p[:, 0])
        q[:, 0] = np.abs(q[:, 0])
        r = length((q - EYE)[:, :2])
        a = np.arctan2(q[:, 1], q[:, 0] - EYE[0])
        white = np.array([.62, .57, .52], F) * (1 - .30 * step(.8, 1.5, np.abs(q[:, 0] - EYE[0])))[:, None]
        spokes = .5 + .5 * noise(np.stack([a * 6, r * 1.2, r * 0], -1), .5, 81)
        iris = np.array([.055, .026, .013], F) * (.55 + .9 * spokes + 1.0 * step(.55, .25, np.abs(r - .32)))[:, None]
        iris *= (1 - .75 * step(.50, .60, r))[:, None]
        c = mix(white, iris, step(.63, .575, r)[:, None])
        c = mix(c, np.array([.004, .004, .004], F), step(.245, .205, r)[:, None])
        up, low = self.lid_curves(q[:, 0])
        c = c * (1 - .62 * step(.32, -.02, up - q[:, 1]))[:, None]  # shade of the upper lid
        spark = step(.13, .07, length(np.stack([p[:, 0] - side * EYE[0] + .20, p[:, 1] - .22], -1)))
        return np.clip(c + spark[:, None] * .75, 0, 1)
