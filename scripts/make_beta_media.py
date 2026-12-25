#!/usr/bin/env python3
"""生成 Beta README 用演示视频/海报（基于窗口级截图，无真实用户数据/Key）。
用法: python3 scripts/make_beta_media.py  （需 Pillow + ffmpeg；截图位于 docs/assets/screenshots）
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import subprocess, tempfile, shutil, sys

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / "docs/assets/screenshots"
MEDIA = ROOT / "docs/assets/media"
MEDIA.mkdir(parents=True, exist_ok=True)
ICON = ROOT / "docs/assets/icon-256.png"
W, H = 1600, 900
BG = (21, 21, 24)
AMBER = (242, 158, 38)
AMBER_SOFT = (255, 196, 105)
TEXT = (244, 243, 240)
MUTED = (170, 166, 160)
DIM = (122, 118, 112)
HEI = "/System/Library/Fonts/STHeiti Medium.ttc"
LIGHT = "/System/Library/Fonts/Hiragino Sans GB.ttc"
LATIN = "/System/Library/Fonts/SFNSRounded.ttf"

def font(path, size):
    try:
        return ImageFont.truetype(path, size)
    except Exception:
        return ImageFont.truetype(LIGHT, size)

def make_bg(glow=(0.78, 0.18), strength=1.0):
    img = Image.new("RGB", (W, H), BG)
    # subtle amber radial glow
    import numpy as np
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    cx, cy = W * glow[0], H * glow[1]
    d = np.sqrt(((xx - cx) / (W * 0.62)) ** 2 + ((yy - cy) / (H * 0.72)) ** 2)
    a = np.clip(1 - d, 0, 1) ** 2.3 * 0.19 * strength
    arr = np.array(img).astype(np.float32)
    amber = np.array(AMBER, dtype=np.float32)
    arr = arr * (1 - a[..., None]) + amber * a[..., None]
    # faint vignette
    v = np.clip(1 - np.sqrt(((xx - W/2)/(W*0.8))**2 + ((yy - H/2)/(H*0.85))**2), 0, 1)
    arr *= (0.80 + 0.20 * v[..., None])
    return Image.fromarray(arr.astype("uint8"), "RGB")

def wrap(draw, text, fnt, maxw):
    lines, cur = [], ""
    for ch in text:
        if ch == "\n":
            lines.append(cur); cur = ""; continue
        if draw.textlength(cur + ch, font=fnt) > maxw and cur:
            lines.append(cur); cur = ch
        else:
            cur += ch
    if cur: lines.append(cur)
    return lines

def brand_row(draw, img, y=64, x=88):
    icon = Image.open(ICON).convert("RGBA").resize((46, 46), Image.LANCZOS)
    img.paste(icon, (x, y), icon)
    draw.text((x + 62, y + 11), "HIVE'S HARNESS", font=font(LATIN, 21), fill=TEXT)
    # beta pill
    bx = x + 62 + 190
    draw.rounded_rectangle((bx, y + 10, bx + 95, y + 34), radius=12, fill=(64, 48, 26), outline=(120, 86, 32))
    draw.text((bx + 16, y + 14), "BETA 0.1", font=font(LATIN, 13), fill=AMBER_SOFT)

def footer(draw, page):
    draw.text((88, H - 56), "v0.1.0-beta.1  ·  macOS 14+  ·  Apple Silicon  ·  GPL-3.0", font=font(LIGHT, 15), fill=DIM)
    draw.text((W - 88 - 260, H - 56), "github.com/JohnWick6999/HIVEs-Harness", font=font(LATIN, 14), fill=DIM)

def screenshot_card(canvas, shot_path, x, y, maxw, maxh):
    shot = Image.open(shot_path).convert("RGB")
    scale = min(maxw / shot.width, maxh / shot.height)
    nw, nh = int(shot.width * scale), int(shot.height * scale)
    shot = shot.resize((nw, nh), Image.LANCZOS)
    # shadow
    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    sd.rounded_rectangle((x + 10, y + 18, x + nw + 10, y + nh + 18), radius=22, fill=(0, 0, 0, 150))
    sh = sh.filter(ImageFilter.GaussianBlur(24))
    canvas.paste(Image.alpha_composite(canvas.convert("RGBA"), sh).convert("RGB"), (0, 0))
    mask = Image.new("L", (nw, nh), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, nw, nh), radius=18, fill=255)
    canvas.paste(shot, (x, y), mask)
    d = ImageDraw.Draw(canvas)
    d.rounded_rectangle((x, y, x + nw, y + nh), radius=18, outline=(255, 255, 255, 32), width=1)

def content_slide(kicker, title, bullets, shot, out, page, glow=(0.2, 0.84)):
    img = make_bg(glow=glow)
    d = ImageDraw.Draw(img)
    brand_row(d, img)
    x = 88
    d.text((x, 160), kicker, font=font(HEI, 16), fill=AMBER)
    # title wrap (up to 2 lines)
    tf = font(HEI, 50)
    lines = wrap(d, title, tf, 440)
    ty = 196
    for line in lines:
        d.text((x, ty), line, font=tf, fill=TEXT)
        ty += 66
    ty += 18
    bf = font(LIGHT, 21)
    for i, b in enumerate(bullets):
        d.ellipse((x, ty + 9, x + 7, ty + 16), fill=AMBER)
        blines = wrap(d, b, bf, 420)
        for line in blines:
            d.text((x + 18, ty), line, font=bf, fill=(220, 216, 208))
            ty += 31
        ty += 15
    screenshot_card(img, SHOTS / shot, 560, 150, 1010, 680)
    footer(d, page)
    img.save(out, optimize=True)
    return out

def intro_slide(out):
    img = make_bg(glow=(0.5, 0.35), strength=1.2)
    d = ImageDraw.Draw(img)
    # centered icon
    icon = Image.open(ICON).convert("RGBA").resize((190, 190), Image.LANCZOS)
    # glow behind icon
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((W/2-260, 120, W/2+260, 500), fill=(242, 158, 38, 44))
    glow = glow.filter(ImageFilter.GaussianBlur(80))
    img = Image.alpha_composite(img.convert("RGBA"), glow).convert("RGB")
    d = ImageDraw.Draw(img)
    img.paste(icon, (W//2 - 95, 150), icon)
    t="HIVE's Harness"
    tf=font(LATIN, 78)
    tw=d.textlength(t,font=tf)
    d.text(((W-tw)/2, 380), t, font=tf, fill=TEXT)
    s="本地优先的 macOS 原生 AI Agent"
    sf=font(LIGHT, 34)
    sw=d.textlength(s,font=sf)
    d.text(((W-sw)/2, 486), s, font=sf, fill=(222, 218, 210))
    chips=["多模型", "工具与审批", "任务看板", "worktree 团队", "成本与审计"]
    x=W//2-300
    cf=font(LIGHT, 19)
    for c in chips:
        cw=d.textlength(c,font=cf)
        d.rounded_rectangle((x, 570, x+cw+42, 614), radius=22, fill=(40, 38, 36), outline=(84, 72, 52))
        d.text((x+21, 580), c, font=cf, fill=AMBER_SOFT)
        x += cw + 62
    v="首个公开测试版  ·  v0.1.0-beta.1"
    vf=font(LIGHT, 19)
    vw=d.textlength(v,font=vf)
    d.text(((W-vw)/2, 700), v, font=vf, fill=DIM)
    footer(d, 1)
    img.save(out, optimize=True)

def closing_slide(out):
    img = make_bg(glow=(0.5, 0.2), strength=1.1)
    d = ImageDraw.Draw(img)
    icon = Image.open(ICON).convert("RGBA").resize((130, 130), Image.LANCZOS)
    img.paste(icon, (W//2-65, 160), icon)
    d=ImageDraw.Draw(img)
    t="现在，开始试用 Beta"
    tf=font(HEI, 54); tw=d.textlength(t,font=tf)
    d.text(((W-tw)/2, 335), t, font=tf, fill=TEXT)
    lines=[
        "下载 HIVE-Harness-0.1.0-beta.1-macOS-arm64.zip（macOS 14+ · Apple Silicon）",
        "阅读完整用户手册与已知限制 · 备份数据后使用独立工作区试用",
        "遇到问题请附最小复现步骤反馈；请勿在 Issue 中粘贴 API Key 或私人内容",
    ]
    f=font(LIGHT, 22); y=440
    for line in lines:
        lw=d.textlength(line,font=f); d.text(((W-lw)/2, y), line, font=f, fill=(220,216,208)); y+=48
    v="github.com/JohnWick6999/HIVEs-Harness/releases/tag/v0.1.0-beta.1"
    vf=font(LATIN, 19); vw=d.textlength(v,font=vf)
    d.text(((W-vw)/2, 620), v, font=vf, fill=AMBER_SOFT)
    n="Beta 软件 · 请先备份数据 · 首次打开未公证应用需按 Release 说明处理"
    nf=font(LIGHT, 16); nw=d.textlength(n,font=nf)
    d.text(((W-nw)/2, 678), n, font=nf, fill=DIM)
    footer(d, 7)
    img.save(out, optimize=True)

def main():
    with tempfile.TemporaryDirectory() as td:
        td=Path(td)
        slides=[]
        p=td/"s01.png"; intro_slide(p); slides.append(p)
        slides.append(content_slide("01 · 对话与工具", "把任务交给 HIVE", [
            "多模型与本地 Ollama；无需云端 Key 也能运行",
            "工具循环、逐动作审批、Seatbelt 沙箱、检查点",
            "流式回复、调用轨迹、AI 用量与可回放日志",
        ], "01-chat.png", td/"s02.png", 2, glow=(0.15,0.88)))
        slides.append(content_slide("02 · 任务看板", "需要时出现，不占你的空间", [
            "Header「任务」入口显示 done/total；点击打开紧凑 popover 看板",
            "已取消任务隐藏；行内操作收进「更多」菜单；不遮挡消息",
            "Agent 用 todowrite 维护计划；与团队任务状态同步",
        ], "02-task-capsule.png", td/"s03.png", 3, glow=(0.82,0.22)))
        slides.append(content_slide("03 · 设置", "常用很简单，高级有去处", [
            "常用：外观、模型、Agent、人格、成本、团队、产物、记忆、帮助、关于",
            "开发者选项：规则、自动化、产物台账、供应链、MCP、技能、网关",
            "本地 Ollama 一键接入；Key 只进 Keychain；成本超限可暂停或自动降级",
        ], "04-models.png", td/"s04.png", 4, glow=(0.16,0.86)))
        slides.append(content_slide("04 · worktree 团队", "多个 Agent，各自独立工作区", [
            "每任务独立 worktree/分支；并发 2–4；暂停 / 恢复 / 取消",
            "审查改动与合并冲突（merge-tree 预检）；默认冲突 abort",
            "合并前可切换分支优先/base 优先；不自动合并或推送",
        ], "05-team.png", td/"s05.png", 5, glow=(0.84,0.82)))
        slides.append(content_slide("05 · 成本与可观测", "每一笔，都说得清", [
            "预算门禁、周期报表、按模型汇总与未定价提示",
            "COST-2：超限暂停，或自动切换降级模型继续",
            "OBS-1：trace 导出 + `hive cost gate` CI 门禁",
        ], "06-cost.png", td/"s06.png", 6, glow=(0.18,0.82)))
        p=td/"s07.png"; closing_slide(p); slides.append(p)
        for i,s in enumerate(slides):
            dest=MEDIA/f"slide-{i+1:02d}.png"; shutil.copy(s,dest)
        shutil.copy(slides[0], MEDIA/"hive-beta-demo-poster.png")
        # xfade video: 7 slides × 3s, crossfade 0.55s => 18.3s
        inputs=[]; filters=[]
        for i in range(len(slides)):
            inputs += ["-loop","1","-t","3","-i",str(slides[i])]
            filters.append(f"[{i}:v]fps=30,scale=1600:900,format=yuv420p[v{i}]")
        dur=3.0; xf=0.55
        prev="v0"; off=dur-xf
        for i in range(1,len(slides)):
            outl=f"x{i}"
            filters.append(f"[{prev}][v{i}]xfade=transition=fade:duration={xf}:offset={off:.2f}[{outl}]")
            prev=outl; off+=dur-xf
        cmd=["ffmpeg","-y"]+inputs+["-filter_complex",";".join(filters),"-map",f"[{prev}]","-c:v","libx264","-preset","medium","-crf","22","-pix_fmt","yuv420p","-movflags","+faststart","-an",str(MEDIA/"hive-beta-demo.mp4")]
        print("ffmpeg:", " ".join(cmd[:6]), "...")
        subprocess.run(cmd, check=True)
        print("wrote", MEDIA/"hive-beta-demo.mp4")

if __name__=="__main__":
    main()
