"""The night garden: creatures and plants that give off light of their own."""
import math
import numpy as np
from kit import *

W = light


def jelly():
    around, poses = 64, 16
    rng = np.random.default_rng(3)
    lobes = 16

    def bell(phase):
        # A quick squeeze, then a slow opening. The rim follows late.
        def squeeze(t):
            t = np.mod(t, 1)
            return smooth(0, 0.26, t) * (1 - smooth(0.26, 0.95, t))

        def outer(u, v):
            a, c = v * TAU, squeeze(phase - u * 0.10)
            th = u * 1.95
            r = 0.52 * np.sin(np.minimum(th, 1.62)) * (1 + 0.04 * np.sin(th * 2))
            r = r * (1 - 0.30 * c * smooth(0.25, 1, u)) * (1 - 0.10 * smooth(0.83, 1, u))
            z = 0.40 * np.cos(th) * (1 + 0.22 * c) - 0.05 * c * u
            flap = np.cos(a * lobes) * smooth(0.72, 1, u)
            z = z - 0.030 * flap
            r = r * (1 + 0.020 * flap) * (1 + 0.012 * np.cos(a * lobes) * smooth(0.2, 0.7, u))
            return r * np.cos(a), r * np.sin(a), z

        def inner(u, v):
            a, c = v * TAU, squeeze(phase - u * 0.10)
            th = u * 1.95
            r = 0.44 * np.sin(np.minimum(th, 1.62)) * (1 - 0.30 * c * smooth(0.25, 1, u)) + 0.05 * smooth(0.6, 1, u)
            z = 0.27 * np.cos(th) * (1 + 0.22 * c) - 0.04 * c * u - 0.02 - 0.006 * u
            return r * np.cos(a), r * np.sin(a), z

        rim = np.arange(48) / 48 * TAU
        c = squeeze(phase - 0.10)
        edge = np.stack([0.475 * (1 - 0.30 * c) * np.cos(rim), 0.475 * (1 - 0.30 * c) * np.sin(rim), np.full(48, -0.145 - 0.04 * c)], 1)
        return outer, inner, edge, c

    outer, inner, _, _ = bell(0)
    canal = lambda u, v: np.exp(-((np.abs(np.mod(v * lobes, 1) - 0.5) * 2) / 0.10) ** 2) * smooth(0.10, 0.35, u) * (1 - 0.6 * smooth(0.6, 0.9, u)) * 0.55
    dots = lambda u, v: np.exp(-((u - 0.955) / 0.022) ** 2) * (0.25 + 0.75 * np.exp(-((np.abs(np.mod(v * lobes + 0.5, 1) - 0.5) * 2) / 0.35) ** 2))
    speck = lambda u, v: 0.55 * (fbm(np.stack([np.cos(v * TAU) * 6 * u, np.sin(v * TAU) * 6 * u, u * 0 + 3], -1), 2) > 0.52) * smooth(0.0, 0.2, u) * (1 - smooth(0.6, 0.8, u))
    def tone(u, v):
        k = smooth(0.0, 1.0, u)[..., None]
        c = mix(W(0xf3dcff), W(0x7fb6ff), k)
        return c[..., 0], c[..., 1], c[..., 2]
    threads = 40
    seeds = [(rng.uniform(0, TAU), rng.uniform(0.75, 1.5), rng.uniform(0.7, 1.25), rng.uniform(0, 1)) for _ in range(threads)]
    arms = 5

    def build(phase):
        outer, inner, _, c = bell(phase)
        parts = [sheet(outer, 34, around, 0, wrap_v=True, color=tone, glow=lambda u, v: np.clip(canal(u, v) + dots(u, v) + speck(u, v), 0, 1)),
                 sheet(inner, 20, 48, 0, wrap_v=True, color=lambda u, v: (u * 0 + 0.75, u * 0 + 0.55, u * 0 + 1.0), glow=lambda u, v: 0.10 * smooth(0.3, 0, u))]
        # Four rings of light under the crown.
        for k in range(4):
            a = np.linspace(-2.6, 2.6, 34)
            x, y = 0.135 + 0.085 * np.cos(a), 0.100 * np.sin(a)
            path = np.stack([x, y, 0.185 + 0.045 * np.cos(a) + 0.03 * c - 0.9 * (x * x + y * y)], 1)
            h = tube(path, 0.0115 * np.cos(a / 2.6 * 1.2), 8, material=1, color=W(0xffb7e6), glow=0.55)
            parts.append(h.turn(k * TAU / 4 + 0.4))
        # Ruffled arms from the middle.
        for k in range(arms):
            w = k * TAU / arms

            def arm(u, v, w=w, k=k):
                swing = 0.10 * u ** 1.4 * np.sin(TAU * (phase - u * 0.8) + k * 1.9)
                lean = 0.05 + 0.10 * u + swing
                z = 0.10 - 1.15 * u - 0.05 * np.sin(TAU * phase) * u
                wide = 0.085 * np.sin(np.clip(u * 1.05 + 0.10, 0, 1) * math.pi) ** 0.7 * (1 - 0.55 * u)
                fold = np.sin(u * 46 + v * 5 + k + 1.5 * np.sin(TAU * (phase - u))) * 0.030 * (np.abs(v - 0.5) * 2) ** 1.5 * (1 - 0.4 * u)
                s = (v - 0.5) * 2 * wide
                x, y = lean + fold, s
                return x * np.cos(w) - y * np.sin(w), x * np.sin(w) + y * np.cos(w), z + 0.25 * fold
            parts.append(sheet(arm, 62, 9, 2, color=lambda u, v: tuple(mix(W(0xffd9f2), W(0xa58bff), u[..., None])[..., i] for i in range(3)),
                               glow=lambda u, v: np.clip((np.abs(v - 0.5) * 2) ** 3 * 0.85 * (1 - 0.7 * u) + 0.06, 0, 1), thin=1.0))
        # Threads that hang from the rim and drag behind it.
        for k, (p, long, thick, d) in enumerate(seeds):
            a = k * TAU / threads
            u = np.linspace(0, 1, 34)
            c0 = c
            r = 0.475 * (1 - 0.30 * c0 * (1 - smooth(0, 0.5, u))) - 0.05 * smooth(0, 0.3, u)
            sway = 0.075 * u ** 1.2 * np.sin(TAU * (phase - u * 1.1) + p) + 0.045 * u * np.sin(TAU * (2 * phase - u * 2.3) + p * 2)
            side = 0.060 * u ** 1.2 * np.cos(TAU * (phase - u * 1.0) + p * 1.7)
            x, y, z = r + sway, side, -0.14 - 0.04 * c0 * (1 - u) - long * u - 0.03 * np.sin(TAU * (phase - u)) * u
            path = np.stack([x * np.cos(a) - y * np.sin(a), x * np.sin(a) + y * np.cos(a), z], 1)
            beads = np.exp(-((np.mod(u * 15 + d, 1) - 0.5) / 0.17) ** 2)
            parts.append(tube(path, (0.0045 + 0.0035 * beads) * thick * (1 - 0.75 * u), 5, material=3, color=W(0x9fd2ff), glow=np.clip(0.30 * (1 - u) + 0.75 * beads * (1 - 0.6 * u), 0, 1)))
        return join(parts)

    mats = [paint("Bell", rough=0.12, glass=True, alpha=0.62, glow=0x9ecbff, strength=0.25),
            paint("Rings", rough=0.35, skin=0xff9be0, thin=0.9, glow=0xffa6e8, strength=0.7),
            paint("Arms", rough=0.4, skin=0xd9a8ff, thin=0.9, glow=0xe2b0ff, strength=0.25),
            paint("Threads", rough=0.3, skin=0x9fd2ff, thin=0.7, glow=0x8fd0ff, strength=0.35)]
    first = build(0)
    ob = place("Jellyfish", first, mats)
    move(ob, [build(i / poses).points for i in range(poses)], 2.4)
    return {"title": "Jellyfish", "poses": poses}


