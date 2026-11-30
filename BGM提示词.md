# Suno 提示词（修仙幸存者 BGM）

Suno 有两个输入框：**Style** 和 **Lyrics**。

**Style 填下面第一段，Lyrics 只写 `[Instrumental]`。**

Suno 默认会生成"歌曲"（有人声、有副歌），这套词的作用是把它按在"氛围垫"上。

---

## 主方案：战斗向（推荐先用这个）

**Style**

```
instrumental Chinese xianxia ambient, dark war drums as rhythmic backbone,
low cello drone underneath, sparse bamboo flute single-note accents,
tense and driving, minor key, 110 bpm, hypnotic repetitive rhythm,
no melodic hook, no vocals, loopable game background music, spacious mix
```

**Lyrics**

```
[Instrumental]
```

**听完要确认的三件事**：

1. **有没有人声** —— 有就说明 Suno 没听 `instrumental`，重生成
2. ** flute 是不是吹成了旋律** —— 要的是"偶尔一个单音"，不是一段曲子
3. **低频闷不闷** —— 闷就说明低频太多，会和我们音效的爆炸声打架

---

## 备选一：更氛围、更安静

打完 BGM 觉得太吵就用这个。

**Style**

```
instrumental dark oriental ambient, deep taiko pulse very sparse,
sustained string pad, occasional guzheng pluck echoing,
mysterious desert night atmosphere, 100 bpm, minimal and repetitive,
no vocals, no melody, cinematic background bed
```

**Lyrics**

```
[Instrumental]
```

---

## 备选二：更"土嗨"（贴 Megabonk 那种 B 级片感）

节奏更直白、更有推进力，适合割草。

**Style**

```
instrumental dark synth oriental fusion, driving taiko and electronic kick,
pulsing bass ostinato, distorted erhu stabs, aggressive and relentless,
120 bpm, minor pentatonic, no vocals, no melodic hook,
loopable action game music, gritty lo-fi production
```

**Lyrics**

```
[Instrumental]
```

---

## 生成后要做的处理

**Suno 出来的音乐一定是"一首歌"**，需要处理：

**1. 剪出循环段**

Suno 给 2~4 分钟，但里面有前奏、有变化。**要找一段 60~90 秒的稳定段落**，从鼓点重拍开始、到下一个重拍结束。

Audacity 里看波形，重拍是明显的尖峰。

**2. 做无缝循环**

和环境音一样：把末尾 2 秒淡出后叠到开头 2 秒上。

```bash
ffmpeg -i suno_out.mp3 -filter_complex "
[0:a]atrim=0:88,asetpts=N/SR/TB[main];
[0:a]atrim=88:90,asetpts=N/SR/TB,afade=t=out:st=0:d=2[tail];
[main][tail]amix=inputs=2:duration=first:dropout_transition=0[out]" \
-map "[out]" -ac 2 -ar 44100 -c:a libvorbis -q:a 5 bgm_battle.ogg
```

**3. 响度压到 -20dB**

```
Suno 出来的通常 mean -14 ~ -18dB
我们要 -20dB（比音效低、比环境音高）
```

用 `ffmpeg -af "volume=-4dB"` 压。

---

## 放进项目

跟环境音放一起：

```
特效/环境音/
├── 沙漠环境音.mp3
├── desert_wind.ogg        ← 环境音（已接）
├── bgm_battle.mp3         ← Suno 原始
└── bgm_battle.ogg         ← 处理后的循环
```

处理好的文件丢进来告诉我，我加 `BGM` 通道（`arena.gd` 里再开一个 `AudioStreamPlayer`，逻辑和环境音一样，只是**音量不同、需要跟着关卡切换**）。

---

## 一个提醒

**Suno 生成的音乐，版权归你**（付费用户可商用）。但它的结构是"歌曲"，不是"游戏循环"，所以**必须手工剪**，不能直接用。

**先只生成主方案，听 3~4 个版本挑一个**。别一次生成十几版，Suno 的输出重复度很高，听多了会麻木。
