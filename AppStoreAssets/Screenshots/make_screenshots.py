"""App Store用スクリーンショット（6.3インチ 1206x2622）を作る。

raw/ にシミュレータ（iPhone 17 Pro、DEBUGの -store-screenshot 起動）で撮った画面を置き、
python3 make_screenshots.py で 6.3/ に書き出す。必要: Pillow、ヒラギノ角ゴシック。
"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 1206, 2622
FONT = "/System/Library/Fonts/ヒラギノ角ゴシック W{}.ttc"
BLUE = (10, 110, 240)
INK = (18, 24, 38)
SUB = (88, 98, 118)

SHOTS = [
    ("tab0.png", "01-today.png", "忘れる前に、\n復習日をおまかせ", "1日後・1週間後・1か月後の復習日を自動で設定"),
    ("tab1.png", "02-schedule.png", "復習スケジュールを\n自動で作成", "忘却曲線にそって、4回の復習で記憶を定着"),
    ("notify.png", "03-notification.png", "通知時刻を\n自由に設定", "朝・通学中・寝る前など、生活リズムに合わせて"),
    ("tab2.png", "04-calendar.png", "復習予定を\nカレンダーで見通す", "予定がある日はドットで表示"),
    ("add.png", "05-add.png", "登録は、\n範囲を入れるだけ", "英単語・資格・受験勉強をシンプルに管理"),
]


def background():
    top, bottom = (236, 244, 255), (205, 224, 252)
    col = Image.new("RGB", (1, H))
    for y in range(H):
        t = y / (H - 1)
        col.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    img = col.resize((W, H)).convert("RGBA")
    deco = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(deco)
    d.ellipse((-260, 260, 220, 740), fill=(120, 170, 250, 60))
    d.ellipse((W - 220, H - 900, W + 300, H - 380), fill=(120, 170, 250, 45))
    return Image.alpha_composite(img, deco)


def rounded_mask(size, r):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), r, fill=255)
    return m


def make(raw, out, title, sub):
    canvas = background()
    d = ImageDraw.Draw(canvas)
    x = 84
    # ブランドのピル
    pill_font = ImageFont.truetype(FONT.format(6), 34)
    label = "おまかせエビングハウスくん"
    tw = d.textlength(label, font=pill_font)
    d.rounded_rectangle((x, 150, x + tw + 90, 220), 35, fill=(255, 255, 255, 235))
    d.ellipse((x + 30, 178, x + 44, 192), fill=BLUE)
    d.text((x + 60, 185), label, font=pill_font, fill=BLUE, anchor="lm")
    # 見出し
    y = 280
    tf = ImageFont.truetype(FONT.format(8), 96)
    for line in title.split("\n"):
        d.text((x, y), line, font=tf, fill=INK)
        y += 124
    sf = ImageFont.truetype(FONT.format(5), 42)
    d.text((x, y + 24), sub, font=sf, fill=SUB)
    # 端末
    screen = Image.open(os.path.join(HERE, "raw", raw)).convert("RGBA")
    # シミュレータの撮影でダイナミックアイランドが写らない画面があるため、全画面で描き揃える
    ImageDraw.Draw(screen).rounded_rectangle((415, 42, 790, 151), 55, fill=(0, 0, 0, 255))
    sw = 960
    sh = round(screen.height * sw / screen.width)
    screen = screen.resize((sw, sh), Image.LANCZOS)
    bezel, radius = 20, 120
    dw, dh = sw + bezel * 2, sh + bezel * 2
    dx, dy = (W - dw) // 2, 800
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((dx, dy + 24, dx + dw, dy + dh + 24), radius + bezel, fill=(20, 50, 110, 70))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(40)))
    device = Image.new("RGBA", (dw, dh), (0, 0, 0, 0))
    ImageDraw.Draw(device).rounded_rectangle((0, 0, dw - 1, dh - 1), radius + bezel, fill=(24, 26, 30, 255))
    device.paste(screen, (bezel, bezel), rounded_mask((sw, sh), radius))
    canvas.alpha_composite(device, (dx, dy))
    path = os.path.join(HERE, "6.3", out)
    canvas.convert("RGB").save(path, optimize=True)
    print(path)


if __name__ == "__main__":
    for s in SHOTS:
        make(*s)
