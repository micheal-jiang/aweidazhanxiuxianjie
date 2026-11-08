extends SceneTree
## 一次性生成工具：构建 特效/预制体/火球本体.tscn。
## 手写 .tscn 容易漏键、漏 owner，交给 Godot 自己写。
## 用法：godot --headless --path . --script tools/gen_orb_vfx.gd
##
## 建完就可以删，不需要留在仓库里 —— 场景本身是产物。

const TEX := "res://特效/贴图/"
const CORE_SHADER := "res://特效/着色器/火球内核.gdshader"
const SHELL_SHADER := "res://特效/着色器/火焰壳.gdshader"
const SCRIPT := "res://特效/脚本/火球本体特效.gd"
const OUT := "res://特效/预制体/火球本体.tscn"
const TRAIL_DIR := "res://特效/第三方/GPUTrail3D/"
const TRAIL_SCRIPT := TRAIL_DIR + "GPUTrail3D.gd"
const TRAIL_PROCESS := TRAIL_DIR + "shaders/trail.gdshader"
const TRAIL_DRAW := TRAIL_DIR + "shaders/trail_draw_pass.gdshader"
const TRAIL_FPS: int = 60


func _init() -> void:
	var root := Node3D.new()
	root.name = "火球本体"
	root.set_script(load(SCRIPT))

	root.add_child(_make_core())
	root.add_child(_make_shell())
	root.add_child(_make_trail())
	root.add_child(_make_wake())
	root.add_child(_make_embers())
	root.add_child(_make_light())

	for c in root.get_children():
		c.owner = root

	var packed := PackedScene.new()
	var err := packed.pack(root)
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
	root.free()
	quit(0)


## 内核：一颗不透明的炽热小球。它是整个火球的形状锚点 ——
## 火焰壳是加法混合的，光靠它会散掉，得有个实体把轮廓撑住。
func _make_core() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "内核"

	var mesh := SphereMesh.new()
	mesh.radius = 0.80        # 比火焰壳小一圈，让火焰能从边上探出来
	mesh.height = 1.60
	mesh.radial_segments = 24
	mesh.rings = 12
	mi.mesh = mesh

	mi.material_override = _shader_mat(CORE_SHADER, {
		"core_color": Color(2.20, 0.70, 0.16, 1.0),
		"edge_color": Color(1.00, 0.22, 0.03, 1.0),
		"falloff": 0.55,
	})

	# 全自发光体靠辉光读位置，落影只会逐帧闪烁，收益为负
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## 火焰壳：比内核大一圈的球壳，两层 UV 反向滚动。
func _make_shell() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "火焰壳"

	var mesh := SphereMesh.new()
	mesh.radius = 1.12
	mesh.height = 2.24
	mesh.radial_segments = 32
	mesh.rings = 16
	mi.mesh = mesh

	var flame: Texture2D = load(TEX + "火焰流动.png")
	mi.material_override = _shader_mat(SHELL_SHADER, {
		"flow_a": flame,
		"flow_b": flame,
		"hot_color": Color(1.0, 0.82, 0.36, 1.0),
		"cool_color": Color(1.0, 0.26, 0.04, 1.0),
		"energy": 1.6,
		"scroll_a": Vector2(0.06, 0.015),
		"scroll_b": Vector2(-0.035, 0.05),
		"scale_b": 1.9,
		"density": 1.3,
		"hardness": 1.4,
	})

	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## 建一个着色器材质，并把 uniform 显式写进去 —— 不写的话场景里存的是 null，
## 检查器上看不到值，想改配色还得回去翻着色器代码。
func _shader_mat(path: String, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


## 拖尾：GPUTrail3D（第三方 MIT，celyk）拉一条带子。
##
## 不用"粒子留痕"是因为留痕出来是一颗颗圆火苗，看着像烟，没有速度感；
## 带子是连续的面，才有"高速穿过去"的感觉。
## 拖尾宽度 = 本节点 Y 轴长度（下面 scale.y），长度靠跟随轨迹自动采样。
func _make_trail() -> Node:
	# 用 load().new() 而不是 GPUTrail3D.new()：不依赖全局类缓存，--script 跑也稳
	var t = load(TRAIL_SCRIPT).new()
	t.name = "拖尾"
	t.fixed_fps = TRAIL_FPS
	# 必须爆发型：13 颗粒子要在同一帧全部出生，后面靠 CUSTOM.w 逐帧推位置。
	# 留成默认 0 的话粒子按 lifetime 平摊出生，整条带子只剩一小段。
	t.explosiveness = 1.0
	t.visibility_aabb = AABB(Vector3(-40, -40, -40), Vector3(80, 80, 80))

	# ---- 手搭 _ready() 会自建的那三样 ----
	# 本节点不在场景树里，_ready() 不会跑，所以这里必须自己建；
	# 建完再置 _defaults_have_been_set，运行时 _ready() 就不会再覆盖一遍。
	var proc := ShaderMaterial.new()
	proc.shader = load(TRAIL_PROCESS)
	t.process_material = proc

	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.52, 1.0])
	ramp.colors = PackedColorArray([
		Color(6.0, 3.0, 1.0, 1.0),      # 头部：过曝橙白（HDR，靠 glow 起光）
		Color(6.0, 3.0, 1.0, 0.24),
		Color(6.0, 3.0, 1.0, 0.0),
	])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	ramp_tex.use_hdr = true

	# 宽度沿长度变化：0 处最窄（贴着球那头，反正被球盖住），尾部收到 0.85
	var width := Curve.new()
	width.max_value = 2.0
	width.add_point(Vector2(0.0, 1.0))
	width.add_point(Vector2(1.0, 0.55))
	var width_tex := CurveTexture.new()
	width_tex.curve = width

	var tex: Texture2D = load(TEX + "拖尾.png")
	var draw := ShaderMaterial.new()
	draw.resource_local_to_scene = true
	draw.shader = load(TRAIL_DRAW)
	draw.set_shader_parameter("tex", tex)
	draw.set_shader_parameter("color_ramp", ramp_tex)
	draw.set_shader_parameter("curve", width_tex)
	draw.set_shader_parameter("uv_offset", Vector2.ZERO)
	draw.set_shader_parameter("flags", 0)

	var quad := QuadMesh.new()
	quad.material = draw
	t.draw_pass_1 = quad

	# ---- 走一遍 setter 把 flags / shader 参数补齐 ----
	t.color_ramp = ramp_tex
	t.curve = width_tex
	t.texture = tex
	t.scroll = Vector2(2.5, 0.0)
	t.use_red_as_alpha = true
	t.dewiggle = true
	t.clip_overlaps = true
	# billboard 必须在 _defaults_have_been_set 之前设：它那时会去读 global_transform，
	# 而本节点还不在树里，会报错
	t.billboard = true
	t.length_seconds = 0.22

	t.amount = t.length
	t.lifetime = t.length
	t._defaults_have_been_set = true

	t.scale = Vector3(1.0, 0.35, 1.0)
	# 必须放在所有 setter 之后：length / billboard 的 setter 都会 restart()，
	# 而 restart() 会把 emitting 置回 true
	t.emitting = false
	return t


