"""The passengers: who they are and what they wear."""
import numpy as np
from field import F, step, mix, noise
from skeleton import Skeleton
from body import Body, Extras
from head import Head

# --- Cloth patterns. uv is in metres: across, along. ---


def lines(x, every, wide):
    return step(wide, wide * .6, np.abs((x + every / 2) % every - every / 2))


def checks(other, every=.034, wide=.0045, third=None):
    def f(uv, c, q, p):
        a = lines(uv[:, 0], every, wide)
        b = lines(uv[:, 1], every, wide)
        c = mix(c, np.array(other, F), (.5 * a + .5 * b)[:, None])
        if third is not None:
            e = np.maximum(lines(uv[:, 0] + every / 2, every, wide * .4), lines(uv[:, 1] + every / 2, every, wide * .4))
            c = mix(c, np.array(third, F), e[:, None] * .7)
        return c
    return f


def stripes(other, every=.018, wide=.0018):
    return lambda uv, c, q, p: mix(c, np.array(other, F), lines(uv[:, 0], every, wide)[:, None])


def buds(other, every=.055, size=.011, second=None):
    """Small printed flowers in staggered rows."""
    def f(uv, c, q, p):
        row = np.floor(uv[:, 1] / every)
        x = (uv[:, 0] + (row % 2) * every / 2) % every - every / 2
        y = uv[:, 1] % every - every / 2
        a, r = np.arctan2(y, x), np.hypot(x, y)
        petal = size * (.62 + .38 * np.cos(a * 5))
        c = mix(c, np.array(other, F), step(petal, petal * .82, r)[:, None])
        c = mix(c, np.array(second if second is not None else other, F) * (.6 if second is None else 1), step(size * .32, size * .24, r)[:, None])
        leaf = np.hypot((x - size * 1.5) / 1.9, y + x * .25 - size * .1) - size * .28
        return mix(c, np.array(other, F) * .7, step(.0012, -.0006, leaf)[:, None])
    return f


def vines(other, every=.075):
    """Block print: waves with dots."""
    def f(uv, c, q, p):
        x = uv[:, 0] + .012 * np.sin(uv[:, 1] * 70)
        a = lines(x, every, .0022)
        x2 = (uv[:, 0] + every / 2) % every - every / 2
        y2 = uv[:, 1] % .045 - .0225
        d = step(.0052, .0038, np.hypot(x2, y2))
        y3 = (uv[:, 1] + .0225) % .045 - .0225
        d3 = step(.0030, .0020, np.hypot(np.abs(x2) - .011, y3))
        return mix(c, np.array(other, F), np.maximum(a * .85, np.maximum(d, d3))[:, None])
    return f


def yoke(other, h, base=None):
    """Embroidery down the front of a panjabi or kameez."""
    def f(uv, c, q, p):
        if base is not None:
            c = base(uv, c, q, p)
        x, y = np.abs(q[:, 0]), q[:, 1]
        on = (q[:, 2] < 0) & (y > .655 * h) & (y < .84 * h)
        edge = np.where(y > .655 * h, .030, 0)
        band = step(edge, edge - .003, x) * on
        work = .5 + .5 * np.sin(x * 700) * np.sin(y * 420)
        rim = step(.0022, .0010, np.abs(x - edge + .003)) * on
        return mix(c, np.array(other, F), np.maximum(band * step(.35, .6, work), rim)[:, None])
    return f


WHITE = (.70, .70, .69)     # base for cloth that takes its colour from the game
PALE = (.60, .595, .58)


def make(name, seated):
    """The parts of one person, and the body they were made for."""
    s = dict(PEOPLE[name])
    sk = Skeleton(s["height"], s.get("woman", False), s.get("shoulders", 1.0), s.get("hips", 1.0))
    b = Body(sk, seated, s.get("girth", 1.0), s.get("belly", 0.0), s.get("bust", 1.0), s["seed"])
    head = Head(s["seed"], woman=sk.woman, age=s["age"], **s["face"])
    w = Extras(b, head, s.get("look", {}))
    w.add_head()
    s["dress"](w, sk.h)
    w.phone()
    return w, b


def office_man(w, h):
    w.add_hands(1.55); w.add_shoes("shoe", (.028, .018, .013))
    w.trousers((.050, .052, .060), "straight", shown_from=None)
    w.coat("shirt", PALE, .5, tucked=.605, pocket=True, pattern=stripes((.42, .47, .58)))
    w.lanyard()


def manager(w, h):
    w.add_hands(1.55); w.add_shoes("shoe", (.014, .012, .012))
    w.trousers((.075, .066, .055), "straight")
    w.coat("shirt", WHITE, .5, tucked=.600, pocket=True, amp=1.15)


def checked(w, h):
    w.add_hands(.62); w.add_shoes("sandal", (.05, .028, .016))
    w.trousers((.060, .060, .062), "straight", belt=False)
    w.coat("shirt", PALE, .455, sleeve=.80, ease=.017, cuffs=True, pocket=True, amp=1.15, pattern=checks((.13, .16, .24), third=(.36, .10, .09)))


