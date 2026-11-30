extends Node3D
class_name ShrineManager
## 充值神龛。站进圈里约 10 秒充满，然后给一项**永久**属性加成。
##
## 为什么是"站定 10 秒"而不是按一下就走：
## 充能期间会被怪推出去、会被打断，于是神龛天然变成一次
## 「我要不要现在去拿这个 buff」的赌注 —— 这是它唯一的设计价值。
##
## 加成不进卡池，单独存在 Progression.shrine_bonus 里，
## recalc() 每次都重放一遍。加过就拿不掉，和 Megabonk 一致。

const COUNT: int = 14
const SHRINE_MODEL := preload("res://模型资源/地图元素-传送门之类/聚灵阵.glb")
## 模型原始 1.0 宽 x 0.578 厚。
## ⚠️ 直径不能大：沙丘的坡度在 6 米落差内变化，5.2 米的刚性圆盘会被地形
## 从中间切开（一侧埋进去、一侧翘起来）。3.4 米是能大致贴合的上限。
## 模型原始尺寸 1.00 × 0.58 × 1.00 米（是立体的石台，不是平面阵纹）。
## y 也要放大 —— 之前写 0.06 把它压成了 3.5 厘米厚的一张纸。
## 5.5 × 0.58 × 2.2 ≈ 1.28 米高，玩家能一脚跨进去。
const MODEL_SCALE := Vector3(5.5, 2.2, 5.5)

const RADIUS: float = 2.7
const CHARGE_TIME: float = 5.0
## 离开圈后进度按这个倍率往下掉（不是立刻清零，否则一次小位移就白站）
const DECAY_RATE: float = 1.6
const SPAWN_MIN_R: float = 40.0
const SPAWN_MAX_R: float = 230.0

## 神龛能给的属性。数值取 Megabonk 的神龛单次值。
const POOL: Array = [
	[&"max_hp", "add", 15.0, "生命上限 +15"],
	[&"damage_mult", "add", 0.12, "伤害 +12%"],
	[&"attack_speed", "add", 0.06, "攻速 +6%"],
	[&"move_speed", "add", 0.08, "移速 +8%"],
	[&"crit_chance", "add", 0.05, "暴击率 +5%"],
	[&"armor", "add", 0.05, "护甲 +5%"],
	[&"evasion", "add", 0.05, "闪避 +5%"],
	[&"lifesteal", "add", 0.06, "吸血 +6%"],
	[&"projectile_count", "add", 1.0, "投射物 +1"],
	[&"size", "add", 0.08, "体积 +8%"],
	[&"luck", "add", 0.05, "幸运 +5%"],
	[&"xp_gain", "add", 0.075, "经验 +7.5%"],
	[&"shield", "add", 5.0, "护盾 +5"],
	[&"regen", "add", 20.0, "回复 +20/分"],
]

var _prog: Progression = null
var _player: Node3D = null
var _shrines: Array = []     # [{node, label, done, charge, tick}]
var _mat_idle: StandardMaterial3D = null
var _mat_done: StandardMaterial3D = null
var _stage: int = -1
var _sfx: Sfx = null

## 充能音：12.5 秒的持续嗡鸣，进圈播、出圈停、完成停。
## 比"用 pickup 打节拍"自然得多 —— 那个听着像电子计数器。
const CHARGE_SFX := preload("res://特效/音效/聚灵阵.ogg")
const CHARGE_SFX_DB: float = -7.0

var _charge_player: AudioStreamPlayer = null


func setup(prog: Progression, player: Node3D, sfx: Sfx = null) -> void:
	_prog = prog
	_player = player
	_sfx = sfx

	_mat_idle = StandardMaterial3D.new()
	# 用模型自带的盘面贴图。之前只给了纯色，等于把贴图整个盖掉了。
	_mat_idle.albedo_texture = load("res://模型资源/地图元素-传送门之类/聚灵阵_聚灵阵_basecolor.jpg")
	# albedo_color 是**乘数**，必须是白色，否则贴图会被染色
	_mat_idle.albedo_color = Color.WHITE
	_mat_idle.roughness = 0.55
	# 自发光让它在沙漠里能跳出来（贴图本身是灰白的，靠 emission 加色）
	_mat_idle.emission_enabled = true
	_mat_idle.emission = Color(0.30, 0.95, 0.80)
	_mat_idle.emission_energy_multiplier = 0.55

	_mat_done = StandardMaterial3D.new()
	_mat_done.albedo_texture = _mat_idle.albedo_texture
	# 压暗成灰，表示"已取"
	_mat_done.albedo_color = Color(0.42, 0.44, 0.48)
	_mat_done.roughness = 0.9
	_mat_done.emission_enabled = false

	# 充能音播放器。全局一个就够 —— 玩家一次只能站进一个圈。
	if _charge_player == null:
		_charge_player = AudioStreamPlayer.new()
		_charge_player.stream = CHARGE_SFX
		_charge_player.volume_db = CHARGE_SFX_DB
		_charge_player.bus = &"Master"
		add_child(_charge_player)

	for i in range(COUNT):
		_shrines.append(_make_shrine())


