extends SceneTree
## 一次性生成工具：构建 特效/预制体/火球爆炸.tscn。
## 用法：godot --headless --path . --script tools/gen_vfx_burst.gd
##
## 建完就可以删，不需要留在仓库里 —— 场景本身是产物。

const TEX := "res://特效/贴图/"
const SCRIPT := "res://特效/脚本/爆发特效.gd"
const PAD_SCRIPT := "res://特效/脚本/贴地贴片.gd"
## 粒子用：网格 UV 直接采样
const STYLE_SHADER := "res://特效/着色器/风格化.gdshader"
## 贴地贴花用：从深度缓冲还原世界坐标做投影采样。风格三步两边同一套公式。
const PROJ_SHADER := "res://特效/着色器/贴地投影.gdshader"
const OUT := "res://特效/预制体/火球爆炸.tscn"

## 风格预设。换风格只改 STYLE 这一个字符串，然后重新生成场景。
## 同一个着色器，参数不同就是两种画法 —— 没有第二条代码路径。
const STYLE: String = "toon"
const STYLES := {
	# 卡通硬边：干净的矢量边，三段色阶，深褐色描边
	"toon": {
		"shape_lo": 0.12, "shape_hi": 0.25,
		"ragged": 0.05, "ragged_scale": 12.0, "ragged_speed": 0.8,
		"band_a": 0.34, "band_b": 0.80,
		"cold_gain": 0.45, "hot_gain": 1.10, "hot_add": 0.75,
		"style_tint": Color(1.0, 1.0, 1.0),
		"edge_color": Color(0.07, 0.032, 0.018),
		"edge_px": 0.016,
	},
	# 国风水墨：边缘被噪声啃出毛刺，配色整体压向赭红，描边更粗更黑
	"ink": {
		"shape_lo": 0.16, "shape_hi": 0.34,
		"ragged": 0.22, "ragged_scale": 7.0, "ragged_speed": 1.1,
		"band_a": 0.34, "band_b": 0.66,
		"cold_gain": 0.28, "hot_gain": 0.95, "hot_add": 0.55,
		"style_tint": Color(0.92, 0.62, 0.50),
		"edge_color": Color(0.045, 0.035, 0.032),
		"edge_px": 0.030,
	},
}


func _init() -> void:
	var root := Node3D.new()
	root.name = "火球爆炸"
	root.set_script(load(SCRIPT))

	# 贴地贴花直接挂在根节点下，但它们都是 top_level：
	# 中心点按爆炸点的世界坐标定，不吃根节点的位移和缩放。
	# （跟着根节点缩放的话，盒子会被竖直方向一起拉长。）
	#
	# priority 决定透明层的绘制顺序。四块贴花投影的是同一片地，深度排不出先后 ——
	# 不写 priority 的话每帧顺序都可能变，全不透明的黑焦痕一旦排在后面就把上面几层全盖掉，
	# 表现出来就是"有时候只剩下焦痕一层"。数字大的画在上面。
	#
	# 它们不靠节点名被认出来，而是显式写进根节点的 pads 数组（爆发特效.gd 的 @export）。
	var pads: Array[MeshInstance3D] = []
	for p in _pads():
		pads.append(p)
		root.add_child(p)

	root.add_child(_flash())
	root.add_child(_fireball())
	root.add_child(_spark_hot())
	root.add_child(_spark_dark())
	root.add_child(_smoke())
	var light := _light()
	root.add_child(light)

	# 爆发特效.gd 只认这两个字段，不认节点名和层级
	root.set("flash", light)
	root.set("pads", pads)

	# owner 只设直接子节点：设递归会进到 地面 的子节点，
	# 那是我们要的（它们也在本场景里），但更要小心别扫到实例化进来的东西
	_set_owner(root, root)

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


