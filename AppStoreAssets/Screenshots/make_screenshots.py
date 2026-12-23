"""App Store用スクリーンショット（6.3インチ 1206x2622、iPad 13インチ 2064x2752）を作る。

raw/ にシミュレータ（iPhone 17 Pro / iPad Pro 13インチ、DEBUGの -store-screenshot 起動）で撮った画面を置き、
python3 make_screenshots.py で next/6.3/ と next/iPad-13/ に書き出す。必要: Pillow、ヒラギノ角ゴシック。
"""
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
FONT = "/System/Library/Fonts/ヒラギノ角ゴシック W{}.ttc"
BLUE = (10, 110, 240)
INK = (18, 24, 38)
SUB = (88, 98, 118)

# (元画像, 出力名, 見出し, 補足, 見せ方)  None: 端末のみ / "callout": 完了直後の案内を拡大して重ねる / "widget": ウィジェットを端末の上に置く
IPHONE = {
    "out": "next/6.3", "size": (1206, 2622), "scale": 1.0, "margin": 84,
    "screen_w": 960, "device_y": 800, "bezel": 20, "radius": 120, "island": True,
    "toast": (48, 2157, 1158, 2337), "toast_y": 2130,
    "shots": [
        ("iphone-tab0.png", "01-today.png", "忘れる前に、\n復習日をおまかせ", "1日後・1週間後・1か月後の復習日を自動で設定", None),
        ("iphone-add.png", "02-add.png", "登録は、\n範囲を入れるだけ", "英単語・資格・受験勉強をシンプルに管理", None),
        ("iphone-done.png", "03-auto.png", "完了すると、\n次の復習日を自動設定", "忘却曲線の考え方をもとに、4回の復習を管理", "callout"),
        ("iphone-cal24.png", "04-calendar.png", "復習予定を\nカレンダーで見通す", "予定がある日はドットで表示", None),
        ("iphone-forgot.png", "05-forgot.png", "忘れていても、\n翌日からやり直せる", "「忘れていた」で1日後の復習から再スタート", None),
        ("notify.png", "06-notification.png", "通知時刻を\n自由に設定", "復習がある日に、1日1回まとめてお知らせ", None),
        ("iphone-tab1.png", "07-schedule.png", "復習スケジュールを\n一覧で管理", "回数と次の復習日がひと目でわかる", None),
        ("iphone-widget.png", "08-widget.png", "ホーム画面で\n今日の復習を確認", "月額サポーター限定のウィジェット", "widget"),
    ],
}
IPAD = {
    "out": "next/iPad-13", "size": (2064, 2752), "scale": 1.4, "margin": 132,
    "screen_w": 1800, "device_y": 980, "bezel": 34, "radius": 60, "island": False,
    "toast": (553, 2568, 1511, 2688), "toast_y": 2150,
    "shots": [
        ("ipad-tab0.png", "01-today.png", "忘れる前に、\n復習日をおまかせ", "1日後・1週間後・1か月後の復習日を自動で設定", None),
        ("ipad-add.png", "02-add.png", "登録は、\n範囲を入れるだけ", "英単語・資格・受験勉強をシンプルに管理", None),
        ("ipad-done.png", "03-auto.png", "完了すると、\n次の復習日を自動設定", "忘却曲線の考え方をもとに、4回の復習を管理", "callout"),
        ("ipad-tab2.png", "04-calendar.png", "復習予定を\nカレンダーで見通す", "予定がある日はドットで表示", None),
        ("ipad-tab1.png", "05-schedule.png", "復習スケジュールを\n一覧で管理", "回数と次の復習日がひと目でわかる", None),
    ],
}
# iphone-widget.png の中サイズウィジェットの位置
WIDGET_BOX = (79, 872, 1127, 1364)


def background(W, H):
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


def save(canvas, dev, out):
    os.makedirs(os.path.join(HERE, dev["out"]), exist_ok=True)
    path = os.path.join(HERE, dev["out"], out)
    canvas.convert("RGB").save(path, optimize=True)
    print(path)


