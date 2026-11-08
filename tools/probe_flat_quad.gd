extends SceneTree
## 一次性实验：同一颗粒子，四种组合摆在一条线上，看哪一种渲得出来。
##   红 = 平铺 + MIX   绿 = 平铺 + ADD   蓝 = 朝镜头 + MIX   黄 = 朝镜头 + ADD
## 跑法：godot --path . --script tools/probe_flat_quad.gd
## 产物：tools/_probe_flat.png
##
## 背景是一块中灰地面。缺哪个颜色，就是哪种组合画不出来 —— 肉眼直接判，别推理。

const TEX := "res://特效/贴图/火焰团.png"
const OUT := "res://tools/_probe_flat.png"
const SPACING: float = 1.6
const LIFT: float = 0.05
const WARMUP: int = 8

var _vp: SubViewport = null
var _frame: int = 0


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_build()
		return false
	if _frame < WARMUP:
		return false
	var img: Image = _vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.save_png(OUT)
	print("已存 %s" % OUT)
	quit(0)
	return true


func _build() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(800, 400)
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.02, 0.02, 0.03, 1.0)
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_vp.add_child(env)

	var plane := MeshInstance3D.new()
	var pmesh := PlaneMesh.new()
	pmesh.size = Vector2(20.0, 20.0)
	plane.mesh = pmesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.35, 0.35)
	mat.roughness = 1.0
	plane.material_override = mat
	_vp.add_child(plane)

	# 平铺的两个挂在「地面」下：Z 轴朝上，四边形自然平躺
	var flat := Node3D.new()
	flat.basis = Basis(Vector3.RIGHT, Vector3.BACK, Vector3.UP)
	_vp.add_child(flat)
	flat.add_child(_quad(0, -2.4, false, false))
	flat.add_child(_quad(1, -0.8, false, true))

	# 朝镜头的两个直接挂根上
	_vp.add_child(_quad(2, 0.8, true, false))
	_vp.add_child(_quad(3, 2.4, true, true))

	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.2
	_vp.add_child(sun)
	sun.look_at_from_position(Vector3(4, 8, 3), Vector3.ZERO, Vector3.UP)

	var cam := Camera3D.new()
	cam.fov = 50.0
	_vp.add_child(cam)
	cam.look_at_from_position(Vector3(0, 3.4, 4.6), Vector3(0, 0, 0), Vector3.UP)


func _quad(index: int, x: float, billboard: bool, additive: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Q%d" % index
	p.amount = 1
	p.lifetime = 60.0
	p.one_shot = true
	p.explosiveness = 1.0
	p.fixed_fps = 60
	p.local_coords = true
	p.visibility_aabb = AABB(Vector3(-5, -5, -5), Vector3(10, 10, 10))

	var proc := ParticleProcessMaterial.new()
	proc.gravity = Vector3.ZERO
	proc.scale_min = 1.0
	proc.scale_max = 1.0
	proc.angle_min = 0.0
	proc.angle_max = 0.0
	match index:
		0: proc.color = Color(1.0, 0.10, 0.10)      # 平铺 MIX    红
		1: proc.color = Color(0.10, 1.0, 0.10)      # 平铺 ADD    绿
		2: proc.color = Color(0.10, 0.30, 1.0)      # 朝镜头 MIX  蓝
		_: proc.color = Color(1.0, 0.95, 0.10)      # 朝镜头 ADD  黄
	p.process_material = proc

	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = load(TEX)
	m.albedo_color = Color.WHITE
	m.disable_receive_shadows = true
	m.particles_anim_h_frames = 1
	m.particles_anim_v_frames = 1
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if billboard:
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
	p.material_override = m

	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.9)
	p.draw_pass_1 = q

	p.position = Vector3(x, LIFT, 0.0)
	p.emitting = true
	return p
