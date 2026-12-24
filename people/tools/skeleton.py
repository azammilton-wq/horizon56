"""The skeleton: sizes, joints and poses.

Body space is in metres: origin on the floor between the feet, +Y up, facing -Z,
so the person's right is +X. A pose says where the pelvis, the wrists and the
ankles are; elbows and knees follow from the lengths of the bones.
"""
import numpy as np
from field import rot

BONES = ["pelvis", "spine", "chest", "neck", "head",
         "clav_l", "upper_l", "fore_l", "hand_l", "fingers_l",
         "clav_r", "upper_r", "fore_r", "hand_r", "fingers_r",
         "thigh_l", "shin_l", "foot_l", "thigh_r", "shin_r", "foot_r", "phone"]
INDEX = {n: i for i, n in enumerate(BONES)}
SOLE = 0.018


def unit(a):
    return a / max(np.linalg.norm(a), 1e-9)


def frame(origin, y, z_hint):
    """Transform with +Y along y and +Z near z_hint."""
    y = unit(np.asarray(y, float))
    z = np.asarray(z_hint, float)
    z = unit(z - y * (z @ y))
    m = np.eye(4)
    m[:3, :3] = np.stack([np.cross(y, z), y, z], 1)
    m[:3, 3] = origin
    return m


def moved(m, x=0.0, y=0.0, z=0.0, at=(0, 0, 0)):
    """m turned by degrees and shifted, in its own space."""
    t = np.eye(4)
    t[:3, :3] = rot(x, y, z)
    t[:3, 3] = at
    return m @ t


def apply(m, p):
    return np.asarray(p) @ m[:3, :3].T + m[:3, 3]


class Skeleton:
    def __init__(self, height=1.66, woman=False, shoulders=1.0, hips=1.0):
        h = self.h = height
        self.woman = woman
        self.hip = np.array([.052 * h * hips, .520 * h, .004])
        self.pelvis = np.array([0, .545 * h, .004])
        self.spine = np.array([0, .610 * h, .012])
        self.chest = np.array([0, .705 * h, .020])
        self.neck = np.array([0, .842 * h, .022])
        self.skull = np.array([0, .897 * h, .012])
        self.eyes = np.array([0, .934 * h, -.014])  # origin of the head model
        self.head_scale = .01 * (.97 if not woman else .925) * (h / (1.66 if not woman else 1.53)) ** .4
        self.clav = np.array([.018 * h, .822 * h, .010])
        self.shoulder = np.array([(.099 if not woman else .091) * h * shoulders, .799 * h, .020])
        self.upper = .176 * h
        self.fore = .150 * h
        self.hand_scale = .01 * (.96 if not woman else .87) * h / (1.66 if not woman else 1.53)
        self.knee_y = .283 * h
        self.ankle_y = .046 * h + SOLE
        self.thigh = self.hip[1] - self.knee_y
        self.shin = self.knee_y - self.ankle_y
        self.foot_len = .150 * h

    def solve(self, pose):
        """Global transforms of all bones for a pose, as a dict."""
        g = {}
        root = np.eye(4)
        root[:3, 3] = pose.get("at", (0, 0, 0))
        root[:3, :3] = rot(*pose.get("turn", (0, 0, 0)))
        about = np.eye(4); about[:3, 3] = self.pelvis
        back = np.eye(4); back[:3, 3] = -self.pelvis
        body = np.eye(4); body[:3, 3] = root[:3, 3]
        # Pelvis turns about its own centre.
        t = np.eye(4); t[:3, :3] = root[:3, :3]
        base = body @ about @ t  # pelvis frame
        g["pelvis"] = base
        def child(parent, joint, parent_joint, turn):
            return parent @ _t(joint - parent_joint) @ _r(turn)
        g["spine"] = child(g["pelvis"], self.spine, self.pelvis, pose.get("spine", (0, 0, 0)))
        g["chest"] = child(g["spine"], self.chest, self.spine, pose.get("chest", (0, 0, 0)))
        g["neck"] = child(g["chest"], self.neck, self.chest, pose.get("neck", (0, 0, 0)))
        g["head"] = child(g["neck"], self.skull, self.neck, pose.get("head", (0, 0, 0)))
        for n, s in (("l", -1), ("r", 1)):
            side = np.array([s, 1, 1])
            shrug = pose.get("shrug_" + n, (0, 0))  # up, forward in degrees
            c = child(g["chest"], self.clav * side, self.chest, (0, 0, 0))
            c = c @ _r((0, s * shrug[1], s * shrug[0]))
            g["clav_" + n] = c
            shoulder = apply(c, (self.shoulder - self.clav) * side)
            arm = pose["arm_" + n]
            wrist = np.asarray(arm["wrist"], float)
            if arm.get("space") == "chest":
                wrist = apply(g["chest"], wrist)
            elbow, wrist = _bend(shoulder, wrist, self.upper, self.fore, np.asarray(arm.get("elbow", (s * .4, -.3, 1.0)), float))
            hinge = np.cross(elbow - shoulder, wrist - elbow)
            hinge = unit(hinge) if np.linalg.norm(hinge) > 1e-4 else np.array([1.0, 0, 0])
            g["upper_" + n] = frame(shoulder, elbow - shoulder, np.cross(hinge, elbow - shoulder))
            # Hand: a along the fingers, b towards the thumb.
            a = unit(np.asarray(arm.get("along", wrist - elbow), float))
            b = np.asarray(arm.get("thumb", (0, 0, -1)), float)
            hand = np.eye(4)
            b = unit(b - a * (a @ b))
            back_of = np.cross(a, b) * s  # out of the back of the hand
            hand[:3, :3] = np.stack([a, b, back_of], 1)
            hand[:3, 3] = wrist
            g["hand_" + n] = hand
            fa = unit(wrist - elbow)
            z0 = unit(np.cross(hinge, fa))
            z1 = b - fa * (fa @ b)
            z1 = unit(z1) if np.linalg.norm(z1) > .1 else z0
            zm = z0 * .45 + z1 * .55
            if np.linalg.norm(zm) < .2: zm = z1
            g["fore_" + n] = frame(elbow, fa, zm)
            curl = np.radians(arm.get("curl", 0.0))
            f = np.eye(4)
            f[:3, 3] = (9.0 * self.hand_scale, 0, 0)
            # Turns the fingers towards the palm (away from the back, axis b).
            cs, sn = np.cos(curl), np.sin(curl)
            f[:3, :3] = np.array([[cs, 0, sn], [0, 1, 0], [-sn, 0, cs]])
            g["fingers_" + n] = hand @ f
            hip = apply(g["pelvis"], self.hip * side - self.pelvis)
            leg = pose["leg_" + n]
            ankle = np.asarray(leg["ankle"], float)
            pole = np.asarray(leg.get("knee", (s * .10, 0, -1)), float)
            knee, ankle = _bend(hip, ankle, self.thigh, self.shin, pole)
            hinge = np.cross(pole, ankle - hip)
            hinge = unit(hinge)
            g["thigh_" + n] = frame(hip, knee - hip, np.cross(hinge, knee - hip))
            g["shin_" + n] = frame(knee, ankle - knee, np.cross(hinge, ankle - knee))
            foot = np.eye(4)
            foot[:3, :3] = rot(leg.get("pitch", 0.0), leg.get("yaw", -s * 7.0), 0.0)
            foot[:3, 3] = ankle
            g["foot_" + n] = foot
        ph = pose.get("phone")
        if ph is None:
            m = np.eye(4) * 1e-5  # nobody uses it: shrunk to nothing inside the hand
            m[3, 3] = 1
            m[:3, 3] = g["hand_r"][:3, 3]
            g["phone"] = m
        else:
            hold = np.eye(4)  # on the palm, screen up, top towards the fingertips
            hold[:3, :3] = np.array([[0, 0, -1], [1, 0, 0], [0, -1, 0]], float)
            hold[:3, 3] = np.array([9.6, .6, -2.5]) * self.hand_scale
            g["phone"] = g["hand_" + ph] @ hold
        return g


