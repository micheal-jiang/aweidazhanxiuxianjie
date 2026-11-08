extends SceneTree
## 一次性生成工具：构建 特效/预制体/飞剑.tscn。
## 用法：godot --headless --path . --script tools/gen_vfx_sword.gd
##
## 建完就可以删，不需要留在仓库里 —— 场景本身是产物。

const SCRIPT := "res://特效/脚本/飞剑特效.gd"
const OUT := "res://特效/预制体/飞剑.tscn"

## 剑身尺寸（米）。长轴走局部 Z，5cm 见方的一根长条。
const BLADE_SIZE := Vector3(0.05, 0.05, 0.85)
## 自发光色 / 强度。强度故意超过 environment 的 glow_hdr_threshold(0.95)，
## 剑才会泛光 —— 剑只有 5cm 宽，玩家是靠辉光读它的位置的，不是靠影子。
const GLOW_COLOR := Color(1.0, 0.84, 0.42)
const GLOW_ENERGY := 5.0


func _init() -> void:
	var mi := MeshInstance3D.new()
	mi.name = "飞剑"
	# 世界坐标：不吃父节点的位移/旋转，特效根怎么摆都不影响
	mi.top_level = true
	mi.visible = false
	# 5cm 宽的剑影落到地面是一条两三像素的细线，而它 110 m/s 每帧跳 1.8m —— 不可读且闪
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var box := BoxMesh.new()
	box.size = BLADE_SIZE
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


## 剑身材质：接近黑的底 + 淡金自发光。整把剑是一个自发光体，不吃场景光。
func _mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.05, 0.06, 0.08, 1.0)
	m.emission_enabled = true
	m.emission = GLOW_COLOR
	m.emission_energy_multiplier = GLOW_ENERGY
	m.metallic = 0.25
	m.roughness = 0.30
	return m
