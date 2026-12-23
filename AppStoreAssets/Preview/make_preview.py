"""App Store用プレビュー動画（iPhone縦 886x1920、30fps、H.264）を作る。

raw/iphone-flow.mov（シミュレータの操作録画）を場面ごとに切り、見出しを付けてつなぐ。
python3 make_preview.py → next/iphone-886x1920.mp4。必要: Pillow、ffmpeg、ヒラギノ角ゴシック。
"""
import os
import subprocess
import sys
import tempfile
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "Screenshots"))
from make_screenshots import BLUE, FONT, INK, background, rounded_mask  # noqa: E402

W, H = 886, 1920
SW, SH = 640, 1392
BEZEL, RADIUS = 14, 82
DX, DY = (W - SW) // 2, 484
SRC = os.path.join(HERE, "raw", "iphone-flow.mov")
# (開始秒, 終了秒, 見出し)
SCENES = [
    (2.0, 5.0, "忘れる前に、\n復習日をおまかせ"),
    (5.0, 11.0, "登録は、\n範囲を入れるだけ"),
    (15.2, 21.2, "完了すると、\n次の復習日を自動設定"),
    (21.6, 25.0, "復習予定を\nカレンダーで見通す"),
    (31.8, 35.6, "復習予定を\nカレンダーで見通す"),
]


def frame(title):
    img = background(W, H)
    d = ImageDraw.Draw(img)
    pill = ImageFont.truetype(FONT.format(6), 27)
    label = "おまかせエビングハウスくん"
    tw = d.textlength(label, font=pill)
    d.rounded_rectangle((60, 96, 60 + tw + 70, 152), 28, fill=(255, 255, 255, 235))
    d.ellipse((83, 118, 95, 130), fill=BLUE)
    d.text((107, 124), label, font=pill, fill=BLUE, anchor="lm")
    y = 196
    for line in title.split("\n"):
        d.text((60, y), line, font=ImageFont.truetype(FONT.format(8), 74), fill=INK)
        y += 98
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    box = (DX - BEZEL, DY - BEZEL, DX + SW + BEZEL, DY + SH + BEZEL)
    ImageDraw.Draw(shadow).rounded_rectangle((box[0], box[1] + 18, box[2], box[3] + 18), RADIUS + BEZEL, fill=(20, 50, 110, 80))
    img = Image.alpha_composite(img, shadow.filter(ImageFilter.GaussianBlur(28)))
    ImageDraw.Draw(img).rounded_rectangle(box, RADIUS + BEZEL, fill=(24, 26, 30))
    return img.convert("RGB")


with tempfile.TemporaryDirectory() as tmp:
    rounded_mask((SW, SH), RADIUS).save(f"{tmp}/mask.png")
    cmd = ["ffmpeg", "-y", "-v", "error", "-i", SRC, "-loop", "1", "-i", f"{tmp}/mask.png"]
    graph = [f"[0:v]fps=30,scale={SW}:{SH}:flags=lanczos,split={len(SCENES)}" + "".join(f"[s{i}]" for i in range(len(SCENES)))]
    graph.append(f"[1:v]fps=30,format=gray,split={len(SCENES)}" + "".join(f"[m{i}]" for i in range(len(SCENES))))
    for i, (a, b, title) in enumerate(SCENES):
        frame(title).save(f"{tmp}/bg{i}.png")
        cmd += ["-loop", "1", "-framerate", "30", "-t", f"{b - a:.3f}", "-i", f"{tmp}/bg{i}.png"]
        graph.append(f"[s{i}]trim={a}:{b},setpts=PTS-STARTPTS[c{i}]")
        graph.append(f"[c{i}][m{i}]alphamerge=shortest=1[r{i}]")
        graph.append(f"[{i + 2}:v][r{i}]overlay={DX}:{DY},trim=duration={b - a:.3f},setpts=PTS-STARTPTS[v{i}]")
    graph.append("".join(f"[v{i}]" for i in range(len(SCENES))) + f"concat=n={len(SCENES)}:v=1,format=yuv420p[v]")
    total = sum(b - a for a, b, _ in SCENES)
    n = len(SCENES) + 2
    cmd += ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo"]
    os.makedirs(os.path.join(HERE, "next"), exist_ok=True)
    out = os.path.join(HERE, "next", "iphone-886x1920.mp4")
    cmd += ["-filter_complex", ";".join(graph), "-map", "[v]", "-map", f"{n}:a", "-t", f"{total:.3f}", "-r", "30",
            "-c:v", "libx264", "-profile:v", "high", "-level", "4.0", "-b:v", "11M", "-minrate", "10M", "-maxrate", "12M", "-bufsize", "12M",
            "-x264-params", "nal-hrd=cbr", "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", out]
    subprocess.run(cmd, check=True)
    print(out, f"{total:.1f}秒")