## 火焰尾：跟在条带外面的一层粒子，负责"火"的质感。
##
## 只有 GPUTrail3D 那条带子的话，出来是一道刮痕 —— 那是能量弹的观感，不是火球。
## 带子给速度（连续的面），这层给体积（散开的火苗），两个合起来才是一条火尾。
func _make_wake() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "火焰尾"
	p.emitting = false
	p.amount = 20
	p.lifetime = 0.28
	p.fixed_fps = 60
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-30, -30, -30), Vector3(60, 60, 60))

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.50
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.20
	pm.initial_velocity_max = 0.60
	pm.gravity = Vector3.ZERO
	pm.damping_min = 2.0
	pm.damping_max = 3.5
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_curve = _curve(Vector2(0.0, 1.0), Vector2(1.0, 0.5))
	pm.color_ramp = _fade(0.28)
	p.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(0.75, 0.75)
	p.draw_pass_1 = quad
	p.material_override = _sprite_mat("火焰团.png", Color(1.55, 0.46, 0.10))
	return p


## 火光：一盏跟着球跑的橙色点光。
##
## 之前整颗火球是纯自发光体，不照亮任何东西 —— 贴着地面飞过去，地面一点反应都没有，
## 这是"假"感最大的来源。地形和敌人都是受光材质，加一盏灯立刻就有关系了。
##
## 注意 Light3D 不受父节点缩放影响：omni_range 是固定米数，
## 所以球从 Lv1 长到 Lv5 时照明范围不变。这是可以的 —— 变的是球，不是灯的功率。
func _make_light() -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = "火光"
	l.light_color = Color(1.0, 0.45, 0.12)
	l.light_energy = 4.0
	l.omni_range = 7.5
	l.omni_attenuation = 1.0          # 衰减稍慢，光圈铺得开一点
	l.light_specular = 0.2            # 压低高光，免得地面上出现一块死白
	# 16 个池化实例，开阴影等于 16 张阴影贴图，收益远小于代价
	l.shadow_enabled = false
	l.light_bake_mode = Light3D.BAKE_DISABLED
	return l


## 火星：从球面甩出来的小亮点，带一点反重力往上飘，是"在燃烧"的细节。
func _make_embers() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "火星"
	p.emitting = false
	p.amount = 12
	p.lifetime = 0.34
	p.one_shot = false
	p.fixed_fps = 60
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-30, -30, -30), Vector3(60, 60, 60))

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.85
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.80
	pm.initial_velocity_max = 2.20
	pm.angular_velocity_min = -180.0
	pm.angular_velocity_max = 180.0
	pm.gravity = Vector3(0, 1.2, 0)
	pm.damping_min = 1.5
	pm.damping_max = 3.0
	pm.scale_curve = _curve(Vector2(0.0, 1.0), Vector2(1.0, 0.55))
	pm.color_ramp = _fade(0.15)
	p.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(0.45, 0.45)
	p.draw_pass_1 = quad
	p.material_override = _sprite_mat("火星.png", Color(2.4, 1.10, 0.34))
	return p


## 通用粒子贴图材质：ADD 混合 + 无光照 + 面向镜头。
## keep_scale 必须开 —— 火球整体是按半径缩放的，不保留缩放的话粒子不跟着长大。
func _sprite_mat(tex: String, tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = load(TEX + tex)
	m.albedo_color = tint
	m.disable_receive_shadows = true
	m.particles_anim_h_frames = 1
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	return m


## 缩放曲线：出生满尺寸，死亡缩小到 45%~55%。用曲线而不是 alpha 硬切，
## 收尾才不会"啪"一下消失。Curve 新建时是空的，要自己加点。
func _curve(a: Vector2, b: Vector2) -> CurveTexture:
	var c := Curve.new()
	c.max_value = 2.0
	c.add_point(a)
	c.add_point(b)
	var t := CurveTexture.new()
	t.curve = c
	return t


## 透明度曲线：mid 之前保持全亮，之后线性淡出。
func _fade(mid: float) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, mid, 1.0])
	g.colors = PackedColorArray([
		Color(1, 1, 1, 1),
		Color(1, 1, 1, 1),
		Color(1, 1, 1, 0),
	])
	var t := GradientTexture1D.new()
	t.gradient = g
	return t
