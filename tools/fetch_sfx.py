#!/usr/bin/env python3
"""从 Mixkit 抓音效，按目标时长挑选，转成裁剪好的 WAV。

用法：python tools/fetch_sfx.py
输出：audio/sfx/<id>.wav
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "tools", "_sfx_raw")
OUT = os.path.join(ROOT, "audio", "sfx")

UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"

# 文件名 -> (mixkit 分类, 目标时长秒, 候选数)
TARGETS = [
    ("hit",     "punch",     0.10, 6),
    ("crit",    "impact",    0.15, 6),
    ("kill",    "impact",    0.25, 6),
    ("explode", "explosion", 0.60, 6),
    ("hurt",    "punch",     0.20, 6),
    ("pickup",  "coin",      0.12, 6),
    ("equip",   "sword",     0.20, 6),
    ("levelup", "bell",      0.70, 6),
    ("stage",   "whoosh",    1.20, 6),
    ("fire",    "whoosh",    0.20, 6),
]


def sh(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def list_ids(cat):
    url = f"https://mixkit.co/free-sound-effects/{cat}/"
    r = sh(["curl", "-sS", "--max-time", "25", "-A", UA, url])
    if r.returncode != 0:
        print(f"  ! 拉分类失败 {cat}: {r.stderr.strip()[:80]}")
        return []
    ids = re.findall(r"active_storage/sfx/(\d+)/\d+-preview\.mp3", r.stdout)
    seen, out = set(), []
    for i in ids:
        if i not in seen:
            seen.add(i)
            out.append(i)
    return out


def duration(path):
    r = sh(["ffprobe", "-v", "error", "-show_entries", "format=duration",
            "-of", "default=nw=1:nk=1", path])
    try:
        return float(r.stdout.strip())
    except ValueError:
        return -1.0


def fetch_one(sid):
    path = os.path.join(RAW, f"{sid}.mp3")
    if os.path.exists(path) and os.path.getsize(path) > 1000:
        return path
    url = f"https://assets.mixkit.co/active_storage/sfx/{sid}/{sid}-preview.mp3"
    r = sh(["curl", "-sS", "--max-time", "30", "-o", path, url])
    if r.returncode != 0 or not os.path.exists(path):
        return None
    return path


def process(src, dst, target):
    # 1. 砍掉开头静音  2. 截到目标长度  3. 末尾 15ms 淡出防爆音
    fade_start = max(0.0, target - 0.015)
    af = (
        "silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.02,"
        f"atrim=0:{target:.3f},"
        f"afade=t=out:st={fade_start:.3f}:d=0.015"
    )
    r = sh(["ffmpeg", "-y", "-i", src, "-af", af,
            "-ac", "1", "-ar", "44100", "-c:a", "pcm_s16le", dst])
    return r.returncode == 0


def main():
    os.makedirs(RAW, exist_ok=True)
    os.makedirs(OUT, exist_ok=True)
    done = []
    used = set()   # 同一分类里已经被别的音效占用的 id，避免 hit/hurt 撞成同一个
    for name, cat, target, _n in TARGETS:
        print(f"[{name}] 分类 {cat}，目标 {target:.2f}s")
        ids = list_ids(cat)
        if not ids:
            print("  ! 没有候选")
            continue
        # 下载候选并量时长
        cands = []
        for sid in ids[:8]:
            p = fetch_one(sid)
            if not p:
                continue
            d = duration(p)
            if d > 0:
                cands.append((sid, p, d))
        if not cands:
            print("  ! 全部下载失败")
            continue
        # 时长够长才有意义（太短的裁不出目标长度）
        usable = [c for c in cands if c[2] >= target * 0.8]
        pool = usable if usable else cands
        # 先排除已被占用的 id
        fresh = [c for c in pool if c[0] not in used]
        if fresh:
            pool = fresh
        # 选最接近目标的
        pool.sort(key=lambda c: abs(c[2] - target))
        sid, path, d = pool[0]
        used.add(sid)
        dst = os.path.join(OUT, f"{name}.wav")
        if process(path, dst, target):
            size = os.path.getsize(dst)
            print(f"  ✓ {name}.wav  ← {sid} 原始 {d:.2f}s  输出 {size // 1024} KB")
            done.append((name, sid, d))
        else:
            print(f"  ! 处理失败 {sid}")

    print(f"\n完成 {len(done)} / {len(TARGETS)}")
    if len(done) != len(TARGETS):
        missing = [t[0] for t in TARGETS if t[0] not in {d[0] for d in done}]
        print("缺失：" + ", ".join(missing))
        sys.exit(1)


if __name__ == "__main__":
    main()