def ray():
    poses, nu, nv = 16, 73, 27

    def wing(phase, side):
        def f(u, v):
            s = u * 2 - 1
            w = np.abs(s)
            # Outline: the front edge sweeps back, the rear one curves in.
            front = 0.50 - 0.52 * w ** 1.35 - 0.10 * smooth(0.75, 1, w) + 0.05 * np.exp(-((w - 0.14) / 0.07) ** 2)
            back = -0.52 + 0.40 * w ** 0.75 + 0.02 * w - 0.24 * smooth(0.80, 1.0, w)
            y = mix(front, np.minimum(back, front - 0.004), v)
            chord = np.maximum(front - back, 0)
            t = np.clip(v, 0, 1)
            thick = 0.17 * np.exp(-(w / 0.20) ** 2) + 0.055 * (1 - w) ** 0.8
            foil = 2.6 * (0.30 * np.sqrt(t) - 0.13 * t - 0.35 * t ** 2 + 0.28 * t ** 3 - 0.10 * t ** 4) * np.sqrt(np.clip(chord * 1.6, 0, 1))
            z = side * thick * foil * (0.62 if side < 0 else 1)
            beat = 0.40 * w ** 1.6 * np.sin(TAU * (phase - 0.20 * w - 0.10 * (0.5 - y))) + 0.05 * w ** 1.3
            x = s * 0.98 * np.cos(0.55 * w ** 1.3 * np.abs(np.sin(TAU * (phase - 0.2 * w)))) 
            return x, y, z + beat
        return f

    def marks(u, v):
        s = u * 2 - 1
        w = np.abs(s)
        edge = np.exp(-((v - 0.085) / 0.030) ** 2) * smooth(0.10, 0.25, w)
        ribs = np.exp(-((np.abs(np.mod(w * 9 + v * 1.1, 1) - 0.5) * 2) / 0.16) ** 2) * smooth(0.18, 0.4, w) * smooth(0.14, 0.3, v) * (1 - smooth(0.55, 0.92, v))
        spots = (fbm(np.stack([w * 13, v * 11, 0 * w + np.sign(s)], -1), 1) > 0.55) * (1 - smooth(0.25, 0.6, w)) * smooth(0.15, 0.3, v)
        line = np.exp(-(w / 0.016) ** 2) * (0.4 + 0.6 * (np.mod(v * 16, 1) > 0.5))
        return np.clip(0.9 * edge + 0.55 * ribs + 0.75 * spots + line, 0, 1)

    def back(u, v):
        w = np.abs(u * 2 - 1)
        n = fbm(np.stack([w * 5, v * 5, w * 0], -1), 3)
        c = mix(W(0x141b46), W(0x2f2a78), np.clip(0.5 + 0.5 * n + 0.4 * w, 0, 1)[..., None])
        return c[..., 0], c[..., 1], c[..., 2]

    def build(phase):
        top, low = wing(phase, 1), wing(phase, -1)
        a = sheet(top, nu, nv, 0, color=back, glow=marks)
        b = sheet(low, nu, nv, 1, color=lambda u, v: (u * 0 + 0.55, u * 0 + 0.62, u * 0 + 0.85), glow=lambda u, v: 0.10 * np.exp(-((v - 0.05) / 0.05) ** 2))
        a.faces = [tuple(reversed(f)) for f in a.faces]
        parts = [a, b]
        lift = 0.0
        for side in (-1, 1):
            u = np.linspace(0, 1, 16)
            path = np.stack([side * (0.135 + 0.035 * np.sin(u * 2.4)), 0.50 + 0.22 * u, 0.012 - 0.07 * u ** 2 + 0.02 * np.sin(TAU * phase) * u], 1)
            parts.append(tube(path, 0.040 * (1 - 0.72 * u) + 0.004, 10, flat=0.45, material=0, color=W(0x232a66), glow=np.clip(u * 1.2 - 0.3, 0, 0.8)))
        u = np.linspace(0, 1, 46)
        path = np.stack([0.09 * u ** 1.4 * np.sin(TAU * (phase - u * 1.1)), -0.46 - 1.15 * u, 0.012 + 0.10 * u ** 1.2 * np.sin(TAU * (phase - u * 0.9) - 0.7)], 1)
        parts.append(tube(path, 0.020 * (1 - u) ** 0.8 + 0.0022, 7, material=0, color=W(0x1c2150), glow=np.clip(np.exp(-((np.mod(u * 13, 1) - 0.5) / 0.14) ** 2), 0, 1)))
        for side in (-1, 1):
            parts.append(ball(0.018, 1, 2, color=W(0x0a0a18), glow=0).move(side * 0.172, 0.40, 0.045))
        return join(parts)

    mats = [paint("Back", closed=True, rough=0.28, coat=0.9, glow=0x7cd8ff, strength=0.5, skin=0x4a6bff, thin=0.25),
            paint("Belly", closed=True, rough=0.4, coat=0.5, glow=0xa0c8ff, strength=0.2, skin=0xb8c8ff, thin=0.4),
            paint("Eyes", closed=True, rough=0.05, coat=1)]
    ob = place("Manta", build(0), mats)
    move(ob, [build(i / poses).points for i in range(poses)], 2.6)
    return {"title": "Manta Ray", "poses": poses}


