extends Node3D
## 特效总管 —— 游戏逻辑唯一能接触的特效入口。
##
## 放在 arena 场景里（节点名 VFX）。scripts/ 下的游戏代码只调这里的公开方法，
## 不直接碰粒子、材质、贴图。想换一套视觉，改 特效/ 文件夹里的东西就行，
## 游戏逻辑一行都不用动。
##
## 池化：预制体在 _ready 时全部建好并隐藏，用的时候轮着播。
## 运行期不实例化、不销毁节点，避免战斗里反复创建对象掉帧。
##
## 对外只暴露两种东西：一个"播一下"的动作（爆炸 / 剑气痕迹），和一个槽位号（弹体 / 飞剑）。
## 槽位号是整数，游戏逻辑拿不到节点，也就没法绕过这里去改特效。
##
## 四类东西长得像但寿命模型不同，所以各有一套：
##   爆发（burst）—— 播一遍自己收，一次性
##   弹体（orb）—— 有槽位号，跟着弹道挪，用完还回来
##   飞剑（sword）—— 同弹体，只是剑走直线、朝向定死
##   贴地痕迹（scar）—— 一次性，但数量多、互相重叠，轮转复用
##
## 爆发和弹体按**元素**分族。每族用哪个预制体、池子多大，
## 全在 burst_scenes / orb_scenes 两个数组里按顺序排 —— 加第二族（冰、雷、风）
## 只要往 Element 枚举和这两个数组末尾各加一项，本脚本的逻辑一行都不用动。

## 元素族。下标同时是 burst_scenes / orb_scenes 的下标，
## 三处靠顺序对齐 —— _ready() 会检查长度，配不齐直接报错，不静默降级。
## 目前只有火。冰族整套已经删掉（2026-11-09），只剩火球一张弹体卡。
enum Element { FIRE }

## 命中爆发，按元素排列：FIRE = 火球爆炸。
@export var burst_scenes: Array[PackedScene] = [
	preload("res://特效/预制体/火球爆炸.tscn"),
]
## 每种元素各自同时存在的爆炸实例数。一次爆炸要演 2.8 秒（贴痕 + 烟），
## 攻速上来后一秒能炸两三下，池子小了会把还没演完的爆炸抢去重播。
@export var burst_pool: int = 16

## 弹体本体，按元素排列：FIRE = 火球本体。
@export var orb_scenes: Array[PackedScene] = [
	preload("res://特效/预制体/火球本体.tscn"),
]
## 每种元素各自同时在飞的球数。武器系统按 orb_capacity() 建自己的槽位表，
## 数量只在这里定义。
@export var orb_pool: int = 16

## 飞剑本体（御剑弹道）。想换整套外形，在检查器里改这个引用。
@export var sword_scene: PackedScene = preload("res://特效/预制体/飞剑.tscn")
## 同时在飞的剑数（峰值：5 剑 × 0.36s × 2 发/秒 ≈ 4 把）。
@export var sword_pool: int = 16

## 剑气犁地的一道痕迹。
@export var scar_scene: PackedScene = preload("res://特效/预制体/剑痕.tscn")
## 同时存在的痕迹数。一条活 1.4 秒、一次出鞘能犁好几道，8 条够用；
## 轮转复用 —— 超了就先抢最早的那条。
@export var scar_pool: int = 8

## 击杀碎片池。**割草游戏的满足感有一半在"敌人炸开"这一下**，
## 敌人只是 visible = false 会像关灯一样安静。
## 用一个共享的池子轮转播，不按元素分 —— 碎片只有"普通/精英"两种颜色。
@export var death_pool: int = 28

var _bursts: Array = []         # [元素] -> Array[Node]
var _burst_cursor: Array = []   # [元素] -> int

var _orbs: Array = []           # [元素] -> Array[Node]
var _orb_free: Array = []       # [元素] -> Array[int]（空闲槽位栈）

var _swords: Array = []
var _sword_free: Array = []

var _scars: Array = []
var _scar_cursor: int = 0

