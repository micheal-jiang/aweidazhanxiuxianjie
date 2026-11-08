extends SceneTree
## 一次性生成工具：画 特效/贴图/剑痕.png。
## 用法：godot --headless --path . --script tools/gen_tex_scar.gd
##
## 一条横向的条形光带：中间实、上下边缘羽化，尾端（u→1）先淡掉。
## 投影到地面后就是一道"剑气划过"的拖痕 —— u 沿剑气方向，v 跨痕迹宽度。
##
## ⚠️ 这个工具会**无条件覆盖**已有文件。改成美术自己画的版本后，不要再跑它。

const OUT := "res://特效/贴图/剑痕.png"
const W: int = 256
const H: int = 32


func _init() -> void:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	for y in range(H):
		var v: float = (float(y) + 0.5) / float(H)
		# 中心 1、上下边缘 0，再过一道 smoothstep 让边缘更软
		var av: float = smoothstep(0.0, 1.0, 1.0 - absf(v * 2.0 - 1.0))
		for x in range(W):
			var u: float = (float(x) + 0.5) / float(W)
			# 前后两端都收口：头部 12% 淡入，尾部 30% 淡出
			var au: float = smoothstep(0.0, 0.12, u) * (1.0 - smoothstep(0.70, 1.0, u))
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(av * au, 0.0, 1.0)))

	var err := img.save_png(OUT)
	if err != OK:
		push_error("存图失败：%d" % err)
		quit(1)
		return
	print("已生成 %s（%dx%d）" % [OUT, W, H])
	quit(0)