func _set_owner(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		_set_owner(c, root)


# ============================ 瞬时层 ============================

## 闪光：命中那一帧的白核。没有它，爆炸是从"有"开始慢慢变亮，缺一口气。
func _flash() -> GPUParticles3D:
	var p := _base("闪光", 1, 0.10, 1.0)
	var pm: ParticleProcessMaterial = p.process_material
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 1.0
	pm.scale_max = 1.0
	pm.scale_curve = _curve(Vector2(0.0, 0.45), Vector2(1.0, 1.7))
	pm.color = Color(4.0, 3.0, 2.2)
	pm.alpha_curve = _alpha([Vector2(0.0, 0.0), Vector2(0.06, 1.0), Vector2(1.0, 0.0)])
	p.material_override = _style_mat("闪光.png", Color.WHITE, {"edge_px": 0.0, "band_b": 0.55})
	return p





## 火团：爆炸的主体。30 颗火焰团从球心炸出去，它决定"这一下发多大"。
func _fireball() -> GPUParticles3D:
	var p := _base("火团", 30, 0.50, 0.55)
	var pm: ParticleProcessMaterial = p.process_material
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.22
	pm.direction = Vector3(0, 1, 0)
	# 只用向上的宽锥，不用整球：爆炸中心离地才 0.3m，整球的话下半截全埋在地里，
	# 被地面切出一道道横平竖直的硬边，比少一半粒子难看多了
	pm.spread = 100.0
	pm.initial_velocity_min = 2.5
	pm.initial_velocity_max = 6.5
	pm.damping_min = 3.5
	pm.damping_max = 6.0
	pm.gravity = Vector3(0, 1.0, 0)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 0.9
	pm.scale_max = 1.4
	pm.scale_curve = _curve(Vector2(0.0, 0.75), Vector2(1.0, 1.45))
	pm.color = Color(2.8, 1.0, 0.30)
	pm.color_ramp = _ramp(
		[0.0, 0.25, 0.62, 1.0],
		[Color(1.0, 0.95, 0.80, 1.0), Color(1.0, 0.62, 0.22, 1.0),
		 Color(0.75, 0.22, 0.05, 0.7), Color(0.25, 0.06, 0.01, 0.0)])
	p.material_override = _style_mat("火焰团.png", Color.WHITE, {"edge_px": 0.0})
	return p


# ============================ 抛射层 ============================

## 明亮火星：有重力、有阻尼，落下来的时候能看见抛物线。
## 这一层是"爆炸之后"最主要的动感来源。
func _spark_hot() -> GPUParticles3D:
	var p := _base("火星亮", 44, 0.85, 1.0)
	var pm: ParticleProcessMaterial = p.process_material
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.16
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 100.0
	pm.initial_velocity_min = 4.5
	pm.initial_velocity_max = 10.0
	pm.gravity = Vector3(0, -16, 0)
	pm.damping_min = 0.6
	pm.damping_max = 1.4
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 0.14
	pm.scale_max = 0.26
	pm.scale_curve = _curve(Vector2(0.0, 1.0), Vector2(1.0, 0.45))
	pm.color = Color(3.8, 1.95, 0.70)
	pm.alpha_curve = _alpha([Vector2(0.0, 1.0), Vector2(0.55, 0.85), Vector2(1.0, 0.0)])
	p.material_override = _style_mat("火星.png", Color.WHITE, {"edge_px": 0.0})
	return p


## 暗火星：烧尽的碳屑，比亮火星慢、暗、活得久。
## 只有亮火星的话，爆炸 0.85 秒就干净了 —— 那是"闪光"，不是"烧过"。
func _spark_dark() -> GPUParticles3D:
	var p := _base("火星暗", 30, 1.5, 0.9)
	var pm: ParticleProcessMaterial = p.process_material
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.20
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 100.0
	pm.initial_velocity_min = 3.0
	pm.initial_velocity_max = 7.0
	pm.gravity = Vector3(0, -18, 0)
	pm.damping_min = 0.3
	pm.damping_max = 0.9
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 0.18
	pm.scale_max = 0.34
	pm.color = Color(0.22, 0.14, 0.10)
	pm.alpha_curve = _alpha([Vector2(0.0, 0.0), Vector2(0.08, 0.9), Vector2(1.0, 0.0)])
	p.material_override = _style_mat("火星.png", Color.WHITE, {"edge_px": 0.0})
	return p


## 烟：慢慢鼓起来再散掉的深色团。它负责把爆炸尾巴拖到 2 秒以后。
## 时间最短的那层决定"爆炸什么时候算结束"，所以这层必须活得最久。
func _smoke() -> GPUParticles3D:
	var p := _base("烟", 16, 1.6, 0.8)
	var pm: ParticleProcessMaterial = p.process_material
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.35
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 1.4
	pm.initial_velocity_max = 3.2
	pm.damping_min = 1.0
	pm.damping_max = 1.8
	pm.gravity = Vector3(0, 1.2, 0)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 0.9
	pm.scale_max = 1.3
	pm.scale_curve = _curve(Vector2(0.0, 1.0), Vector2(1.0, 2.4))
	pm.color = Color(0.17, 0.16, 0.15)
	pm.alpha_curve = _alpha([Vector2(0.0, 0.0), Vector2(0.18, 0.48),
		Vector2(0.6, 0.22), Vector2(1.0, 0.0)])
	p.material_override = _style_mat("火焰团.png", Color.WHITE, {"hot_add": 0.0, "hot_gain": 1.15, "cold_gain": 0.55, "band_a": 0.35, "band_b": 0.70})
	return p


# ============================ 贴地层 ============================

## 四块贴地贴花。顺序就是挂进场景的顺序，绘制先后由每个材质的 render_priority 定。
func _pads() -> Array[MeshInstance3D]:
	return [
		_pad("冲击环", "冲击环.png", {
			"life": 0.45, "hold": 0.15,
			"alpha_start": 0.60, "alpha_end": 0.0,
			"scale_start": 0.80, "scale_end": 3.40,
			"color": Color(1.90, 0.75, 0.25),
			"priority": 3,
			"over": {"edge_px": 0.022},
		}),
		_pad("焦痕暗", "爆裂.png", {
			"life": 2.80, "hold": 0.45,
			"alpha_start": 1.00, "alpha_end": 0.0,
			"scale_start": 2.20, "scale_end": 2.20,
			"color": Color(0.055, 0.046, 0.040),
			"priority": 0,
			# 焦痕本身就是黑的：不能再加高光色阶，也不需要描边
			"over": {"hot_add": 0.0, "hot_gain": 1.0, "cold_gain": 0.75, "edge_px": 0.0},
		}),
		_pad("余烬", "爆裂.png", {
			"life": 1.50, "hold": 0.10,
			"alpha_start": 0.85, "alpha_end": 0.0,
			"scale_start": 1.60, "scale_end": 1.55,
			"color": Color(1.30, 0.30, 0.05),
			"priority": 1,
			"over": {"edge_px": 0.010},
		}),
		_pad("焦痕亮", "爆裂.png", {
			"life": 0.60, "hold": 0.05,
			"alpha_start": 1.00, "alpha_end": 0.0,
			"scale_start": 1.90, "scale_end": 1.80,
			"color": Color(2.40, 0.75, 0.16),
			"priority": 2,
			"over": {"edge_px": 0.012},
		}),
	]

## 一块贴在地上的贴花。不是粒子 —— 非 billboard 的粒子四边形在 Godot 里画不出来
## （四组对照实测只有 billboard 的两种能看见），而焦痕必须平躺贴地，所以自己做。
##
## 网格是一块盒子（BoxMesh size=1），只当"覆盖投影范围"的壳用，实际画哪一笔全在着色器里
## 读深度缓冲决定。top_level = true 让它不吃根节点的缩放，盒子不会被竖直方向拉长。
func _pad(node_name: String, tex: String, cfg: Dictionary) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	mi.mesh = box
	mi.set_script(load(PAD_SCRIPT))
	mi.set("life", cfg["life"])
	mi.set("hold", cfg["hold"])
	mi.set("alpha_start", cfg["alpha_start"])
	mi.set("alpha_end", cfg["alpha_end"])
	mi.set("scale_start", cfg["scale_start"])
	mi.set("scale_end", cfg["scale_end"])

	var mat := _proj_mat(tex, cfg["color"], cfg.get("over", {}))
	# 四块贴花投的是同一片地，深度排不出先后；不指定绘制顺序的话每帧都可能换，黑焦痕会盖掉上面几层
	mat.render_priority = int(cfg["priority"])
	mi.material_override = mat
	return mi


## 贴地贴花的材质。和 _style_mat 的区别只有着色器：
## 这边从深度缓冲还原世界坐标做投影采样，粒子那边直接用网格 UV。
## center / dir / half_len / half_wid 由 贴地贴片.gd 在 play() 里按爆炸点写进来，这里只给占位值。
func _proj_mat(tex: String, tint: Color, over: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	# 池子里 16 个爆炸各拿一份，改参数不会互相串
	m.resource_local_to_scene = true
	m.shader = load(PROJ_SHADER)
	m.set_shader_parameter("main_tex", load(TEX + tex))
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("center", Vector3.ZERO)
	m.set_shader_parameter("dir", Vector2(1.0, 0.0))
	m.set_shader_parameter("half_len", 1.0)
	m.set_shader_parameter("half_wid", 1.0)
	m.set_shader_parameter("half_height", 4.0)
	var cfg: Dictionary = STYLES[STYLE]
	for k in cfg:
		m.set_shader_parameter(k, cfg[k])
	for k in over:
		m.set_shader_parameter(k, over[k])
	return m


# ============================ 光照 ============================

## 火光：命中那一下把周围照亮。0.25 秒衰减，和粒子不是同一个时间尺度。
func _light() -> OmniLight3D:
	var l := OmniLight3D.new()
	l.name = "火光"
	l.light_color = Color(1.0, 0.52, 0.16)
	l.light_energy = 10.0
	l.omni_range = 9.0
	l.omni_attenuation = 1.2
	l.light_specular = 0.2
	l.shadow_enabled = false
	l.light_bake_mode = Light3D.BAKE_DISABLED
	l.visible = false
	return l


# ============================ 通用零件 ============================

## 一次性爆发粒子的公共壳子。local_coords 保持 true：爆发点固定不动，
## 粒子留在原地散开，比跟着世界坐标漂更稳（也不需要在挪根节点时同步）。
func _base(node_name: String, amount: int, life: float, explosiveness: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = node_name
	p.emitting = false
	p.amount = amount
	p.lifetime = life
	p.one_shot = true
	p.explosiveness = explosiveness
	p.fixed_fps = 60
	p.local_coords = true
	p.visibility_aabb = AABB(Vector3(-5, -5, -5), Vector3(10, 10, 10))
	p.process_material = ParticleProcessMaterial.new()
	p.draw_pass_1 = QuadMesh.new()
	return p


## 风格化粒子材质。over 用来给个别层做覆盖 —— 比如火星太小不需要描边，
## 烟不能加高光。
func _style_mat(tex: String, tint: Color, over: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	# 池子里 16 个爆炸各拿一份，改参数不会互相串
	m.resource_local_to_scene = true
	m.shader = load(STYLE_SHADER)
	m.set_shader_parameter("main_tex", load(TEX + tex))
	m.set_shader_parameter("tint", tint)
	var cfg: Dictionary = STYLES[STYLE]
	for k in cfg:
		m.set_shader_parameter(k, cfg[k])
	for k in over:
		m.set_shader_parameter(k, over[k])
	return m


## 缩放曲线。Curve 新建时是空的，必须自己 add_point，不然 set_point_offset 越界。
func _curve(a: Vector2, b: Vector2) -> CurveTexture:
	var c := Curve.new()
	c.max_value = 4.0
	c.add_point(a)
	c.add_point(b)
	var t := CurveTexture.new()
	t.curve = c
	return t


## alpha 曲线：直接按 (时间比例, alpha) 点列画，不用猜首尾。
func _alpha(points: Array) -> CurveTexture:
	var c := Curve.new()
	c.max_value = 1.0
	for pt in points:
		c.add_point(pt)
	var t := CurveTexture.new()
	t.curve = c
	return t


## 颜色梯度：粒子的色相在整个生命周期里怎么走。
func _ramp(offsets: Array, colors: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	var t := GradientTexture1D.new()
	t.gradient = g
	return t