## 元素配色。**只染色，不换预制体** —— 六种行为类共用火球/爆炸那两套场景，
## 冰、雷、毒靠改材质参数和粒子渐变区分。
## 以后真做了分元素预制体，把 _family() 改成 [0,1,2,3,4] 即可，调用方一行都不用动。
## core 会被喂给 albedo，超过 1.0 就是 HDR —— 配合 glow 后处理直接烧成白团。
## 原来火是 2.2、冰 2.4，整屏都是过曝光斑。现在统一压到 1.0~1.15：
## 只留一点点辉光轮廓，颜色靠色相区分而不是靠亮度。
const ELEM_TINT: Array = [
	{"core": Color(1.15, 0.55, 0.14), "edge": Color(0.95, 0.22, 0.03), "light": Color(1.0, 0.55, 0.20)},  # 火
	{"core": Color(0.45, 1.05, 1.15), "edge": Color(0.10, 0.50, 1.00), "light": Color(0.40, 0.80, 1.00)}, # 冰
	{"core": Color(1.10, 0.95, 0.35), "edge": Color(0.55, 0.40, 1.00), "light": Color(0.85, 0.75, 1.00)}, # 雷
	{"core": Color(0.50, 1.10, 0.45), "edge": Color(0.10, 0.60, 0.20), "light": Color(0.40, 1.00, 0.40)}, # 毒
	{"core": Color(1.05, 0.98, 0.92), "edge": Color(0.55, 0.55, 0.65), "light": Color(0.90, 0.90, 1.00)}, # 中性
]
var _ramps: Array = []

var _deaths: Array = []
var _death_cursor: int = 0
var _mat_death_normal: StandardMaterial3D = null
var _mat_death_elite: StandardMaterial3D = null


func _ready() -> void:
	var n: int = Element.size()
	if burst_scenes.size() != n or orb_scenes.size() != n:
		push_error("[特效总管] burst_scenes 有 %d 项、orb_scenes 有 %d 项，但 Element 有 %d 种 —— 检查器里没按元素配齐" % [
			burst_scenes.size(), orb_scenes.size(), n])
		return

	for e in range(n):
		_bursts.append(_build_pool(burst_scenes[e], burst_pool))
		_burst_cursor.append(0)
		_orbs.append(_build_pool(orb_scenes[e], orb_pool))
		var free: Array = []
		for i in range(orb_pool):
			free.append(i)
		_orb_free.append(free)

	_swords = _build_pool(sword_scene, sword_pool)
	for i in range(_swords.size()):
		_sword_free.append(i)
	_scars = _build_pool(scar_scene, scar_pool)
	_build_death_pool()

	# ⚠️ 必须给每个实例复制一份材质。
	# 预制体里的 ShaderMaterial / ParticleProcessMaterial 默认是**共享资源**：
	# 5 个弹体实例指向同一份材质，给其中一个改颜色就是给全部改颜色 ——
	# 表现是「五种元素全是同一个颜色，而且是最后一个染的那个」。
	for arr in [_orbs, _bursts]:
		for fam in arr:
			for node in fam:
				_localize_materials(node)


func _build_pool(scene: PackedScene, count: int) -> Array:
	var out: Array = []
	for i in range(count):
		var n = scene.instantiate()
		n.visible = false
		add_child(n)
		out.append(n)
	return out


## 地形（TerraBrush）。爆发和剑痕都要靠它知道地面在哪一高度 ——
## Decal 是从自己的 AABB 往下投的，盒子不压在真实地面上就投不到。
## 必须在第一次 burst_impact / scar_mark 之前调用，arena 在 _ready 里注入。
func set_terrain(t: Node) -> void:
	for e in range(_bursts.size()):
		for b in _bursts[e]:
			b.set_terrain(t)
	for s in _scars:
		s.set_terrain(t)


# ---------------- 爆发 ----------------

## 在 pos 处按元素炸开。radius 是爆炸半径（米），视觉尺寸跟着它走。
## 贴地痕迹的位置就是爆炸点本身 —— 贴片读深度缓冲往脚下投影，不采样地形。
## 元素 -> 池编号。目前只有火族一套预制体，全部映射到 0。
## 染色的差异在 _tint() 里做，跟池子无关。
func _family(_elem: int) -> int:
	return 0


func burst_impact(elem: int, pos: Vector3, radius: float) -> void:
	var fam: int = _family(elem)
	var nodes: Array = _bursts[fam]
	var idx: int = _burst_cursor[fam]
	_burst_cursor[fam] = (idx + 1) % nodes.size()
	var node: Node3D = nodes[idx]
	node.play(pos, radius)
	_tint(node, elem)


