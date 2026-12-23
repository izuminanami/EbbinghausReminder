"""App Storeの製品ページヘッダ（3840x1646）と検索結果画像（3840x2560）、共通画像（5244x2950）を作る。

python3 make_creative_assets.py → next/ に書き出す。--guides <出力先> を付けると安全領域の枠も描く（確認用）。
主要な要素はAppleのArt Safe Areaに収める。必要: Pillow、ヒラギノ角ゴシック。
"""
import math
import os
import sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.path.join(HERE, "..", "Screenshots", "raw")
ICON = os.path.join(HERE, "..", "..", "icon_light.png")
FONT = "/System/Library/Fonts/ヒラギノ角ゴシック W{}.ttc"
WHITE = (255, 255, 255)
GUIDES = "--guides" in sys.argv


def font(weight, size):
    return ImageFont.truetype(FONT.format(weight), round(size))


def background(W, H):
    """左上が明るい青、右下が濃い青の斜めグラデーション"""
    a, b = (64, 160, 255), (8, 84, 226)
    small = Image.new("RGB", (240, 160))
    px = small.load()
    for y in range(160):
        for x in range(240):
            t = (x / 239 * 0.55 + y / 159 * 0.45)
            px[x, y] = tuple(round(p + (q - p) * t) for p, q in zip(a, b))
    img = small.resize((W, H), Image.BICUBIC).convert("RGBA")
    # スクリーンショットと同じ、淡い円の飾り
    deco = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(deco)
    for cx, cy, r, alpha in ((0.04, 0.88, 0.17, 26), (0.95, 0.06, 0.20, 24), (0.18, 0.02, 0.09, 20)):
        d.ellipse((W * (cx - r), H * cy - W * r, W * (cx + r), H * cy + W * r), fill=(255, 255, 255, alpha))
    return Image.alpha_composite(img, deco)


