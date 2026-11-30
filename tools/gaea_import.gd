extends SceneTree
## Gaea 高度图 → TerraBrush 的 4 张 zone 图
##
## 用法：
##   godot --headless --path . --script tools/gaea_import.gd -- <输入文件> [最大海拔米数]
##
## 输入支持：
##   .r16   16 位无符号 raw（512×512×2 字节 = 524288），Gaea 里叫 "R16" 或 "RAW16"
##   .exr   32 位浮点（自动读第一个通道）
##   任意 Image 能读的格式（png/tif 也行，但只有 8 位精度）
##
## 输出：
##   terrainBrush相关/Heightmap_0_0.res   ← zone(0,0)
##   terrainBrush相关/Heightmap_1_0.res   ← zone(1,0)
##   terrainBrush相关/Heightmap_0_1.res   ← zone(0,1)
##   terrainBrush相关/Heightmap_1_1.res   ← zone(1,1)
##
## ⚠️ 会覆盖现有高度图，先备份！

const ZONE_SIZE := 256
const OUT_DIR := "res://terrainBrush相关/"

func _init():
	var args := OS.get_cmdline_user_args()
	if args.size() < 1:
		print("用法：--script tools/gaea_import.gd -- <输入文件> [最大海拔]")
		print("例：  --script tools/gaea_import.gd -- D:/gaea/desert.r16 60")
		quit(1); return

	var src: String = args[0]
	var max_height: float = float(args[1]) if args.size() > 1 else 60.0

	if not FileAccess.file_exists(src):
		push_error("文件不存在：%s" % src)
		quit(1); return

	# ---- 读源数据 ----
	var heights: PackedFloat32Array = _read_heightfield(src)
	var total := ZONE_SIZE * 2
	if heights.size() != total * total:
		push_error("尺寸不对：期望 %d×%d = %d 个像素，实际 %d" % [
			total, total, total * total, heights.size()])
		quit(1); return

	print("源：%s  512×512  最大海拔 %.1f 米" % [src.get_file(), max_height])

	# ---- 切成 4 块 ----
	for zy in 2:
		for zx in 2:
			var img := Image.create(ZONE_SIZE, ZONE_SIZE, false, Image.FORMAT_RGF)
			var lo := 1e9
			var hi := -1e9
			for y in ZONE_SIZE:
				for x in ZONE_SIZE:
					var v: float = heights[(zy * ZONE_SIZE + y) * total + (zx * ZONE_SIZE + x)]
					lo = minf(lo, v); hi = maxf(hi, v)
					# RGF：R = 高度，G = 0
					img.set_pixel(x, y, Color(v * max_height, 0.0, 0.0, 1.0))
			var dst := "%sHeightmap_%d_%d.res" % [OUT_DIR, zx, zy]
			var err := ResourceSaver.save(img, dst)
			print("  ✓ %-24s 高差 %.1f~%.1f 米  %s" % [
				dst.get_file(), lo * max_height, hi * max_height,
				"OK" if err == OK else "失败 %d" % err])

	quit()


## 读成 0~1 的归一化高度数组
func _read_heightfield(path: String) -> PackedFloat32Array:
	var ext := path.get_extension().to_lower()
	var out := PackedFloat32Array()

	if ext == "r16" or ext == "raw":
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			push_error("打不开 %s" % path)
			return out
		var bytes := f.get_buffer(f.get_length())
		f.close()
		var n: int = bytes.size() / 2
		out.resize(n)
		for i in n:
			# 小端 16 位无符号，归一化到 0~1
			var v: int = bytes.decode_u16(i * 2)
			out[i] = float(v) / 65535.0
		print("读 R16：%d 字节 → %d 像素" % [bytes.size(), n])
		return out

	# 其他格式走 Godot 的 Image 加载。
	# ⚠️ Image.load() 是实例方法返回 Error，Image.load_from_file() 是静态返回 Image ——
	# 写错会报 "Image cannot be assigned to Error"。
	var img: Image = Image.load_from_file(path)
	if img == null:
		# 兜底再试一次实例方法（PNG 之类）
		var tmp := Image.new()
		if tmp.load(path) != OK:
			push_error("读不了 %s" % path)
			return out
		img = tmp
	img.convert(Image.FORMAT_RGBAF)

	# 尝试取 R 通道；如果 R 全 0 就用 G（有些软件存高度在绿色通道）
	var r_sum := 0.0
	var g_sum := 0.0
	var w := img.get_width()
	var h := img.get_height()
	for y in range(0, h, 8):
		for x in range(0, w, 8):
			var c := img.get_pixel(x, y)
			r_sum += c.r; g_sum += c.g
	var use_g: bool = r_sum < 0.001 and g_sum > 0.001

	out.resize(w * h)
	var lo := 1e9
	var hi := -1e9
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var v: float = c.g if use_g else c.r
			lo = minf(lo, v); hi = maxf(hi, v)
			out[y * w + x] = v
	# 归一化到 0~1
	if hi - lo > 0.0001:
		var inv := 1.0 / (hi - lo)
		for i in out.size():
			out[i] = (out[i] - lo) * inv
	print("读 %s：%d×%d  通道=%s  原始值域 %.3f~%.3f" % [
		ext.to_upper(), w, h, "G" if use_g else "R", lo, hi])
	return out