def _t(at):
    m = np.eye(4); m[:3, 3] = at
    return m


def _r(turn):
    m = np.eye(4); m[:3, :3] = rot(*turn)
    return m


def _bend(a, c, l0, l1, pole):
    """Middle joint of a two-bone limb from a to c, bent towards pole. c moves nearer when out of reach."""
    d = c - a
    n = np.linalg.norm(d)
    most = (l0 + l1) * .9995
    if n > most:
        c = a + d / n * most
        d = c - a
        n = most
    x = (n * n + l0 * l0 - l1 * l1) / (2 * n)
    y = np.sqrt(max(l0 * l0 - x * x, 0.0))
    e = d / n
    p = pole - e * (pole @ e)
    return a + e * x + unit(p) * y, c


# --- Bind poses ---

def standing(sk, spread=.62, wrist_out=.115):
    """The pose in which people are modelled standing: arms a little away from the body."""
    h = sk.h
    p = {}
    for n, s in (("l", -1), ("r", 1)):
        sh = sk.shoulder * np.array([s, 1, 1])
        reach = (sk.upper + sk.fore)
        p["arm_" + n] = dict(wrist=sh + np.array([s * wrist_out * h * .62, -np.sqrt(reach ** 2 * .985 - (wrist_out * h * .62) ** 2 - .05 ** 2), -.05]),
                             elbow=(s * .25, 0, 1.0), thumb=(0, -.15, -1), curl=0)
        p["leg_" + n] = dict(ankle=(s * .062 * h * .95, sk.ankle_y, .030), knee=(s * .08, 0, -1), yaw=-s * 8.0)
    return p


def sitting(sk, seat=.418, lap=True):
    """Sitting on a bench 0.42 m high with the back near a wall at +Z. Origin: floor below the hips."""
    h = sk.h
    drop = sk.hip[1] - (seat + .085)
    p = dict(at=(0, -drop, 0), turn=(6, 0, 0), spine=(-3, 0, 0), chest=(-3, 0, 0), neck=(-3, 0, 0), head=(3, 0, 0))
    for n, s in (("l", -1), ("r", 1)):
        kx = s * (.085 if not sk.woman else .062)
        p["leg_" + n] = dict(ankle=(kx * 1.05, sk.ankle_y, -sk.thigh * .97 + .02), knee=(s * .02, 1, -1), yaw=-s * 5.0)
        if lap:
            p["arm_" + n] = dict(wrist=(s * .115, seat + .205, -.17), elbow=(s * .22, -.5, .7), along=(-s * .30, -.22, -1), thumb=(-s * 1, .25, 0), curl=0)
        else:
            p["arm_" + n] = dict(wrist=(s * .10, seat + .21, -.2), elbow=(s * .5, -.4, .7), along=(-s * .2, -.2, -1), thumb=(-s, .2, 0), curl=0)
    return p
