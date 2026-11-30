#!/usr/bin/env python3
"""把 特效/音效/ 下的原始素材处理成游戏用的 WAV。

处理：砍头静音 → 截到目标长度 → 末尾淡出 → 单声道 → 44.1kHz → PCM
不归一化：音量由 sfx.gd 的 VOLUME 表控制，素材保持原始动态。
"""
import os
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "特效", "音效")
OUT = os.path.join(ROOT, "audio", "sfx")

# 源文件 -> (目标名, 目标时长秒, 说明)
JOBS = [
    ("子弹命中.mp3",      "hit",     0.10, "命中"),
    ("击杀.mp3",          "kill",    0.25, "击杀"),
    ("火球命中.wav",      "explode", 0.60, "爆炸"),
    ("升级.mp3",          "levelup", 0.70, "升级"),
    ("拾取物品.mp3",      "pickup",  0.10, "拾取"),
    ("火焰点火攻击.mp3",  "fire",    0.20, "开火"),
]


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True)


def process(src, dst, target):
    # 末尾淡出 20ms，防止截断处出现"咔"声
    fade = min(0.02, target * 0.2)
    fade_st = max(0.0, target - fade)
    af = (
        "silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.02,"
        f"atrim=0:{target:.3f},"
        f"afade=t=out:st={fade_st:.3f}:d={fade:.3f}"
    )
    return run(["ffmpeg", "-y", "-i", src, "-af", af,
                "-ac", "1", "-ar", "44100", "-c:a", "pcm_s16le", dst])


def duration(path):
    r = run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
             "-of", "default=nw=1:nk=1", path])
    try:
        return float(r.stdout.strip())
    except ValueError:
        return -1.0


def peak_db(path):
    r = run(["ffmpeg", "-i", path, "-af", "volumedetect", "-f", "null", "-"])
    for line in r.stderr.splitlines():
        if "max_volume" in line:
            return line.split("max_volume:")[-1].strip()
    return "?"


def main():
    os.makedirs(OUT, exist_ok=True)
    print(f"源目录：{SRC}\n输出目录：{OUT}\n")
    for src_name, dst_name, target, desc in JOBS:
        src = os.path.join(SRC, src_name)
        if not os.path.exists(src):
            print(f"✗ {desc:<6} 缺源文件 {src_name}")
            continue
        dst = os.path.join(OUT, f"{dst_name}.wav")
        orig = duration(src)
        r = process(src, dst, target)
        if r.returncode != 0:
            print(f"✗ {desc:<6} 处理失败：{r.stderr.strip().splitlines()[-1][:70]}")
            continue
        got = duration(dst)
        size = os.path.getsize(dst) // 1024
        print(f"✓ {desc:<6} {src_name:<16} {orig:.2f}s → {got:.3f}s  {size} KB  峰值 {peak_db(dst)}")

    done = [j for j in JOBS if os.path.exists(os.path.join(OUT, j[1] + ".wav"))]
    print(f"\n完成 {len(done)} / {len(JOBS)}")
    missing = [j[3] for j in JOBS if not os.path.exists(os.path.join(OUT, j[1] + ".wav"))]
    if missing:
        print("缺：" + "、".join(missing))


if __name__ == "__main__":
    main()