def student(w, h):
    w.add_hands(.60); w.add_shoes("sneaker", (.30, .30, .31))
    w.trousers((.050, .078, .135), "slim", jeans=True, belt=False, tint=0)
    w.coat("shirt", WHITE, .470, sleeve=.72, neck="crew", placket=False, ease=.015, amp=1.1, pattern=chest_stripe)
    w.backpack((.030, .034, .042))


def chest_stripe(uv, c, q, p):
    y = q[:, 1]
    k = step(.030, .028, np.abs(y - 1.235)) * (np.abs(q[:, 0]) < .40)
    return mix(c, np.array([.08, .08, .09]), k[:, None] * .85)


def polo(w, h):
    w.add_hands(.62); w.add_shoes("sneaker", (.055, .055, .062))
    w.trousers((.16, .125, .085), "slim", belt=False)
    w.coat("shirt", WHITE, .475, sleeve=.78, ease=.013, placket=True, buttons=(.5, .5, .48), amp=.9, pattern=collar_tip)


def collar_tip(uv, c, q, p):
    return c


def elder(w, h):
    w.add_hands(1.55); w.add_shoes("sandal", (.045, .026, .016))
    w.trousers((.62, .61, .58), "loose", belt=False, tint=0)
    w.coat("panjabi", WHITE, .305, ease=.024, flare=.018, sleeve_wide=.022, neck="stand", slit=.44, cuffs=False, amp=1.25, pattern=yoke((.50, .49, .46), h))
    w.cap()


def young_panjabi(w, h):
    w.add_hands(1.55); w.add_shoes("sandal", (.028, .018, .012))
    w.trousers((.045, .062, .100), "slim", jeans=True, belt=False, tint=0)
    w.coat("panjabi", WHITE, .335, ease=.017, flare=.010, sleeve_wide=.012, neck="stand", slit=.46, cuffs=False, amp=1.1, pattern=yoke((.34, .30, .20), h, vines((.52, .52, .50))))


def saree(w, h):
    w.add_hands(.55); w.add_shoes("sandal", (.10, .05, .02))
    w.coat("blouse", (.55, .53, .50), .585, sleeve=.62, neck="wide", placket=False, ease=.007, amp=.5, tint=2, triangles=1500, cuffs=True)
    w.saree(WHITE, (.42, .27, .06), buds((.50, .42, .22), .085, .012))


def saree_elder(w, h):
    w.add_hands(.80); w.add_shoes("sandal", (.05, .03, .02))
    w.coat("blouse", (.50, .50, .50), .585, sleeve=.90, neck="round", placket=False, ease=.009, amp=.6, tint=2, triangles=1500)
    w.saree(WHITE, (.10, .16, .13), stripes((.55, .55, .53), .03, .003), over_head=True)


def kameez(w, h):
    w.add_hands(1.25); w.add_shoes("sandal", (.12, .06, .03))
    w.trousers(WHITE, "salwar", belt=False, tint=2)
    w.coat("kameez", WHITE, .330, ease=.013, flare=.020, sleeve=1.45, sleeve_wide=.012, neck="round", placket=False, slit=.47, amp=1.0, pattern=yoke((.48, .36, .12), h, buds((.46, .44, .40), .060, .012, (.50, .36, .10))), trim=(.45, .33, .10))
    w.drape_front("orna", WHITE, 2, border=(.45, .33, .10))
    w.shoulder_bag((.075, .035, .018))


def hijab(w, h):
    w.add_hands(1.6); w.add_shoes("sandal", (.05, .03, .025))
    w.trousers((.60, .60, .59), "churidar", belt=False, tint=2)
    w.coat("kameez", WHITE, .300, ease=.018, flare=.030, sleeve=1.95, sleeve_wide=.012, neck="round", placket=False, amp=1.1, pattern=vines((.48, .47, .45)))
    w.scarf(WHITE, .755, 2)
    w.shoulder_bag((.030, .028, .034))


def student_girl(w, h):
    w.add_hands(1.25); w.add_shoes("sneaker", (.34, .33, .33))
    w.trousers((.055, .078, .125), "slim", jeans=True, belt=False, tint=0)
    w.coat("kurti", WHITE, .385, ease=.012, flare=.016, sleeve=1.40, sleeve_wide=.008, neck="round", placket=False, slit=.47, amp=.9, pattern=vines((.50, .48, .42), .06), trim=(.10, .10, .12))
    w.drape_front("orna", WHITE, 2, low=.75, wide=.036)
    w.backpack((.11, .030, .040), low=.60)


