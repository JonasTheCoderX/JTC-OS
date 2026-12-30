# JTC OS backgrounds. blender -b -P make-art.py -- <width> <name> [name...]     names: desktop lock setup
import sys, os, numpy as np, bpy
here = os.path.dirname(os.path.abspath(__file__)); a = sys.argv[sys.argv.index('--') + 1:]
W = int(a[0]); H = W * 9 // 16
hexc = lambda h: (np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], np.float32) / 255) ** 2.2
TEAL, BLUE, VIOLET, PINK = hexc('19d3c5'), hexc('3d6bff'), hexc('9a5cff'), hexc('d65cff')
X = (np.arange(W, dtype=np.float32) / W)[None, :]; Y = (np.arange(H, dtype=np.float32) / W)[:, None]   # both in units of the width

def ramp(t, cols):
    t = np.clip(t, 0, 1) * (len(cols) - 1); i = np.minimum(t.astype(int), len(cols) - 2); f = (t - i)[..., None]; c = np.stack(cols)
    return c[i] * (1 - f) + c[i + 1] * f

def background(v):
    # the original gradient (dark teal to dark violet) plus soft light clouds
    base = ramp(np.broadcast_to(X * 0.9 + Y * 0.25, (H, W)), [hexc('0e2233'), hexc('171b36'), hexc('1f1638'), hexc('180f2b')])
    for cx, cy, r, col, s in v: base = base + np.exp(-(((X - cx) / r) ** 2 + ((Y - cy) / (r * .55)) ** 2))[..., None] * col * s
    return base

def ribbon(img, n, base, slope, spread, phase, cols, gain, width=.00042, seed=0):
    # a sheet of light: many thin lines whose distance changes along the way, so the sheet seems to twist
    rng = np.random.default_rng(seed); x = X[0]; col = ramp(x, cols)
    core = np.zeros((H, W), np.float32); fill = np.zeros((H, W), np.float32)
    for i in range(n):
        t = i / (n - 1) - .5
        y = base + slope * x + .052 * np.sin(5.1 * x + phase) + .02 * np.sin(11 * x + phase * 1.7) + t * spread * (np.sin(4.2 * x + phase * .8) * .9 + .25 * np.sin(9.3 * x + 2 * phase)) + t * t * .05 * np.cos(6 * x + phase)
        k = 1 / np.sqrt(1 + (np.gradient(y) * W) ** 2)
        lo, hi = max(0, int((y.min() - .03) * W)), min(H, int((y.max() + .03) * W) + 1)
        if lo >= hi: continue
        d = np.abs(Y[lo:hi] - y[None, :]) * k[None, :]
        b = (.35 + .65 * rng.random()) * (.35 + .65 * np.exp(-(t / .32) ** 2)) * (1.8 if i in (0, n - 1) else 1)
        fade = .35 + .65 * np.sin(np.pi * np.clip(x * .94 + .03, 0, 1)) ** .8
        core[lo:hi] += b * fade * np.exp(-(d / width) ** 2)
        fill[lo:hi] += b * fade * np.exp(-d / .0085) * .07
    img += (core * gain)[..., None] * (col * .8 + .12) + (fill * gain)[..., None] * col

def blur(m, r):
    for ax in (0, 1):
        for _ in range(3):
            k = max(1, int(r)); p = np.pad(m, [(k + 1, k) if i == ax else (0, 0) for i in (0, 1)], mode='edge'); c = np.cumsum(p, ax, dtype=np.float64); n = c.shape[ax]
            m = ((np.take(c, range(2 * k + 1, n), ax) - np.take(c, range(0, n - 2 * k - 1), ax)) / (2 * k + 1)).astype(np.float32)
    return m

def text(img, name):
    im = bpy.data.images.load(os.path.join(here, name + '.png')); im.scale(W, H); m = np.array(im.pixels[:], np.float32).reshape(H, W, 4)[::-1, :, 0]
    u = W / 3840; dark = blur(m, 90 * u); img *= (1 - .45 * np.clip(dark * 2.2, 0, 1))[..., None]      # calmer behind the letters
    col = ramp(np.broadcast_to((X - .36) / .28, (H, W)), [hexc('62e6e0'), hexc('8f8bff'), hexc('b07bff'), hexc('d48cff')])
    img += (blur(m, 60 * u) * .55 + blur(m, 22 * u) * .55 + blur(m, 7 * u) * .5)[..., None] * col
    img[:] = img * (1 - m[..., None]) + (col * 1.9 + .10) * m[..., None]

def stars(img, n, seed):
    rng = np.random.default_rng(seed); s = max(1, W // 1920)
    for x, y, b in zip(rng.integers(4, W - 5, n), (rng.random(n) ** 1.4 * (H - 10)).astype(int) + 4, rng.random(n) ** 4): img[y:y + s, x:x + s] += np.array([.6, .65, 1.]) * (.03 + .5 * b)

for name in a[1:]:
    if name == 'desktop':
        img = background([(.12, .44, .34, TEAL, .10), (.80, .42, .36, VIOLET, .16), (.95, .08, .25, PINK, .03)]); stars(img, 260, 3)
        ribbon(img, 60, .47, -.10, .17, .4, [TEAL, BLUE, VIOLET, PINK], .30, seed=1); ribbon(img, 34, .395, .03, .10, 2.3, [TEAL, BLUE, VIOLET, VIOLET], .15, seed=2); text(img, 'text-desktop')
    elif name == 'lock':
        img = background([(.18, .50, .36, TEAL, .13), (.78, .46, .36, VIOLET, .18)]); stars(img, 420, 8)
        ribbon(img, 72, .46, -.04, .20, 3.4, [TEAL, BLUE, VIOLET, PINK], .30, seed=4); ribbon(img, 40, .51, -.09, .12, .9, [BLUE, VIOLET, PINK, VIOLET], .18, seed=5)
    else:
        img = background([(.1, .5, .4, TEAL, .10), (.9, .48, .4, VIOLET, .16)]); ribbon(img, 60, .50, -.05, .13, 1.2, [TEAL, BLUE, VIOLET, PINK], .24, seed=6); text(img, 'text-setup')
    img = 1 - np.exp(-img * 1.25)                                              # soft highlights
    img *= (1 - .32 * (((X - .5) / .75) ** 2 + ((Y - .28) / .5) ** 2))[..., None].clip(.4, 1)
    out = np.clip(img, 0, 1) ** (1 / 2.2) + np.random.default_rng(0).normal(0, .55 / 255, (H, W, 1))   # fine grain against banding
    im = bpy.data.images.new(name, W, H); px = np.ones((H, W, 4), np.float32); px[..., :3] = np.clip(out, 0, 1); im.colorspace_settings.name = 'Non-Color'
    im.pixels.foreach_set(px[::-1].ravel()); im.file_format = 'PNG'; im.filepath_raw = os.path.join(here, f'{name}-{W}.png'); im.save(); print('SAVED', im.filepath_raw)
