extends SceneTree
## 一次性生成工具：把"软边白色蒙版"烘成**硬边三阶蒙版**。
##
## 【为什么需要它】
## 以前贴地痕迹的硬边 / 三段色阶是 贴地投影.gdshader 里现算的
## （shape_lo / shape_hi 阈值 + band_a / band_b 分段）。换成 Decal 之后，
## 着色器没了，Decal 直出的就是原始贴图 —— 而原件（爆裂 / 冲击环 / 剑痕）
## 全是**软边白色蒙版**：alpha 从 0 缓慢爬到 1，绝大部分像素落在 0.2~0.6。
## Decal 的混合权重就是 alpha，于是整块痕迹永远只盖住三到六成，
## 渲出来是一团淡糊的灰影，不是焦痕。
##
## 这里把 alpha 直接量化成三档（0 / 0.55 / 1.0），RGB 统一成白 ——
## 颜色仍然交给 Decal 的 modulate 控制，只是"盖多实"由烘焙后的 alpha 决定。
## 等价于把着色器里那套阈值 + 分段搬到贴图上，而且是**离线**搬的，运行时零成本。
##
## 跑法：godot --headless --path . --script tools/gen_tex_flat.gd
## ⚠️ 生成的 png 必须先跑一次 `godot --headless --editor --quit` 才会被导入，
##    否则 .tscn 里 load() 拿到 null。

## 源 → 产物 → 量化阈值。
## 每张图的阈值分开给，因为它们原来在着色器里就是分开配的：
## 爆炸的 shape_lo/hi 是 0.12/0.25，剑痕是 0.06/0.30 —— 剑痕核心更细，
## 用同一组阈值会把它抠没。阈值给死，不留默认值兜底。
const JOBS := [
	["res://特效/贴图/爆裂.png",   "res://特效/贴图/爆裂_硬边.png",   0.15, 0.45],
	["res://特效/贴图/冲击环.png", "res://特效/贴图/冲击环_硬边.png", 0.15, 0.45],
	["res://特效/贴图/剑痕.png",   "res://特效/贴图/剑痕_硬边.png",   0.06, 0.30],
]

## 量化后的三档输出 alpha。低于 lo 直接清零 —— 这是"抠掉软边光晕"的关键，
## 不抠的话贴花边缘会有一圈永远盖不实的脏雾。
const A_LO: float = 0.0
const A_MID: float = 0.55
const A_HI: float = 1.0


func _init() -> void:
	var total: int = 0
	for j in JOBS:
		var src: String = j[0]
		var dst: String = j[1]
		var lo: float = j[2]
		var hi: float = j[3]
		var img: Image = Image.load_from_file(src)
		if img == null:
			push_error("[烘焙] 读不到 %s" % src)
			continue
		img.convert(Image.FORMAT_RGBA8)

		var w: int = img.get_width()
		var h: int = img.get_height()
		var hist := [0, 0, 0]
		for y in range(h):
			for x in range(w):
				var a: float = img.get_pixel(x, y).a
				var out_a: float = A_LO
				if a >= hi:
					out_a = A_HI
					hist[2] += 1
				elif a >= lo:
					out_a = A_MID
					hist[1] += 1
				else:
					hist[0] += 1
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, out_a))

		var err2: int = img.save_png(dst)
		if err2 != OK:
			push_error("[烘焙] 写不出 %s（err=%d）" % [dst, err2])
			continue
		var solid: float = float(hist[2]) / float(w * h) * 100.0
		var mid: float = float(hist[1]) / float(w * h) * 100.0
		print("已生成 %s  %dx%d  阈值 %.2f/%.2f  实心 %.1f%%  半透 %.1f%%  透明 %.1f%%" % [
			dst.get_file(), w, h, lo, hi, solid, mid, 100.0 - solid - mid])
		total += 1

	print("\n共 %d 张。下一步：godot --headless --editor --quit 让 Godot 导入。" % total)
	quit()
