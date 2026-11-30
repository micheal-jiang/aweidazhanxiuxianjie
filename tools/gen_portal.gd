extends SceneTree
## 一次性生成器：传送门占位体。
## 跑法：godot --headless --path . --script tools/gen_portal.gd
##
## 产物 = res://scenes/props/portal.tscn（环 + 灯 + portal.gd）。
## 手写 .tscn 的 sub_resource / transform 太容易错，让 Godot 自己序列化。

const OUT: String = "res://scenes/props/portal.tscn"
const SCRIPT: String = "res://scripts/core/portal.gd"


func _init() -> void:
	var dir := DirAccess.open("res://scenes")
	if dir != null and not dir.dir_exists("props"):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://scenes/props"))

	var root := Node3D.new()
	root.name = "Portal"
	root.set_script(load(SCRIPT))

	# 竖着的环 —— 像个门框，不是一个躺在地上的圈。
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var torus := TorusMesh.new()
	torus.inner_radius = 1.55
	torus.outer_radius = 2.15
	torus.rings = 48
	torus.ring_segments = 24
	ring.mesh = torus
	ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.45, 0.95, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.35, 0.85, 1.0)
	m.emission_energy_multiplier = 3.0
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = m
	root.add_child(ring)
	ring.owner = root

	# 环内的圆面：半透明，让「门」看起来是通的
	var face := MeshInstance3D.new()
	face.name = "Face"
	var quad := QuadMesh.new()
	quad.size = Vector2(3.0, 3.0)
	face.mesh = quad
	face.position = Vector3(0.0, 0.0, 0.0)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.25, 0.8, 1.0, 0.18)
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	face.material_override = fm
	root.add_child(face)
	face.owner = root

	var light := OmniLight3D.new()
	light.name = "Glow"
	light.light_color = Color(0.4, 0.9, 1.0)
	light.light_energy = 4.0
	light.omni_range = 9.0
	root.add_child(light)
	light.owner = root

	var packed := PackedScene.new()
	var err: int = packed.pack(root)
	if err != OK:
		push_error("[gen_portal] pack 失败 %d" % err)
		quit()
		return
	err = ResourceSaver.save(packed, OUT)
	if err != OK:
		push_error("[gen_portal] 保存失败 %d" % err)
		quit()
		return
	print("[gen_portal] 已生成 %s" % OUT)
	quit()