def float_card(canvas, card, margin, y, radius_ratio):
    """実際の画面から切り出した部分を、左右の余白いっぱいに拡大して重ねる"""
    W, H = canvas.size
    cw = W - 2 * margin
    card = card.resize((cw, round(card.height * cw / card.width)), Image.LANCZOS)
    radius = round(cw * radius_ratio)
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((margin, y + 24, margin + cw, y + card.height + 24), radius, fill=(20, 50, 110, 110))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(36)))
    canvas.paste(card, (margin, y), rounded_mask(card.size, radius))
    return canvas


def make(dev, raw, out, title, sub, style):
    W, H = dev["size"]
    k = lambda v: round(v * dev["scale"])
    canvas = background(W, H)
    d = ImageDraw.Draw(canvas)
    x = dev["margin"]
    # ブランドのピル
    pill_font = ImageFont.truetype(FONT.format(6), k(34))
    label = "おまかせエビングハウスくん"
    tw = d.textlength(label, font=pill_font)
    d.rounded_rectangle((x, k(150), x + tw + k(90), k(220)), k(35), fill=(255, 255, 255, 235))
    d.ellipse((x + k(30), k(178), x + k(44), k(192)), fill=BLUE)
    d.text((x + k(60), k(185)), label, font=pill_font, fill=BLUE, anchor="lm")
    # 見出し
    y = k(280)
    tf = ImageFont.truetype(FONT.format(8), k(96))
    for line in title.split("\n"):
        d.text((x, y), line, font=tf, fill=INK)
        y += k(124)
    sf = ImageFont.truetype(FONT.format(5), k(42))
    d.text((x, y + k(24)), sub, font=sf, fill=SUB)
    # 端末
    screen = Image.open(os.path.join(HERE, "raw", raw)).convert("RGBA")
    # シミュレータの撮影でダイナミックアイランドが写らない画面があるため、全画面で描き揃える
    device_y = dev["device_y"]
    source = screen.copy()
    if style == "callout":
        # 拡大して重ねる案内が二重に見えないよう、元の位置は背景色で埋める
        x0, y0, x1, y1 = dev["toast"]
        screen.paste(screen.getpixel((x0 - 20, y0)), (x0 - 4, y0 - 4, x1 + 4, y1 + 4))
    if style == "widget":
        device_y += 640
        screen = Image.open(os.path.join(HERE, "raw", "iphone-tab0.png")).convert("RGBA")
    if dev["island"]:
        ImageDraw.Draw(screen).rounded_rectangle((415, 42, 790, 151), 55, fill=(0, 0, 0, 255))
    sw = dev["screen_w"]
    sh = round(screen.height * sw / screen.width)
    screen = screen.resize((sw, sh), Image.LANCZOS)
    bezel, radius = dev["bezel"], dev["radius"]
    dw, dh = sw + bezel * 2, sh + bezel * 2
    dx, dy = (W - dw) // 2, device_y
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle((dx, dy + 24, dx + dw, dy + dh + 24), radius + bezel, fill=(20, 50, 110, 70))
    canvas = Image.alpha_composite(canvas, shadow.filter(ImageFilter.GaussianBlur(40)))
    device = Image.new("RGBA", (dw, dh), (0, 0, 0, 0))
    ImageDraw.Draw(device).rounded_rectangle((0, 0, dw - 1, dh - 1), radius + bezel, fill=(24, 26, 30, 255))
    device.paste(screen, (bezel, bezel), rounded_mask((sw, sh), radius))
    canvas.alpha_composite(device, (dx, dy))
    if style == "callout":
        canvas = float_card(canvas, source.crop(dev["toast"]), dev["margin"], dev["toast_y"], 48 / 1110)
    elif style == "widget":
        canvas = float_card(canvas, source.crop(WIDGET_BOX), dev["margin"], 800, 96 / 1038)
    save(canvas, dev, out)


if __name__ == "__main__":
    for dev in (IPHONE, IPAD):
        for s in dev["shots"]:
            make(dev, *s)