func _make_shrine() -> Dictionary:
	var root := Node3D.new()
	add_child(root)

	# 用**环**而不是实心圆盘：实心盘在远处会糊成一摊蓝色的水洼，
	# 环一眼就能看出"站进这个圈里"，而且不挡脚下的地形。
	var disc := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = RADIUS - 0.14
	tm.outer_radius = RADIUS
	tm.rings = 48
	tm.ring_segments = 6
	disc.mesh = tm
	disc.material_override = _mat_idle
	# TorusMesh 默认就躺在 XZ 平面，不需要旋转。
	# 原来写了 rotation.x = -PI/2，把环竖起来成了一根"彩虹"。
	disc.position.y = 0.06
	root.add_child(disc)

	# 聚灵阵模型铺在地上
	var model: Node3D = SHRINE_MODEL.instantiate()
	model.scale = MODEL_SCALE
	root.add_child(model)

	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 44
	label.pixel_size = 0.006
	label.outline_size = 12
	label.position.y = 2.8
	root.add_child(label)

	return {"node": root, "disc": disc, "label": label,
		"done": false, "charge": 0.0}


func place_all() -> void:
	for s in _shrines:
		var p: Vector3 = _player.global_position
		var x := 0.0
		var z := 0.0
		var gy := 0.0
		# 石盘 3.4 米宽，对石头比其它物件敏感得多 —— 多试几次
		var ok := false
		for _attempt in range(16):
			var a: float = randf() * TAU
			var r: float = randf_range(SPAWN_MIN_R, SPAWN_MAX_R)
			x = p.x + cos(a) * r
			z = p.z + sin(a) * r
			var flat := Vector2(x, z)
			var rel: Vector2 = flat - MapBounds.CENTER
			if rel.length() > MapBounds.RADIUS:
				rel = rel.limit_length(MapBounds.RADIUS)
				flat = rel + MapBounds.CENTER
				x = flat.x
				z = flat.y
			gy = float(_player.ground_height_at(x, z))
			# 石盘有半径，除了中心还要查四个边角
			if DecorProbe.blocked(x, z, gy):
				continue
			if DecorProbe.blocked(x + RADIUS, z, gy) or DecorProbe.blocked(x - RADIUS, z, gy):
				continue
			if DecorProbe.blocked(x, z + RADIUS, gy) or DecorProbe.blocked(x, z - RADIUS, gy):
				continue
			ok = true
			break
		if not ok:
			push_warning("[神龛] 16 次都没找到空地，这个石盘会压到石头")
		# 聚灵阵是压扁的盘子（scale y=0.06），本身几乎贴地
		(s["node"] as Node3D).global_position = Vector3(x, gy + 0.015, z)


func _process(delta: float) -> void:
	if _player == null or _prog == null:
		return
	# 每关重置：神龛是一次性的，不重置的话第 2 关开始场上全是"已取"的废柱子。
	if _stage != int(_prog.stage):
		_stage = int(_prog.stage)
		_reset_stage()
	var me: Vector3 = _player.global_position
	for s in _shrines:
		if bool(s["done"]):
			continue
		var d: float = (s["node"] as Node3D).global_position.distance_to(me)
		var inside: bool = d <= RADIUS
		var charge: float = float(s["charge"])
		if inside:
			charge += delta
			# 充能音：进圈播一次（12.5 秒够覆盖 5 秒读条），出圈停
			if _charge_player != null and not _charge_player.playing:
				# 淡入 0.35 秒。直接 play() 会从满音量"啪"地响起，很刺耳。
				_charge_player.volume_db = -40.0
				_charge_player.play()
				create_tween().tween_property(
					_charge_player, "volume_db", CHARGE_SFX_DB, 0.35)
		else:
			charge = maxf(0.0, charge - delta * DECAY_RATE)
			if _charge_player != null and _charge_player.playing:
				# 淡出再停，否则"咔"一下截断会有爆音
				var tw := create_tween()
				tw.tween_property(_charge_player, "volume_db", -40.0, 0.2)
				tw.tween_callback(_charge_player.stop)
		s["charge"] = charge
		var lbl: Label3D = s["label"]
		lbl.text = "充能 %d%%" % int(minf(charge / CHARGE_TIME, 1.0) * 100.0)
		lbl.modulate = Color(0.6, 0.85, 1.0) if inside else Color(0.6, 0.85, 1.0, 0.6)
		if charge >= CHARGE_TIME:
			_complete(s)


## 全部恢复成可充能，并重新撒位置。
func _reset_stage() -> void:
	for s in _shrines:
		s["done"] = false
		s["charge"] = 0.0
		(s["disc"] as MeshInstance3D).material_override = _mat_idle
		(s["label"] as Label3D).text = ""
	place_all()


func _complete(s: Dictionary) -> void:
	s["done"] = true
	s["charge"] = CHARGE_TIME
	(s["disc"] as MeshInstance3D).material_override = _mat_done
	(s["label"] as Label3D).text = "已取"
	# 先掐掉读条音，再报完成音 —— 不然两个叠在一起
	if _charge_player != null and _charge_player.playing:
		_charge_player.stop()
	if _sfx != null:
		_sfx.play(&"levelup", -4.0)

	var pick: Array = POOL[randi() % POOL.size()]
	# regen 在 StatSheet 里的 key 叫 hp_regen
	var key: StringName = pick[0]
	if key == &"regen":
		key = &"hp_regen"
	_prog.add_shrine_bonus(key, String(pick[1]), float(pick[2]), String(pick[3]))
	print("[神龛] %s" % pick[3])