# ---------------- 弹体本体 ----------------

## 该元素的弹体槽位总数。武器系统照这个数建自己的槽位表 ——
## 一个弹体配一个视觉，数量只有这一处定义，避免两边各写一个数字然后偷偷对不上。
func orb_capacity(elem: int) -> int:
	return _orbs[_family(elem)].size()


## 要一个弹体视觉，返回槽位号。radius 决定整个特效的缩放，
## 所以升级把球变大时，外壳、拖尾、碎屑会一起长大。
## dir 是水平飞行方向 —— 火球是圆的，用不上这个参数，留着是给以后的尖头弹体。
func orb_spawn(elem: int, pos: Vector3, radius: float, dir: Vector3) -> int:
	var idx: int = _orb_free[_family(elem)].pop_back()
	_orbs[_family(elem)][idx].play(pos, radius, dir)
	_tint(_orbs[_family(elem)][idx], elem)
	return idx


## 每帧把球挪到新的飞行位置。拖尾靠发射点自己移动产生，这里不用给方向。
func orb_move(elem: int, idx: int, pos: Vector3) -> void:
	_orbs[_family(elem)][idx].move_to(pos)


## 回收槽位。停发射、隐藏、槽位还回池子。
func orb_release(elem: int, idx: int) -> void:
	_orbs[_family(elem)][idx].stop()
	_orb_free[_family(elem)].append(idx)


# ---------------- 飞剑本体 ----------------

## 飞剑槽位总数。和弹体一样，武器系统照这个数建槽位表。
func sword_capacity() -> int:
	return _swords.size()


## 要一个飞剑视觉，返回槽位号。dir 决定剑身朝向，出鞘那一刻就定死。
func sword_spawn(pos: Vector3, dir: Vector3) -> int:
	var idx: int = _sword_free.pop_back()
	_swords[idx].play(pos, dir)
	return idx


## 每帧把剑挪到新的位置。剑只走直线，朝向不变。
func sword_move(idx: int, pos: Vector3) -> void:
	_swords[idx].move_to(pos)


func sword_release(idx: int) -> void:
	_swords[idx].stop()
	_sword_free.append(idx)


# ---------------- 元素染色 ----------------

## 把一棵子树里的材质全部换成实例自己的副本。
## 只处理会被染色碰到的那几类：material_override（绘制）、process_material（粒子）。
func _localize_materials(node: Node) -> void:
	for c in node.get_children():
		if c is GeometryInstance3D:
			var gi := c as GeometryInstance3D
			if gi.material_override != null:
				gi.material_override = gi.material_override.duplicate()
		if c is GPUParticles3D:
			var p := c as GPUParticles3D
			if p.process_material != null:
				p.process_material = p.process_material.duplicate()
		_localize_materials(c)

## 递归把颜色推到每一个能吃的节点上：
##   OmniLight3D          -> 灯光颜色
##   ShaderMaterial       -> core/edge/hot/cool 四个 uniform
##   StandardMaterial3D   -> albedo
##   ParticleProcessMaterial -> 换一条同色渐变（拖尾和火星的颜色全靠它）
##
## 材质是共享的（池里的实例复用），所以染色必须每次生成都刷新一遍，
## 否则上一个元素的颜色会留在下一发上。
func _tint(node: Node, elem: int) -> void:
	if node == null:
		return
	var t: Dictionary = ELEM_TINT[clampi(elem, 0, ELEM_TINT.size() - 1)]
	# core 原值在 2 上下，直接喂会被曝光烧成白；压到 1.2 以内才看得出色相
	var core: Color = t["core"].lightened(0.0)
	core = Color(core.r * 0.95, core.g * 0.95, core.b * 0.95, 1.0)
	var edge: Color = t["edge"]

	for c in node.get_children():
		if c is OmniLight3D:
			(c as OmniLight3D).light_color = t["light"]

		if c is GPUParticles3D:
			var pm := (c as GPUParticles3D).process_material
			if pm is ParticleProcessMaterial and (pm as ParticleProcessMaterial).color_ramp != null:
				(pm as ParticleProcessMaterial).color_ramp = _ramp_for(elem)

		if c is GeometryInstance3D:
			var mat: Material = (c as GeometryInstance3D).material_override
			if mat is ShaderMaterial:
				var sm := mat as ShaderMaterial
				sm.set_shader_parameter("core_color", core)
				sm.set_shader_parameter("edge_color", edge)
				sm.set_shader_parameter("hot_color", core)
				sm.set_shader_parameter("cool_color", edge)
			elif mat is StandardMaterial3D:
				(mat as StandardMaterial3D).albedo_color = core

		_tint(c, elem)