def leaf(length, wide, bend, twist=0.0, fold=0.35, n=22, m=7, tip=1.6):
    """One long blade from the origin, up and over towards +x."""
    u = np.linspace(0, 1, n)
    angle = math.pi / 2 - bend * u ** 1.3
    step = length / (n - 1)
    x = np.concatenate([[0], np.cumsum(np.cos(angle[:-1]) * step)])
    z = np.concatenate([[0], np.cumsum(np.sin(angle[:-1]) * step)])
    w = wide * np.sin(np.clip(u * 0.93 + 0.07, 0, 1) ** 0.75 * math.pi) ** 0.8 * (1 - u ** (tip * 3)) + 0.0015

    def f(uu, vv):
        i = np.round(uu * (n - 1)).astype(int)
        s = (vv - 0.5) * 2
        a = angle[i]
        across, up = s * w[i], fold * np.abs(s) * w[i] + 0.004 * np.sin(uu * 25)
        t = twist * uu
        ax, au = across * np.cos(t) - up * np.sin(t), across * np.sin(t) + up * np.cos(t)
        return x[i] - np.sin(a) * au, ax, z[i] + np.cos(a) * au
    return f, n, m


def blade(length, wide, bend, tone0, tone1, material=0, twist=0.0, glow=0.0, **k):
    f, n, m = leaf(length, wide, bend, twist, **k)
    c0, c1 = W(tone0), W(tone1)

    def color(u, v):
        vein = np.exp(-((v - 0.5) / 0.05) ** 2)[..., None]
        ribs = (0.5 + 0.5 * np.cos((np.abs(v - 0.5) * 9 + u * 26)))[..., None]
        c = mix(c0, c1, u[..., None]) * (0.86 + 0.20 * ribs) * (1 + 0.5 * vein)
        return c[..., 0], c[..., 1], c[..., 2]
    return sheet(f, n, m, material, color=color, thin=1.0, glow=lambda u, v: glow * np.exp(-((v - 0.5) / 0.07) ** 2) * (1 - 0.5 * u))


def bulb(size, material_shell, material_core, seed=0.0):
    """A pod like a drop of light, hanging down from the origin."""
    u = np.linspace(0, 1, 26)
    r = size * (np.sin(u ** 0.72 * math.pi) ** 0.78) * (0.62 + 0.38 * u) + 0.0008
    z = -size * 2.35 * u
    ribs = lambda r, z, w, v: (r * (1 + 0.045 * np.cos(w * 7) * np.sin(v * math.pi)), z)
    shell = lathe(np.stack([r, z], 1), 42, material_shell, wave=ribs, color=mix(W(0xfff3d8), W(0xffffff), u[:, None]), glow=0.30 + 0.45 * np.exp(-((u - 0.62) / 0.25) ** 2), thin=1.0)
    core = ball(size * 0.34, 2, material_core, glow=1, color=1).scale(1, 1, 1.55).move(0, 0, -size * 1.40)
    calyx = []
    for k in range(5):
        def sepal(p, q):
            s, long = (q - 0.5) * 2, size * 1.15
            wide = size * 0.42 * np.sin(np.clip(p * 0.86 + 0.14, 0, 1) * math.pi) ** 0.8
            out = size * (0.16 + 0.98 * np.sin(np.clip(p ** 0.72, 0, 1) * 1.55)) + size * 0.45 * p ** 4 - 0.10 * size * s * s
            return out, s * wide, -long * p ** 1.1 + size * 0.10 + 0.55 * size * p ** 5
        calyx.append(sheet(sepal, 12, 7, 0, color=lambda p, q: tuple(mix(W(0x1d4a4a), W(0x6f4a9c), p[..., None])[..., i] for i in range(3)), glow=0).turn(k * TAU / 5 + seed))
    return [shell, core] + calyx


