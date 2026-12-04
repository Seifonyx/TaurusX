# Vesper's pixel world: an original pixel-art music player with earbuds, in graphite greys with a navy screen.
# Shapes are drawn as masks at 8x and brought down to the pixel grid one colour at a time (each region keeps a crisp
# edge); cables and notes are drawn straight on the grid. Every scene is a small RGBA PNG, shown scaled up with
# nearest-neighbour.
import math
from PIL import Image, ImageDraw

SS = 8
WHITE = (236, 238, 242, 255)
LIGHT = (176, 182, 192, 255)
MID = (120, 126, 138, 255)
DARK = (70, 75, 86, 255)
SHADE = (44, 48, 56, 255)
NAVY = (34, 52, 98, 255)
NAVY_LIT = (79, 114, 219, 255)

def rrect(cx, cy, w, h, r, ang, n=6):
    pts = []
    for (ox, oy, a0) in ((w / 2 - r, -h / 2 + r, -90), (w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180)):
        for i in range(n + 1):
            a = math.radians(a0 + 90 * i / n)
            pts.append((ox + r * math.cos(a), oy + r * math.sin(a)))
    c, s = math.cos(ang), math.sin(ang)
    return [(cx + x * c - y * s, cy + x * s + y * c) for x, y in pts]

def local(cx, cy, ang, x, y):
    c, s = math.cos(ang), math.sin(ang)
    return (cx + x * c - y * s, cy + x * s + y * c)

class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.im = Image.new('RGBA', (w, h), (0, 0, 0, 0))

    def fill(self, poly, colour, threshold=0.5):
        mask = Image.new('L', (self.w * SS, self.h * SS), 0)
        ImageDraw.Draw(mask).polygon([(x * SS, y * SS) for x, y in poly], fill=255)
        small = mask.resize((self.w, self.h), Image.BOX).point(lambda v: 255 if v >= 255 * threshold else 0)
        self.im.paste(Image.new('RGBA', (self.w, self.h), colour), (0, 0), small)

    def line(self, pts, colour, width=1):
        ImageDraw.Draw(self.im).line([(round(x), round(y)) for x, y in pts], fill=colour, width=width)

    def px(self, x, y, colour):
        if 0 <= x < self.w and 0 <= y < self.h: self.im.putpixel((int(x), int(y)), colour)

    def sprite(self, x, y, rows, colours):
        for j, row in enumerate(rows):
            for i, ch in enumerate(row):
                if ch in colours: self.px(x + i, y + j, colours[ch])

    def save(self, path):
        self.im.save(path)

def bezier(p0, p1, p2, p3, n=40):
    out = []
    for i in range(n + 1):
        t = i / n; u = 1 - t
        out.append((u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0],
                    u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1]))
    return out

NOTE = ['..##', '..#.', '..#.', '###.', '###.']            # an eighth note
NOTES = ['.#####', '.#...#', '.#...#', '##..##', '##..##']  # two notes on a beam
BUD = ['.###.', '#####', '####+', '####+', '.##+.', '..+..']
MARK = [  # the mark in pixels (Beat): small swings and one loud V
    '.......##...##.......',
    '.......##...##.......',
    '.......##...##.......',
    '...#...###.###...#...',
    '..#.#..###.###..#.#..',
    '##...#.##...##.#...##',
    '.....###.....###.....',
    '......##.....##......',
    '.......##...##.......',
    '.......##...##.......',
    '........##.##........',
    '........##.##........',
    '.........###.........',
]

def player(cv, cx, cy, ang, screen='lyrics', w=17, h=27):
    # depth: the same body moved down and right, darker
    cv.fill(rrect(cx + 1.6, cy + 1.8, w, h, 3, ang), SHADE)
    cv.fill(rrect(cx + 0.8, cy + 0.9, w, h, 3, ang), DARK)
    cv.fill(rrect(cx, cy, w, h, 3, ang), LIGHT)
    cv.fill(rrect(cx - 0.4, cy - 0.4, w - 1.6, h - 1.6, 2.6, ang), WHITE)
    sx, sy = local(cx, cy, ang, 0, -3.2)
    cv.fill(rrect(sx, sy, w - 4, 13.5, 1.5, ang), SHADE if screen == 'off' else NAVY)
    if screen == 'lyrics':
        for y, x0, x1, colour in ((-4, -4.5, 2.5, MID), (-1, -4.5, 4.2, WHITE), (2, -4.5, 1.0, MID)):
            cv.line([local(sx, sy, ang, x0, y), local(sx, sy, ang, x1, y)], colour)
    elif screen == 'mark':
        # upright on the tilted screen, so it reads as a V and not a tick
        cv.line([(sx - 4, sy - 4), (sx, sy + 4), (sx + 4, sy - 4)], NAVY_LIT); cv.line([(sx - 3, sy - 4), (sx, sy + 3), (sx + 3, sy - 4)], NAVY_LIT)
    # the play key: a small triangle under the screen
    kx, ky = local(cx, cy, ang, 0, 8.6)
    cv.fill([local(kx, ky, ang, -1.6, -2.2), local(kx, ky, ang, 2.4, 0), local(kx, ky, ang, -1.6, 2.2)], MID)
    return local(cx, cy, ang, -w / 2 + 2, h / 2 - 0.5)  # where the cable goes in

def listening(path, screen='lyrics', notes=True):
    cv = Canvas(58, 48)
    ang = math.radians(-32)
    jack = player(cv, 34, 20, ang, screen)
    split = (17, 33)
    cv.line(bezier(jack, (jack[0] + 3, jack[1] + 14), (6, 50), split), MID)
    cv.line(bezier(split, (15, 26), (8, 22), (8, 15)), MID)
    cv.line(bezier(split, (19, 30), (20, 30), (20, 27)), MID)
    cv.sprite(6, 9, BUD, {'#': WHITE, '+': LIGHT})
    cv.sprite(18, 21, BUD, {'#': WHITE, '+': LIGHT})
    if notes:
        cv.sprite(47, 3, NOTE, {'#': LIGHT})
        cv.sprite(49, 11, NOTES, {'#': MID})
    cv.save(path)

def unplugged(path):
    cv = Canvas(58, 48)
    ang = math.radians(-32)
    jack = player(cv, 34, 20, ang, 'off')
    end = (22, 40)
    cv.line(bezier((5, 30), (4, 44), (14, 44), end), MID)  # the cable lies loose, its plug a little way off
    cv.sprite(end[0] + 1, end[1] - 1, ['###', '###'], {'#': LIGHT})
    cv.sprite(5 - 2, 30 - 6, BUD, {'#': WHITE, '+': LIGHT})
    cv.save(path)

def mark_sprite(path):
    cv = Canvas(25, 16)
    cv.line([(0, 9), (2, 7), (4, 10), (7, 1)], WHITE)
    cv.line([(7, 1), (12, 14), (17, 1)], WHITE, width=2)
    cv.line([(17, 1), (20, 10), (22, 7), (24, 9)], WHITE)
    cv.save(path)

if __name__ == '__main__':
    listening('px_listening.png')
    listening('px_update.png', screen='mark')
    unplugged('px_unplugged.png')
    mark_sprite('px_mark.png')
    print('pixel scenes drawn')