## 每个元素一条渐变：亮 -> 暗 -> 透明。预建一次，之后只换引用，不重新分配。
func _ramp_for(elem: int) -> GradientTexture1D:
	var i: int = clampi(elem, 0, ELEM_TINT.size() - 1)
	if i < _ramps.size():
		return _ramps[i]
	while _ramps.size() <= i:
		_ramps.append(null)
	var t: Dictionary = ELEM_TINT[i]
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	g.colors = PackedColorArray([t["core"], t["edge"], Color(t["edge"].r, t["edge"].g, t["edge"].b, 0.0)])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	_ramps[i] = gt
	return gt


# ---------------- 击杀碎片 ----------------

## 用 CPUParticles3D 而不是 GPUParticles3D：碎片只有十几个、每只活半秒，
## GPU 那份开销全花在管理上不划算；CPU 版还能在代码里直接改颜色，不用做两套场景。
##
## 形状是细长的四边形（0.05 × 0.30），随机角度 —— 飞出去像手绘的短笔画，
## 而不是一堆小方块。这是"手绘动漫风"最便宜的一处落地。
func _build_death_pool() -> void:
	_mat_death_normal = _death_material(Color(1.0, 0.32, 0.16), Color(0.55, 0.08, 0.06))
	_mat_death_elite = _death_material(Color(1.0, 0.82, 0.28), Color(0.70, 0.42, 0.05))

	var q := QuadMesh.new()
	q.size = Vector2(0.11, 0.24)

	for i in range(death_pool):
		var p := CPUParticles3D.new()
		p.name = "Death_%d" % i
		p.emitting = false
		p.one_shot = true
		p.amount = 16
		p.lifetime = 0.52
		p.explosiveness = 1.0
		p.mesh = q
		p.material_override = _mat_death_normal
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.direction = Vector3.UP
		p.spread = 180.0
		p.initial_velocity_min = 2.4
		p.initial_velocity_max = 7.2
		p.gravity = Vector3(0.0, -16.0, 0.0)
		p.damping_min = 1.0
		p.damping_max = 2.5
		p.scale_amount_min = 0.85
		p.scale_amount_max = 1.9
		p.angle_min = -70.0
		p.angle_max = 70.0
		p.angular_velocity_min = -540.0
		p.angular_velocity_max = 540.0
		add_child(p)
		_deaths.append(p)


func _death_material(dark: Color, hot: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = false
	m.albedo_color = hot
	m.emission_enabled = true
	m.emission = dark
	m.emission_energy_multiplier = 1.4
	return m


## 敌人炸开。elite 换金色、碎片多一点、飞得更远。
## 轮转复用 —— 超了就直接抢最早那个，视觉上"新的盖住旧的"看不出问题。
func death_burst(pos: Vector3, elite: bool) -> void:
	if _deaths.is_empty():
		return
	var p: CPUParticles3D = _deaths[_death_cursor]
	_death_cursor = (_death_cursor + 1) % _deaths.size()
	p.global_position = pos
	p.material_override = _mat_death_elite if elite else _mat_death_normal
	p.amount = 28 if elite else 16
	p.initial_velocity_max = 11.0 if elite else 7.2
	p.scale_amount_max = 3.4 if elite else 2.4
	p.restart()
	p.emitting = true


# ---------------- 贴地痕迹 ----------------

## 从 from 沿 dir 犁出 length 米的一道剑气痕迹。
## 痕迹自己沿路径采样地形，把 Decal 的盒子套在那段起伏上 —— 这里只给世界里的路径。
func scar_mark(from: Vector3, dir: Vector3, length: float) -> void:
	var s = _scars[_scar_cursor]
	_scar_cursor = (_scar_cursor + 1) % _scars.size()
	s.play(from, dir, length)