def lantern():
    rng = np.random.default_rng(11)
    parts = []
    stem = spline([(0, 0, 0), (0.02, 0, 0.45), (0.09, 0.02, 0.95), (0.27, 0.03, 1.36), (0.55, 0.02, 1.52), (0.80, 0.0, 1.40), (0.93, -0.01, 1.20)], 60)
    u = np.linspace(0, 1, 60)
    parts.append(tube(stem, 0.030 * (1 - u) ** 0.7 + 0.006, 10, material=0, color=mix(W(0x17403f), W(0x7a53a8), u[:, None]), glow=0, thin=0.6))
    for i, (at, size, side) in enumerate([(0.62, 0.060, 1), (0.71, 0.070, -1), (0.80, 0.080, 1), (0.89, 0.088, -1), (1.0, 0.115, 0)]):
        k = int(at * 59)
        p = stem[k]
        hang = 0.13 + 0.05 * rng.random() if side else 0.02
        end = p + np.array([0.015, side * 0.10, -hang])
        path = spline([p, p + [0.01, side * 0.07, 0.015], end + [0, 0, 0.05], end], 14)
        parts.append(tube(path, 0.0055, 6, material=0, color=W(0x6a4a98), glow=0))
        for c in bulb(size, 1, 2, rng.random()):
            c.along[:] = i / 4
            parts.append(c.move(*end))
    for k in range(9):
        a, l = k * TAU / 9 + rng.uniform(-0.25, 0.25), rng.uniform(0.42, 0.78)
        parts.append(blade(l, l * 0.085, rng.uniform(1.1, 2.1), 0x0d3436, 0x2f8a7c, 0, rng.uniform(-0.6, 0.6)).turn(a).move(0.02 * math.cos(a), 0.02 * math.sin(a), 0))
    mats = [paint("Stem and leaves", rough=0.42, coat=0.25, skin=0x5ad0a0, thin=0.55),
            paint("Lantern", rough=0.25, coat=0.5, skin=0xffd9a8, thin=1.0, glow=0xffffff, strength=0.05, played=1),
            paint("Flame", closed=True, rough=0.5, glow=0xffffff, strength=0.6, played=0.8)]
    place("Lantern", join(parts), mats)
    return {"title": "Lantern Plant"}


def fern():
    poses = 14
    rng = np.random.default_rng(5)
    fronds = [(1.30, 0.0, 0.0, 1.0), (0.98, 2.2, 0.18, 0.85), (0.78, 4.1, -0.12, 0.75)]

    def frond(length, open_, seed, thick):
        n = 90
        s = np.linspace(0, 1, n)
        # Straight below, wound up like a snail shell above.
        wound = mix(15.5, 3.4, open_)
        bend = 0.30 + mix(0.1, 0.5, open_) * s + wound * smooth(mix(0.42, 0.52, open_), 1.0, s) ** 1.7
        theta = math.pi / 2 + 0.22 * np.sin(s * 3 + seed) - np.cumsum(bend) / n * 1.9
        step = length / n * (1 - 0.35 * smooth(0.5, 1, s))
        x, z = np.cumsum(np.cos(theta) * step), np.cumsum(np.sin(theta) * step)
        path = np.stack([x - x[0], 0.012 * np.sin(s * 9 + seed), z - z[0]], 1)
        r = thick * (0.021 * (1 - s) ** 0.75 + 0.0035)
        parts = [tube(path, r, 9, material=0, color=mix(W(0x12484a), W(0x7fd8a0), smooth(0.2, 1, s)[:, None]), glow=0)]
        t, a, b = frames(path)
        normal = np.stack([-t[:, 2], 0 * s, t[:, 0]], 1)
        # Leaflets in pairs, wound up with the stem.
        for k in range(14, n - 3, 3):
            u = s[k]
            long = thick * 0.215 * math.sin(min(1, (u - 0.10) / 0.55) * math.pi / 2) * (1 - 0.86 * smooth(0.40, 1.0, u)) + 0.010
            for side in (-1, 1):
                def leaflet(p, q, k=k, side=side, long=long):
                    w = long * 0.115 * np.sin(np.clip(p * 0.9 + 0.1, 0, 1) * math.pi) ** 0.7 * (1 + 0.35 * np.cos(p * 22) * (1 - p))
                    q = (q - 0.5) * 2
                    curl = (1 - open_ * 0.6) * 1.5 * p
                    out = long * np.sin(curl) / max(0.3, (1 - open_ * 0.6) * 1.5) if True else 0
                    rise = long * (1 - np.cos(curl)) / max(0.3, (1 - open_ * 0.6) * 1.5)
                    base = path[k][:, None, None] if False else path[k]
                    d = np.multiply.outer(q * w + 0.25 * long * p, t[k]) + np.multiply.outer(side * (out + r[k] * 0.6), np.array([0, 1.0, 0])) + np.multiply.outer(rise * 0.7 + 0.10 * np.abs(q) * w, normal[k])
                    d = d + base
                    return d[..., 0], d[..., 1], d[..., 2]
                c = mix(W(0x1c6b58), W(0xa0f0b0), smooth(0.3, 1, u))
                parts.append(sheet(leaflet, 9, 3, 1, color=c, glow=0, thin=1.0))
                parts[-1].along[:] = u
        # Beads of light on the outside of the curl.
        for k in range(26, n - 1, 3):
            u = s[k]
            size = thick * 0.0115 * (1.15 - 0.62 * u) * smooth(0.22, 0.4, u) + 0.0022
            parts.append(ball(size, 1, 2, color=1, glow=1).move(*(path[k] + normal[k] * (r[k] + size * 1.25))))
            parts[-1].along[:] = u
        return join(parts)

    def build(o):
        return join([frond(l, o, seed, thick).turn(seed * 0.4, "y").turn(turn).move(0.05 * math.cos(turn), 0.05 * math.sin(turn), 0) for (l, turn, seed, thick) in fronds])

    mats = [paint("Stalk", rough=0.45, coat=0.3, skin=0x7fe0a0, thin=0.5), paint("Leaflets", rough=0.5, skin=0x9cf0a8, thin=0.9),
            paint("Beads", closed=True, rough=0.15, coat=1, skin=0xffffff, thin=1, glow=0xffffff, strength=0.25, played=0.7)]
    ob = place("Fern", build(0), mats)
    # It opens on the way there and closes on the way back, so the poses meet.
    move(ob, [build(0.5 - 0.5 * math.cos(TAU * i / poses)).points for i in range(poses)], 2)
    return {"title": "Fern", "poses": poses}


