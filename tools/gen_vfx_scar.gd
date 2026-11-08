extends SceneTree
## 一次性生成工具：构建 特效/预制体/剑痕.tscn。
## 用法：godot --headless --path . --script tools/gen_vfx_scar.gd
## ⚠️ 先跑一次 tools/gen_tex_scar.gd 并让 Godot 导入完贴图，否则这里 load 到 null。
##
## 建完就可以删 —— 场景本身是产物。

const SCRIPT := "res://特效/脚本/贴地条带.gd"
const SHADER := "res://特效/着色器/贴地投影.gdshader"
const TEX := "res://特效/贴图/剑痕.png"
const OUT := "res://特效/预制体/剑痕.tscn"

## 剑气痕是一道淡淡的金色光带：ALBEDO 抬到 1 以上，靠场景辉光把它烧出来，
## 所以 blending 用普通的 mix 也照样"发亮"，不需要再加色叠加。
const TINT := Color(1.75, 1.05, 0.42)


func _init() -> void:
	var mi := MeshInstance3D.new()
	mi.name = "剑痕"
	# 世界坐标：条带按世界里的剑气方向摆，不吃父节点的位移/旋转
	mi.top_level = true
	mi.visible = false
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var box := BoxMesh.new()
	box.size = Vector3.ONE
	mi.mesh = box
	mi.material_override = _mat()
	mi.set_script(load(SCRIPT))

	var packed := PackedScene.new()
	var err := packed.pack(mi)
	if err != OK:
		push_error("pack 失败：%d" % err)
		quit(1)
		return
	err = ResourceSaver.save(packed, OUT)
	if err != OK:
		push_error("保存失败：%d" % err)
		quit(1)
		return
	print("已生成 ", OUT)
	mi.free()
	quit(0)


## 和爆炸焦痕共用一个着色器，只是参数把它压成"一条平色带"：
## 色阶的两档都调到够不到的高度，于是永远走最外层那一个颜色，不做冷/中/热三段。
func _mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.resource_local_to_scene = true
	m.shader = load(SHADER)
	m.set_shader_parameter("main_tex", load(TEX))
	m.set_shader_parameter("tint", TINT)
	m.set_shader_parameter("center", Vector3.ZERO)
	m.set_shader_parameter("dir", Vector2(1.0, 0.0))
	m.set_shader_parameter("half_len", 1.0)
	m.set_shader_parameter("half_wid", 1.0)
	m.set_shader_parameter("half_height", 12.0)
	m.set_shader_parameter("shape_lo", 0.06)
	m.set_shader_parameter("shape_hi", 0.30)
	m.set_shader_parameter("ragged", 0.0)
	m.set_shader_parameter("band_a", 2.0)
	m.set_shader_parameter("band_b", 2.0)
	m.set_shader_parameter("cold_gain", 1.0)
	m.set_shader_parameter("hot_gain", 1.0)
	m.set_shader_parameter("hot_add", 0.0)
	m.set_shader_parameter("style_tint", Color(1.0, 1.0, 1.0))
	m.set_shader_parameter("edge_px", 0.0)
	return m
