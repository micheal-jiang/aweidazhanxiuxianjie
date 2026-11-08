extends SceneTree
## 只读探针：打印贴图的通道统计，用来判断能不能直接当 Decal / 加色贴图用。
## 跑法：godot --headless --path . --script tools/probe_tex.gd

const TEXTURES := [
	"res://特效/贴图/爆裂.png",
	"res://特效/贴图/冲击环.png",
	"res://特效/贴图/光斑.png",
	"res://特效/贴图/火星.png",
	"res://特效/贴图/火焰团.png",
	"res://特效/贴图/闪光.png",
]


func _init() -> void:
	for path in TEXTURES:
		_dump(path)
	quit(0)


func _dump(path: String) -> void:
	var img: Image = load(path).get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	var sum_a: float = 0.0
	var sum_r: float = 0.0
	var max_a: float = 0.0
	var opaque: int = 0
	var total: int = 0
	var center: Color = img.get_pixel(w / 2, h / 2)
	var corner: Color = img.get_pixel(1, 1)
	for y in range(0, h, 4):
		for x in range(0, w, 4):
			var c: Color = img.get_pixel(x, y)
			sum_a += c.a
			sum_r += c.r
			max_a = maxf(max_a, c.a)
			if c.a > 0.01:
				opaque += 1
			total += 1
	print("%s  %dx%d" % [path, w, h])
	print("   avg_a=%.3f  avg_r=%.3f  max_a=%.3f  opaque=%d/%d" % [
		sum_a / float(total), sum_r / float(total), max_a, opaque, total])
	print("   center=%s  corner=%s" % [center, corner])