def caps():
    rng = np.random.default_rng(21)
    parts = []

    def one(at, tall, wide, lean, seed):
        out = []
        stem = spline([(0, 0, -0.02), (lean * 0.15, 0, tall * 0.35), (lean * 0.55, 0.01, tall * 0.72), (lean, 0, tall)], 26)
        u = np.linspace(0, 1, 26)
        r = wide * (0.17 - 0.06 * np.sin(u * math.pi) + 0.09 * (1 - u) ** 3 + 0.02 * u)
        out.append(tube(stem, r, 16, material=0, color=mix(W(0xcfc3e8), W(0xf6e9ff), u[:, None]) * (0.9 + 0.1 * np.sin(u * 60))[:, None], glow=0.05 * smooth(0.6, 1, u), thin=1.0))
        # The top: a dome whose edge rolls in a little.
        v = np.linspace(0, 1, 30)
        th = v * 1.86
        prof = np.stack([wide * np.sin(np.minimum(th, 1.72)) * (1 + 0.05 * smooth(0.7, 1, v)), wide * 0.66 * np.cos(th) + wide * 0.06], 1)
        prof[0, 0] = 0.0006
        wob = lambda r, z, w, v: (r * (1 + 0.030 * np.sin(w * 3 + seed) * v + 0.016 * np.sin(w * 7 + seed * 2) * v), z + wide * 0.035 * np.sin(w * 2 + seed) * v ** 2)
        top = lathe(prof, 60, 1, wave=wob, thin=1.0)
        p = top.points / wide
        low = smooth(0.70, 0.0, p[:, 2])[:, None]
        top.color = mix(W(0x2c1470), W(0xb060e8), low) * (0.88 + 0.22 * fbm(np.stack([p[:, 0] * 3, p[:, 1] * 3, p[:, 2] * 9], 1), 3))[:, None]
        top.glow = 0.10 * smooth(0.30, 0.0, p[:, 2]) + 0.35 * smooth(0.06, -0.02, p[:, 2])
        n = top.normals()
        taken = []
        for _ in range(400):
            if len(taken) >= 30:
                break
            i = int(rng.random() * len(p))
            size = wide * rng.uniform(0.022, 0.062) * (1.0 - 0.35 * (1 - p[i, 2]))
            if p[i, 2] < 0.10 or any(np.linalg.norm(top.points[i] - q) < (size + r) * 1.35 for q, r in taken):
                continue
            taken.append((top.points[i], size))
            wart = ball(size, 1, 3, color=W(0xfff4ff), glow=0.9)
            side = unit(np.cross(n[i], [0.3, 0.9, 0.1]))
            m = np.stack([side, np.cross(n[i], side), n[i] * 0.42])
            wart.points = (wart.points * (1 + 0.10 * noise(wart.points * 60 / size * wide, 2))[:, None]) @ m
            out.append(wart.move(*(top.points[i] + stem[-1])))
        out.append(top.move(*stem[-1]))
        # Gills: thin walls of light under the cap.
        for k in range(44):
            def gill(p, q, k=k):
                rad = wide * mix(0.13, 0.965, p)
                roof = wide * (0.66 * np.cos(np.arcsin(np.clip(p * 0.93 + 0.05, 0, 0.985))) + 0.045)
                deep = wide * (0.26 * np.sin(np.clip(p * 0.92 + 0.08, 0, 1) * math.pi) ** 0.6 + 0.012) * (0.72 if k % 2 else 1.0)
                return rad, rad * 0, np.minimum(roof - 0.004, wide * 0.42) - q * deep * 1.0 - wide * 0.30 * p ** 3
            out.append(sheet(gill, 12, 4, 2, color=W(0xffe3f6), glow=lambda p, q: 0.45 + 0.55 * q, thin=1.0).turn(k * TAU / 44 + seed).move(*stem[-1]))
        v = np.linspace(0, 1, 9)
        skirt = np.stack([wide * (0.14 + 0.19 * v ** 0.8), tall * 0.70 - wide * 0.20 * v ** 1.6], 1)
        out.append(lathe(skirt, 36, 0, wave=lambda r, z, w, v: (r * (1 + 0.10 * np.sin(w * 9) * v), z + wide * 0.03 * np.sin(w * 9 + 1) * v), color=W(0xefe2ff), glow=0.05, thin=1.0).move(lean * 0.52, 0.005, 0))
        c = join(out)
        c.along[:] = tall
        return c.turn(seed * 2.4).move(*at)

    for at, tall, wide, lean, seed in [((0, 0, 0), 0.92, 0.36, 0.06, 0.3), ((0.34, 0.16, 0), 0.60, 0.235, 0.09, 1.7), ((-0.33, 0.20, 0), 0.50, 0.20, 0.08, 2.9),
                                       ((0.13, -0.33, 0), 0.38, 0.165, 0.07, 4.1), ((-0.19, -0.27, 0), 0.24, 0.10, 0.03, 5.2), ((0.44, -0.12, 0), 0.20, 0.085, 0.03, 0.9)]:
        parts.append(one(at, tall, wide, lean, seed))
    mats = [paint("Flesh", rough=0.5, skin=0xffd0f0, thin=0.9), paint("Cap", rough=0.30, coat=0.7, skin=0xd070ff, thin=0.75, glow=0xffffff, strength=0.03, played=0.8),
            paint("Gills", rough=0.6, skin=0xffb0e8, thin=1.0, glow=0xffffff, strength=0.10, played=0.9),
            paint("Dots", closed=True, rough=0.4, coat=0.4, skin=0xffd8ff, thin=1.0, glow=0xffffff, strength=0.08, played=0.9)]
    place("Mushrooms", join(parts), mats)
    return {"title": "Mushrooms"}


