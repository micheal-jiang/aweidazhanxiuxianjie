extends SceneTree
## 重新生成石头的分布图。
##
## 用法：godot --headless --path . --script tools/gen_rock_maps.gd
## 输出：terrainBrush相关/Object_0_0_1.res（大石头）+ Object_0_0_2.res（小碎石）
##
## 改密度就调 THRESHOLD（越大越稀），改团块大小就调 FREQ（越小团块越大）。
## 生成完直接跑游戏就能看到 —— rock_scatter.gd 每次启动都会重读这两张图。

const SIZE: int = 256          # 1 像素 = 1 米
const CENTER: float = 128.0    # 图中心的像素坐标
const CENTER_CLEAR: float = 22.0   # 出生点周围不撒（米）
const EDGE_FADE: float = 100.0     # 超过这个半径渐隐（地形边界 128）

## [输出路径, 噪声频率, 第二层混合比, 阈值, 标签]
##   freq  越小 → 团块越大
##   mix   第二层（高频）的扰动比例，越大边缘越碎
##   thr   阈值，越大越稀
const JOBS := [
	["res://terrainBrush相关/Object_0_0_1.res", 0.020, 0.55, 0.79, "大石头"],
	["res://terrainBrush相关/Object_0_0_2.res", 0.055, 0.30, 0.73, "小碎石"],
]


func _init():
	for job in JOBS:
		_gen(job[0], job[1], job[2], job[3], job[4])
	quit()


func _gen(path: String, freq: float, mix: float, thr: float, label: String) -> void:
	var n1 := FastNoiseLite.new()
	n1.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n1.frequency = freq
	n1.fractal_octaves = 3
	n1.seed = 20261127

	var n2 := FastNoiseLite.new()
	n2.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n2.frequency = freq * 4.0
	n2.seed = 88991

	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 1))
	var count := 0
	for y in SIZE:
		for x in SIZE:
			var wx: float = float(x) - CENTER
			var wz: float = float(y) - CENTER
			var r: float = sqrt(wx * wx + wz * wz)

			var v: float = (n1.get_noise_2d(float(x), float(y)) + 1.0) * 0.5
			var d: float = (n2.get_noise_2d(float(x), float(y)) + 1.0) * 0.5
			var density: float = v * (1.0 - mix * 0.3) + d * mix * 0.3

			if r < CENTER_CLEAR:
				density = 0.0                  # 出生点清空
			elif r > EDGE_FADE:
				density *= maxf(0.0, 1.0 - (r - EDGE_FADE) / (CENTER - EDGE_FADE))

			if density > thr:
				img.set_pixel(x, y, Color(1, 0, 0, 1))
				count += 1

	var err := ResourceSaver.save(img, path)
	print("%-6s → %-24s 阈值 %.2f  有效 %d 格 (%.1f%%)  %s" % [
		label, path.get_file(), thr, count,
		100.0 * count / float(SIZE * SIZE),
		"OK" if err == OK else "失败 %d" % err])