def face(size):
    """アイコンの顔を白い円に置く"""
    icon = Image.open(ICON).convert("L")
    ink = ImageChops.invert(icon).point(lambda v: min(255, round(v * 1.45)))
    ink = ink.crop(ink.point(lambda v: 255 if v > 60 else 0).getbbox())
    w = round(size * 0.58)
    ink = ink.resize((w, round(ink.height * w / ink.width)), Image.LANCZOS)
    big = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(big).ellipse((0, 0, size * 4 - 1, size * 4 - 1), fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(WHITE + (255,), (0, 0), big.resize((size, size), Image.LANCZOS))
    out.paste((52, 52, 56, 255), ((size - w) // 2, (size - ink.height) // 2), ink)
    return out


def curve_art(W, H, safe):
    """忘却曲線が復習のたびに持ち上がり、ゆるやかになっていく図"""
    x0, y0, sw, sh = safe
    img = background(W, H)
    top, bottom = y0 + sh * 0.20, y0 + sh * 0.80
    # 復習の位置と、次の復習までの下がり方（1に近いほど大きく忘れる）
    xs = [x0 + sw * f for f in (0.03, 0.22, 0.46, 0.74)]
    drop = [0.86, 0.62, 0.42, 0.24]
    end = W + 80
    lw = round(sh * 0.030)

    def seg(i, x):
        span = (xs[i + 1] if i < 3 else xs[3] + sw * 0.42) - xs[i]
        return top + (bottom - top) * drop[i] * (1 - math.exp(-2.4 * (x - xs[i]) / span)) / (1 - math.exp(-2.4))

    def stroke(points, width, alpha):
        layer = Image.new("L", (W, H), 0)
        d = ImageDraw.Draw(layer)
        d.line(points, fill=alpha, width=width, joint="curve")
        for p in (points[0], points[-1]):
            d.ellipse((p[0] - width / 2, p[1] - width / 2, p[0] + width / 2, p[1] + width / 2), fill=alpha)
        return layer

    main = []
    for i in range(4):
        stop = xs[i + 1] if i < 3 else end
        main += [(xs[i], seg(i, xs[i]))]
        main += [(x, seg(i, x)) for x in range(math.ceil(xs[i]), math.floor(stop), 4)]
        main += [(stop, seg(i, stop))]
    line = stroke(main, lw, 255)
    glow = line.filter(ImageFilter.GaussianBlur(lw * 1.4)).point(lambda v: v * 0.55)
    img.paste(WHITE + (255,), (0, 0), glow)
    img.paste(WHITE + (255,), (0, 0), line)

    d = ImageDraw.Draw(img)
    f = font(7, sh * 0.092)
    for x, i, label in zip(xs[1:], range(3), ("1日後", "1週間後", "1か月後")):
        y, r = seg(i, x), sh * 0.045
        d.ellipse((x - r, y - r, x + r, y + r), fill=WHITE)
        r *= 0.56
        d.ellipse((x - r, y - r, x + r, y + r), fill=(10, 110, 240))
        d.text((x, y + sh * 0.115), label, font=f, fill=WHITE, anchor="mm")
    size = round(min(sh * 0.33, sw * 0.17))
    fx, fy = round(x0 + sw * 0.90 - size / 2), round(seg(3, x0 + sw * 0.90) - size / 2)
    paste_shadow(img, face(size), (fx, fy), size // 2)
    return img


def paste_shadow(img, item, pos, radius, blur=40):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).rounded_rectangle(
        (pos[0], pos[1] + blur // 2, pos[0] + item.width, pos[1] + item.height + blur // 2), radius, fill=(0, 30, 100, 110))
    img.alpha_composite(layer.filter(ImageFilter.GaussianBlur(blur)))
    img.alpha_composite(item, pos)


def card(raw, box, width, radius):
    c = Image.open(os.path.join(RAW, raw)).convert("RGBA").crop(box)
    c = c.resize((width, round(c.height * width / c.width)), Image.LANCZOS)
    m = Image.new("L", c.size, 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, c.width - 1, c.height - 1), radius, fill=255)
    c.putalpha(m)
    return c


def search_art(W, H, safe):
    """左に用途、右に実際の画面（今日のタスクと、完了後の次回案内）"""
    x0, y0, sw, sh = safe
    img = background(W, H)
    d = ImageDraw.Draw(img)
    img.alpha_composite(face(190), (x0, y0 + 60))
    y = y0 + 330
    for line in ("復習日を、", "自動で", "おまかせ"):
        d.text((x0, y), line, font=font(8, 196), fill=WHITE)
        y += 230
    cw = 1130
    tasks = card("iphone-tab0.png", (48, 973, 1158, 1441), cw, 84)
    toast = card("iphone-done.png", (48, 2157, 1158, 2337), cw, 50)
    gap = 70
    y = y0 + (sh - tasks.height - toast.height - gap) // 2
    x = x0 + sw - cw
    paste_shadow(img, tasks, (x, y), 84)
    paste_shadow(img, toast, (x, y + tasks.height + gap), 50)
    return img


JOBS = [
    ("header-3840x1646.png", curve_art, (3840, 1646), (1097, 493, 1646, 661)),
    ("universal-5244x2950.png", curve_art, (5244, 2950), (1921, 660, 1402, 962)),
    ("search-result-3840x2560.png", search_art, (3840, 2560), (836, 765, 2168, 1030)),
]

if __name__ == "__main__":
    out_dir = os.path.join(HERE, "next")
    if GUIDES:
        out_dir = sys.argv[sys.argv.index("--guides") + 1]
    os.makedirs(out_dir, exist_ok=True)
    for name, draw, (W, H), safe in JOBS:
        img = draw(W, H, safe)
        if GUIDES:
            ImageDraw.Draw(img).rectangle((safe[0], safe[1], safe[0] + safe[2], safe[1] + safe[3]), outline=(255, 40, 40), width=10)
        path = os.path.join(out_dir, name)
        img.convert("RGB").save(path)
        print(path)