def lotus():
    poses = 14
    rings = [(9, 0.60, 0.185, (0.60, 1.26), 0.00, 0x4a1f9a, 0xff9fdc), (8, 0.56, 0.170, (0.48, 1.02), 0.35, 0x6a2fb8, 0xffb8e6), (7, 0.49, 0.150, (0.34, 0.80), 0.10, 0x9a4fd0, 0xffcdee), (5, 0.36, 0.105, (0.20, 0.60), 0.60, 0xc880e0, 0xffe6f8)]

    def build(o):
        parts = []
        for r, (count, long, wide, (shut, wide_open), offset, c0, c1) in enumerate(rings):
            for k in range(count):
                own = float(smooth(0.13 * r + 0.018 * (k % 3), 0.58 + 0.14 * r, o))
                lean = mix(shut, wide_open, own) + 0.05 * math.sin(k * 2.4 + r)

                def petal(p, q, lean=lean, long=long, wide=wide, r=r, o=own):
                    s = (q - 0.5) * 2
                    w = wide * np.sin(np.clip(p * 0.90 + 0.10, 0, 1) ** 0.85 * math.pi) ** 0.62 * (1 - 0.22 * p)
                    a = lean * (1 - (1 - o) * 1.12 * p ** 1.1) + 0.30 * o * p ** 2 * (0.6 - 0.2 * r)
                    x, z = long * p * np.sin(a), long * p * np.cos(a)
                    cup = (0.42 - 0.12 * o) * s * s * w
                    return 0.055 + x - cup * np.cos(a), s * w, z + cup * np.sin(a)
                parts.append(sheet(petal, 17, 9, 0, color=lambda p, q, c0=c0, c1=c1: tuple((mix(W(c0), W(c1), smooth(0.0, 0.85, p)[..., None]) * (0.93 + 0.10 * np.cos((q - 0.5) * 60))[..., None])[..., i] for i in range(3)),
                                   glow=lambda p, q: 0.16 * smooth(0.55, 0.0, p) + 0.16 * smooth(0.90, 1, np.abs(q - 0.5) * 2) * smooth(0.1, 0.4, p), thin=1.0).turn(k * TAU / count + offset))
        pod = lathe([(0.0005, 0.135), (0.050, 0.137), (0.072, 0.125), (0.066, 0.06), (0.03, 0.0)], 30, 1, color=W(0xffc845), glow=0.85)
        parts.append(pod)
        for k in range(46):
            a, t = k * 2.39996, 0.10 + 0.42 * o * ((k % 5) / 5 + 0.3)
            h = 0.17 + 0.05 * ((k * 7) % 5) / 5
            u = np.linspace(0, 1, 6)
            path = np.stack([0.070 + h * u * np.sin(t * (0.4 + u)), 0 * u, 0.045 + h * u * np.cos(t * (0.4 + u))], 1)
            parts.append(tube(path, 0.0032, 4, material=1, color=W(0xffb840), glow=0.6).turn(a))
            end = path[-1]
            parts.append(ball(0.0085, 1, 2, color=1, glow=1).scale(1, 1, 1.7).move(*end).turn(a))
        return join(parts)

    mats = [paint("Petals", rough=0.38, coat=0.25, skin=0xff9fdc, thin=1.0, glow=0xffffff, strength=0.03, played=0.8), paint("Pod", rough=0.5, skin=0xffc850, thin=0.6, glow=0xffb030, strength=0.6, played=0.75),
            paint("Pollen", closed=True, rough=0.4, glow=0xffd060, strength=1.4, played=0.8)]
    ob = place("Lotus", build(0), mats)
    move(ob, [build(0.5 - 0.5 * math.cos(TAU * i / poses)).points for i in range(poses)], 2)
    return {"title": "Lotus", "poses": poses}


def pads():
    rng = np.random.default_rng(31)
    parts = []
    for i, (x, y, r, turn) in enumerate([(0, 0, 0.42, 0.4), (0.62, 0.25, 0.27, 2.0), (-0.42, 0.52, 0.23, 4.0), (0.20, -0.60, 0.19, 5.2), (-0.58, -0.16, 0.14, 1.0), (0.78, -0.24, 0.11, 3.1)]):
        def pad(u, v, r=r):
            a = 0.16 + v * (TAU - 0.32)
            rad = r * u * (1 + 0.018 * np.sin(a * 11))
            up = 0.004 + r * 0.17 * smooth(0.90, 1.0, u) + 0.012 * r * np.cos(a * 22) * u ** 3 * (1 - smooth(0.9, 1, u))
            return rad * np.cos(a), rad * np.sin(a), up

        def tone(u, v):
            veins = np.exp(-((np.abs(np.mod(v * 22, 1) - 0.5) * 2) / (0.10 + 0.10 * (1 - u))) ** 2)
            n = fbm(np.stack([u * np.cos(v * TAU) * 4 + i, u * np.sin(v * TAU) * 4, u * 0], -1), 3)
            c = mix(W(0x0c3a34), W(0x1f6a4c), np.clip(0.5 + 0.5 * n, 0, 1)[..., None]) * (1 + 0.8 * veins * (1 - 0.5 * u))[..., None]
            c = mix(c, W(0x7a3a78), smooth(0.86, 1.0, u)[..., None] * 0.8)
            return c[..., 0], c[..., 1], c[..., 2]
        parts.append(sheet(pad, 22, 67, 0, color=tone, glow=lambda u, v: 0.8 * np.exp(-((u - 0.972) / 0.014) ** 2), thin=0.6).turn(turn).move(x, y, 0.001 * i))
    place("Lily Pads", join(parts), [paint("Pad", rough=0.32, coat=0.55, skin=0x60d090, thin=0.4)])
    return {"title": "Lily Pads"}