def burqa(w, h):
    w.add_hands(1.75); w.add_shoes("sandal", (.02, .016, .014))
    w.coat("abaya", (.020, .020, .023), .035, ease=.026, flare=.045, sleeve=1.97, sleeve_wide=.040, neck="round", placket=False, amp=1.35, cuffs=False, tint=0, triangles=4200)
    w.scarf((.017, .017, .020), .655, 0, pin=False, amp=1.1)


def niqab(w, h):
    w.add_hands(1.75); w.add_shoes("shoe", (.016, .014, .014))
    w.coat("abaya", (.020, .020, .023), .035, ease=.030, flare=.050, sleeve=1.97, sleeve_wide=.045, neck="round", placket=False, amp=1.35, cuffs=False, tint=0, triangles=4200)
    w.scarf((.016, .016, .018), .63, 0, veil=True, pin=False, amp=1.1)
    w.shoulder_bag((.05, .025, .02))


PEOPLE = {
    "office_man": dict(height=1.67, age=34, seed=1, girth=1.0, belly=.25, dress=office_man,
                       face=dict(moustache=1.0, stubble=.35, skin=(.40, .235, .145))),
    "manager": dict(height=1.64, age=52, seed=2, girth=1.10, belly=1.0, dress=manager, look=dict(glasses=True),
                    face=dict(weight=.8, hair="thin", grey=.35, stubble=.18, nose=1.1, nose_wide=1.12, skin=(.36, .205, .125))),
    "checked": dict(height=1.70, age=43, seed=3, girth=1.05, belly=.7, dress=checked,
                    face=dict(weight=.35, hair="short", grey=.12, beard=.8, beard_long=.18, moustache=.6, nose_wide=1.08, chin=.2, skin=(.30, .165, .095))),
    "student": dict(height=1.73, age=20, seed=4, girth=.90, shoulders=.98, dress=student,
                    face=dict(weight=-.6, hair="full", stubble=.06, nose_wide=1.08, nose=.95, long=1.02, lips=1.1, skin=(.34, .19, .112))),
    "polo": dict(height=1.62, age=27, seed=5, girth=.96, dress=polo,
                 face=dict(weight=-.1, hair="crop", stubble=.45, nose=.85, nose_wide=1.18, jaw=1.08, lips=1.15, skin=(.27, .145, .083))),
    "elder": dict(height=1.62, age=67, seed=6, girth=.98, belly=.4, dress=elder,
                  face=dict(weight=-.2, hair="thin", grey=.95, beard=1.0, beard_long=.9, moustache=.4, nose=1.15, nose_wide=1.1, brow=1.1, skin=(.35, .20, .125))),
    "young_panjabi": dict(height=1.69, age=25, seed=7, girth=.95, dress=young_panjabi,
                          face=dict(weight=-.25, hair="short", beard=.7, beard_long=.10, nose=1.05, nose_wide=.95, bridge=.5, skin=(.44, .27, .175))),
    "saree": dict(height=1.55, woman=True, age=38, seed=8, girth=1.04, belly=.3, dress=saree,
                  face=dict(hair="bun", kajal=.6, lipstick=.45, tip=True, weight=.35, nose=.8, nose_wide=.95, eye_open=1.08, long=.97, skin=(.42, .25, .155))),
    "saree_elder": dict(height=1.50, woman=True, age=64, seed=9, girth=1.06, belly=.5, dress=saree_elder,
                        face=dict(hair="bun", grey=.75, weight=.4, nose=.95, nose_wide=1.12, long=.96, skin=(.33, .185, .115))),
    "kameez": dict(height=1.56, woman=True, age=29, seed=10, girth=.98, dress=kameez,
                   face=dict(hair="braid", kajal=.7, lipstick=.35, nose=.75, nose_wide=.9, eye_open=1.12, jaw=.95, long=.96, skin=(.46, .285, .185))),
    "hijab": dict(height=1.54, woman=True, age=31, seed=11, girth=1.0, dress=hijab, look=dict(cover=True),
                  face=dict(hair="bun", kajal=.4, lipstick=.2, nose=.85, nose_wide=.98, weight=.25, eye_open=1.05, long=.97, skin=(.40, .235, .145))),
    "student_girl": dict(height=1.57, woman=True, age=20, seed=12, girth=.90, dress=student_girl, look=dict(glasses=True),
                         face=dict(hair="tail", kajal=.3, nose=.75, nose_wide=1.0, weight=-.2, eye_open=1.1, jaw=.93, long=.95, lips=1.08, skin=(.35, .20, .12))),
    "burqa": dict(height=1.56, woman=True, age=42, seed=13, girth=1.05, belly=.2, dress=burqa, look=dict(cover=True),
                  face=dict(hair="bun", weight=.45, nose=.9, nose_wide=1.05, long=.98, skin=(.37, .215, .135))),
    "niqab": dict(height=1.53, woman=True, age=30, seed=14, girth=1.0, dress=niqab, look=dict(cover=True),
                  face=dict(hair="bun", kajal=.5, eye_open=1.05, nose=.8, skin=(.43, .265, .17))),
}
