# Vesper mark candidates: a hand-drawn line of sound whose loudest swing is a V.
# A stroke is a brush stamped along a smoothed line: its width follows a flat nib held at an angle and a pressure
# profile, so downstrokes are heavy, turns are light and ends taper. Output: SVG (circles in a 100x100 box) and
# a PIL raster for the pixel version.
import math, json, sys

NIB = math.radians(-55)

def catmull(pts, n=40):
    if len(pts) == 2:
        (x0, y0), (x1, y1) = pts
        return [(x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n) for i in range(n + 1)]
    P = [pts[0]] + pts + [pts[-1]]
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1], P[i], P[i + 1], P[i + 2]
        for j in range(n):
            t = j / n; t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * ((2 * p1[k]) + (-p0[k] + p2[k]) * t + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * t2
                                    + (-p0[k] + 3 * p1[k] - 3 * p2[k] + p3[k]) * t3) for k in (0, 1)))
    out.append(pts[-1])
    return out

def lerp_profile(profile, u):
    for (u0, p0), (u1, p1) in zip(profile, profile[1:]):
        if u0 <= u <= u1:
            return p0 + (p1 - p0) * ((u - u0) / (u1 - u0 or 1))
    return profile[-1][1]

def stamps(pts, width, profile=((0, 1), (1, 1)), mono=False, step=0.35, nib_lo=0.5):
    s = catmull(pts)
    L = [0.0]
    for i in range(1, len(s)): L.append(L[-1] + math.dist(s[i], s[i - 1]))
    total = L[-1] or 1
    out, next_at, i = [], 0.0, 0
    while next_at <= total:
        while i < len(s) - 2 and L[i + 1] < next_at: i += 1
        seg = (L[i + 1] - L[i]) or 1
        t = (next_at - L[i]) / seg
        x = s[i][0] + (s[i + 1][0] - s[i][0]) * t; y = s[i][1] + (s[i + 1][1] - s[i][1]) * t
        th = math.atan2(s[i + 1][1] - s[i][1], s[i + 1][0] - s[i][0])
        nib = 1 if mono else nib_lo + (1 - nib_lo) * abs(math.sin(th - NIB))
        out.append((x, y, width * nib * lerp_profile(profile, next_at / total) / 2))
        next_at += step
    return out

def build(strokes, dots=()):
    circles = []
    for st in strokes: circles += stamps(**st)
    circles += [(x, y, r) for (x, y), r in dots]
    return circles

# The V: (left top) -> (bottom) -> (right top), sharp at each corner, the turns light.
def V(lt, b, rt, w, end=1.0, start=1.0):
    return [dict(pts=[lt, b], width=w, profile=((0, 0.75 * start), (0.15, 1), (0.85, 1), (1, 0.6))),
            dict(pts=[b, rt], width=w, profile=((0, 0.6), (0.15, 1), (0.85, 1), (1, 0.75 * end)))]

WAVE_L = [(8, 52), (13, 49), (18, 55), (24, 45), (30, 59), (37, 22)]
WAVE_R = [(63, 22), (70, 59), (76, 45), (82, 55), (87, 49), (92, 52)]

MARKS = {
    # A, Rise: a dot, a wave that grows, and a V whose right arm climbs highest: the sound taking off.
    'A': build([dict(pts=[(19, 58), (24, 54), (29, 60), (35, 49), (42, 64), (49, 30)], width=6.5,
                     profile=((0, 0.35), (0.5, 0.65), (1, 0.9)))]
               + V((49, 30), (58, 80), (72, 12), 11, end=0.35), dots=[((10, 58), 3.0)]),
    # B, Beat: small swings either side and one loud V in the middle.
    'B': build([dict(pts=WAVE_L, width=6.5, profile=((0, 0.3), (0.55, 0.6), (1, 0.95)))]
               + V((37, 22), (50, 82), (63, 22), 11)
               + [dict(pts=WAVE_R, width=6.5, profile=((0, 0.95), (0.45, 0.6), (1, 0.3)))]),
    # D, Even: the same line with no brush, every part one weight: calmer, more of a sign.
    'D': build([dict(pts=WAVE_L, width=7, mono=True), dict(pts=[(37, 22), (50, 82)], width=7, mono=True),
                dict(pts=[(50, 82), (63, 22)], width=7, mono=True), dict(pts=WAVE_R, width=7, mono=True)]),
}

def svg_path(circles):
    return ''.join(f'<circle cx="{x:.2f}" cy="{y:.2f}" r="{r:.2f}"/>' for x, y, r in circles)

def raster(circles, size, ss=8, threshold=0.5):
    from PIL import Image, ImageDraw
    big = size * ss
    im = Image.new('L', (big, big), 0)
    d = ImageDraw.Draw(im)
    k = big / 100
    for x, y, r in circles:
        d.ellipse([(x - r) * k, (y - r) * k, (x + r) * k, (y + r) * k], fill=255)
    small = im.resize((size, size), Image.BOX)
    return small.point(lambda v: 255 if v >= 255 * threshold else 0)

if __name__ == '__main__':
    json.dump({k: svg_path(v) for k, v in MARKS.items()}, open(sys.argv[1], 'w', encoding='utf-8'))
    for size in (20, 28):
        raster(MARKS['B'], size).save(f'markC_{size}.png')
    print('marks', list(MARKS))

def beat(deg=0.0, cx=50, cy=52, vw=11, ww=6.5, nib_lo=0.5):
    # Beat drawn on a line tilted by deg (rising to the right), the brush held as for an upright one.
    a = math.radians(-deg); co, si = math.cos(a), math.sin(a)
    t = lambda p: (cx + (p[0] - cx) * co - (p[1] - cy) * si, cy + (p[0] - cx) * si + (p[1] - cy) * co)
    v = V(t((37, 22)), t((50, 82)), t((63, 22)), vw)
    for st in v: st['nib_lo'] = nib_lo
    return build([dict(pts=[t(p) for p in WAVE_L], width=ww, nib_lo=nib_lo, profile=((0, 0.3), (0.55, 0.6), (1, 0.95)))]
                 + v + [dict(pts=[t(p) for p in WAVE_R], width=ww, nib_lo=nib_lo, profile=((0, 0.95), (0.45, 0.6), (1, 0.3)))])