def reeds():
    rng = np.random.default_rng(41)
    parts = []
    for k in range(42):
        a, d = rng.uniform(0, TAU), 0.17 * math.sqrt(rng.random())
        l = rng.uniform(0.55, 1.35)
        parts.append(blade(l, rng.uniform(0.008, 0.014), rng.uniform(0.25, 1.15), 0x0c2f36, 0x3f8f86, 0, rng.uniform(-1.5, 1.5), n=16, m=3, fold=0.5).turn(rng.uniform(0, TAU)).move(d * math.cos(a), d * math.sin(a), 0))
        # Light runs up along them, a short one is reached sooner.
        parts[-1].glow[:] = 0.16
        parts[-1].along *= l / 1.6
    for k in range(9):
        a, d, h = rng.uniform(0, TAU), 0.13 * math.sqrt(rng.random()), rng.uniform(0.95, 1.55)
        lean = rng.uniform(0.02, 0.16)
        way = rng.uniform(0, TAU)
        u = np.linspace(0, 1, 16)
        path = np.stack([d * math.cos(a) + lean * u ** 2 * math.cos(way), d * math.sin(a) + lean * u ** 2 * math.sin(way), h * u], 1)
        parts.append(tube(path, 0.0055 * (1 - 0.4 * u), 6, material=0, color=W(0x2a6a66), glow=0.30))
        parts[-1].along *= h / 1.6
        v = np.linspace(0, 1, 14)
        head = np.stack([0.0165 * np.sin(np.clip(v, 0.01, 0.99) * math.pi) ** 0.35, 0.17 * v], 1)
        parts.append(lathe(head, 12, 1, color=mix(W(0xffd0a0), W(0xffffff), v[:, None]), glow=0.35 + 0.65 * v, thin=1.0).move(*path[-1]))
        parts[-1].along[:] = h / 1.6 + 0.02
    place("Reeds", join(parts), [paint("Blades", rough=0.5, skin=0x60d0b0, thin=0.8), paint("Seeds", closed=True, rough=0.6, skin=0xffd8a0, thin=1, glow=0xffffff, strength=0.08, played=0.9)])
    return {"title": "Reeds"}


def stone():
    rng = np.random.default_rng(51)
    b = ball(1.0, 5)
    p = b.points
    lump = 1 + 0.22 * fbm(p * 1.3, 4, 2) + 0.10 * (1 - np.abs(fbm(p * 2.4, 3, 5))) + 0.035 * fbm(p * 9, 3, 8)
    q = p * lump[:, None] * np.array([1, 0.92, 0.42])
    q[:, 2] = np.where(q[:, 2] > 0.20, 0.20 + (q[:, 2] - 0.20) * 0.45, q[:, 2])
    b.points = q
    n = b.normals()
    moss = smooth(0.45, 0.8, n[:, 2] + 0.28 * fbm(p * 3.2, 3, 11)) * smooth(-0.05, 0.08, q[:, 2])
    fuzz = 0.5 + 0.5 * noise(p * 34, 4)
    b.points = b.points + n * (moss * (0.030 + 0.030 * fuzz))[:, None]
    grey = mix(W(0x141925), W(0x3b4660), np.clip(0.5 + 0.6 * fbm(p * 5, 4, 3), 0, 1)[:, None])
    green = mix(W(0x0b3a33), W(0x4f9a5c), (fuzz * 0.8 + 0.1)[:, None])
    b.color = mix(grey, green, moss[:, None])
    b.thin = moss
    b.material = [0] * len(b.faces)
    parts = [b]
    top = [i for i in np.argsort(-moss)[:900]]
    for k in range(85):
        i = top[int(rng.random() * len(top))]
        l = rng.uniform(0.05, 0.16)
        parts.append(blade(l, 0.0055, rng.uniform(0.3, 1.6), 0x14523f, 0x7ac77a, 1, n=6, m=3).turn(rng.uniform(0, TAU)).move(*(b.points[i] - [0, 0, 0.01])))
    for k in range(26):
        i = top[int(rng.random() * len(top))]
        h = rng.uniform(0.04, 0.10)
        parts.append(tube(np.array([b.points[i], b.points[i] + [0.01, 0, h]]), 0.0016, 4, material=1, color=W(0x4b8f6a), glow=0))
        parts.append(ball(0.0085, 1, 2, glow=1, color=1).move(*(b.points[i] + [0.01, 0, h])))
        parts[-1].along[:] = k / 25
    place("Mossy Stone", join(parts), [paint("Stone and moss", rough=0.8, skin=0x70c080, thin=0.35), paint("Grass", rough=0.6, skin=0x90e0a0, thin=0.8),
                                       paint("Buds", closed=True, rough=0.4, glow=0xffffff, strength=0.35, played=0.7)])
    return {"title": "Mossy Stone"}


def bubble():
    place("Bubble", ball(0.5, 4, color=1, glow=0), [paint("Soap", rough=0.03, glass=True, alpha=0.55, film=380, corners=False)])
    return {"title": "Bubble"}


def planet():
    b = ball(1.0, 5)
    p = b.points
    warp = p + 0.055 * np.stack([fbm(p * 3.2, 4, k) for k in (1, 2, 3)], 1)
    bands = fbm(np.stack([warp[:, 0] * 0.35, warp[:, 1] * 0.35, warp[:, 2] * 5.5], 1), 5, 6, 0.6)
    storm = np.exp(-(np.linalg.norm(p - unit(np.array([0.55, -0.75, -0.30])), axis=1) / 0.20) ** 2)
    k = np.clip(0.5 + 0.75 * bands + 0.5 * storm, 0, 1)[:, None]
    b.color = mix(mix(W(0x5a3fa8), W(0xc084e8), smooth(0.1, 0.55, k)), W(0xffd9c8), smooth(0.55, 1.0, k))

    def ring(u, v):
        r = mix(1.32, 2.25, u)
        return r * np.cos(v * TAU), r * np.sin(v * TAU), r * 0

    def lines(u, v):
        k = 0.30 + 0.70 * np.clip(0.55 + 0.9 * noise(np.stack([u * 24, u * 0, u * 0], -1), 3) + 0.5 * noise(np.stack([u * 70, u * 0, u * 0], -1), 5), 0, 1)
        gap = 1 - 0.94 * np.exp(-((u - 0.62) / 0.030) ** 2)
        edge = smooth(0, 0.05, u) * smooth(1, 0.90, u)
        c = mix(W(0xffd8e8), W(0xa890ff), u[..., None]) * (k * gap * edge)[..., None]
        return c[..., 0], c[..., 1], c[..., 2]
    r = sheet(ring, 90, 160, 1, wrap_v=True, color=lines, glow=0)
    b = join([b, r])
    b.turn(0.42, "x").turn(0.30, "y")
    place("Ringed Planet", b, [paint("Clouds", closed=True, rough=0.85), paint("Rings", rough=0.9, alpha=0.75)])
    return {"title": "Ringed Planet"}


def moon():
    """A dark world with craters. The light behind it shows most of them at its edge."""
    b = ball(1.0, 5, glow=1)
    p = unit(b.points)
    rng = np.random.default_rng(12)
    high = 0.010 * fbm(p * 3.1, 5, 4) + 0.004 * fbm(p * 11.0, 3, 9)
    shade = 0.5 + 0.5 * np.clip(fbm(p * 1.4, 4, 21) * 1.5, -1, 1)
    for k in range(46):
        d, r = unit(rng.normal(size=3)), 0.05 + 0.26 * rng.random() ** 3
        x = np.linalg.norm(p - d, axis=1) / r
        high += r * (0.085 * np.exp(-((x - 1) / 0.16) ** 2) - 0.13 * smooth(0.98, 0.55, x))
        shade += 0.22 * np.exp(-((x - 1.05) / 0.25) ** 2) - 0.16 * smooth(0.95, 0.5, x)
    b.points = p * (1 + high[:, None])
    b.color = mix(W(0x2b2733), W(0x9c93a8), np.clip(shade, 0, 1)[:, None])
    place("Dark Moon", b, [paint("Rock", closed=True, rough=0.92)])
    return {"title": "Dark Moon"}


def arc():
    """One of the ten pieces of a ring with a radius of 1. Light runs along the groove
    in its face."""
    edge = [(-0.058, -0.014), (-0.050, -0.024), (-0.013, -0.024), (-0.008, -0.015), (0.008, -0.015), (0.013, -0.024), (0.050, -0.024), (0.058, -0.014)]
    edge = np.array(edge + [(x, -y) for x, y in reversed(edge)])
    lit = np.array([0, 0, 0, 1, 1, 0, 0, 0] * 2, float)
    n, span = 26, TAU / 10 - 0.050
    parts = []
    # Every side has corners of its own, which keeps the chamfers crisp.
    for i in range(len(edge)):
        j = (i + 1) % len(edge)

        def side(u, v, i=i, j=j):
            r, z = mix(edge[i][0], edge[j][0], v), mix(edge[i][1], edge[j][1], v)
            a = (u - 0.5) * span
            return (1 + r) * np.sin(a), z, (1 + r) * np.cos(a)
        glow = lit[i] * lit[j]
        parts.append(sheet(side, n, 2, 0, glow=glow, color=0.55 if glow else 1.0))
    for end in (-0.5, 0.5):
        a = end * span
        q = np.stack([(1 + edge[:, 0]) * math.sin(a), edge[:, 1], (1 + edge[:, 0]) * math.cos(a)], 1)
        k = len(q) // 2
        faces = [(i, i + 1, len(q) - 2 - i, len(q) - 1 - i) for i in range(k - 1)]
        parts.append(Clay(q, faces, 0, along=end + 0.5))
    # Fine marks between the groove and the rim, like on an old instrument.
    for i in range(1, 24):
        a, long = (i / 24 - 0.5) * span, 0.030 if i % 6 == 0 else 0.016
        for face in (-1, 1):
            w, z = 0.0016, face * 0.0246
            q = [((1 + r) * math.sin(a + t / (1 + r)), z, (1 + r) * math.cos(a + t / (1 + r))) for r, t in ((0.049, -w), (0.049, w), (0.049 - long, w), (0.049 - long, -w))]
            parts.append(Clay(q, [(0, 1, 2, 3)], 0, glow=0.55, along=i / 24, color=0.4))
    place("Ring Piece", join(parts), [paint("Dark Metal", base=0x6f6a80, metal=0.85, rough=0.26, corners=True)])
    return {"title": "Ring Piece"}


models = {f.__name__: f for f in (jelly, ray, lantern, fern, caps, lotus, pads, reeds, stone, bubble, planet, moon, arc)}
