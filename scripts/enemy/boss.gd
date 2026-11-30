class_name BossEnemy
extends CharacterBody3D
## 大妖怪：体型巨大、有真实碰撞、会放区域技能。
##
## 为什么不塞进 EnemyManager 的 SoA：
##   那套是纯逻辑槽位（只有 _px/_py/_pz 数组，没有物理体），
##   240 只共用一套分离算法。硬塞一个 4 米体型的进去，
##   互推半径、命中球、分离力全部要按槽位分支，最后 239 只的队形先崩。
##   所以 Boss 单独走 CharacterBody3D，有自己的碰撞和移动。
##
## 技能：地面砸击
##   选玩家当前位置 → 放红色预警圈（2 秒）→ 圈满时对范围内造成伤害
##   预警期间玩家能跑出去，这是设计的核心：给反应窗口。

signal died(pos: Vector3)

## ---- 体型 ----
const MODEL_SCENE := "res://模型资源/狮驼岭/狮子精.glb"
## 原始模型 0.96 米高 → 4.2 米
const BODY_SCALE: float = 4.4
const BODY_HEIGHT: float = 4.2
## 碰撞胶囊半径（米）。比视觉窄一点，不然贴着墙走会卡
const BODY_RADIUS: float = 1.4

## ---- 移动 ----
const MOVE_SPEED: float = 2.6
## 转向速度（弧度/秒）
const TURN_SPEED: float = 3.2
## 与玩家的停止距离（米）。贴太近会一直挤出玩家
const STOP_DIST: float = 2.8

## ---- 战斗 ----
var max_hp: float = 900.0
var hp: float = 900.0
## 技能冷却（秒）
const SKILL_CD: float = 6.5
## 预警时长（秒）—— 玩家有这么久跑出圈
const SKILL_WARN: float = 2.0
## 砸击半径（米）
const SKILL_RADIUS: float = 7.0
## 砸击伤害
const SKILL_DAMAGE: float = 42.0

var _player: Node3D = null
var _model: Node3D = null
var _mesh: MeshInstance3D = null
var _sfx: Sfx = null
var _prog: Node = null
var _vfx: Node3D = null

var _skill_t: float = SKILL_CD * 0.5   # 出场先憋一会儿再放第一个
var _telegraph: Telegraph = null
var _dying: bool = false


func setup(player: Node3D, prog: Node, vfx: Node3D, sfx: Sfx) -> void:
	_player = player
	_prog = prog
	_vfx = vfx
	_sfx = sfx


func _ready() -> void:
	# ---- 碰撞 ----
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = BODY_RADIUS
	cap.height = BODY_HEIGHT
	cs.shape = cap
	cs.position.y = BODY_HEIGHT * 0.5
	add_child(cs)
	collision_layer = 4          # 独立层，玩家 mask 要含 4 才能撞
	collision_mask = 1           # 只和地形碰撞（不挡其他敌人，那是 SoA 的事）

	# ---- 模型 ----
	var ps: PackedScene = load(MODEL_SCENE)
	if ps == null:
		push_error("[Boss] 模型加载失败：%s" % MODEL_SCENE)
		return
	_model = ps.instantiate()
	_model.scale = Vector3.ONE * BODY_SCALE
	add_child(_model)
	for c in _model.find_children("*", "MeshInstance3D", true, false):
		_mesh = c as MeshInstance3D
		break
	if _mesh != null:
		_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	# ---- 预警圈 ----
	_telegraph = Telegraph.new()
	add_child(_telegraph)
	_telegraph.on_fire.connect(_on_skill_fire)


func _physics_process(delta: float) -> void:
	if _dying or _player == null:
		return

	# 追玩家（水平）
	var to: Vector3 = _player.global_position - global_position
	to.y = 0.0
	var d: float = to.length()
	if d > STOP_DIST:
		var dir: Vector3 = to / d
		velocity.x = dir.x * MOVE_SPEED
		velocity.z = dir.z * MOVE_SPEED
		# 转向
		var want_yaw: float = atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, want_yaw, clampf(TURN_SPEED * delta, 0.0, 1.0))
	else:
		velocity.x = 0.0
		velocity.z = 0.0

	velocity.y -= 20.0 * delta        # 重力，防止走下坡时飘起来
	move_and_slide()

	# 贴地：move_and_slide 之后如果离地太远，直接吸回地面（Boss 不做跳跃）
	if _player.has_method("ground_height_at"):
		var gy: float = float(_player.ground_height_at(global_position.x, global_position.z))
		if global_position.y < gy:
			global_position.y = gy
			velocity.y = 0.0

	# 技能计时
	_skill_t -= delta
	if _skill_t <= 0.0:
		_cast_skill()


func _cast_skill() -> void:
	_skill_t = SKILL_CD
	if _player == null:
		return
	# 预警点 = 玩家当前位置。不预判 —— 预判会让"跑出去"变得不可能
	var target: Vector3 = _player.global_position
	if _telegraph != null:
		_telegraph.play(target, SKILL_RADIUS, SKILL_WARN)
	if _sfx != null:
		_sfx.play(&"hit", -3.0, 0.6)     # 低沉一点的"蓄力"提示


func _on_skill_fire() -> void:
	# 圈满了：对范围内造成伤害
	if _player != null:
		var d: float = Vector2(
			_player.global_position.x - _telegraph.global_position.x,
			_player.global_position.z - _telegraph.global_position.z).length()
		if d <= SKILL_RADIUS:
			if _prog != null and _prog.has_method("take_damage"):
				_prog.take_damage(SKILL_DAMAGE)
	if _sfx != null:
		_sfx.play(&"explode", -2.0)
	if _vfx != null and _vfx.has_method("burst_impact"):
		# burst_impact 的第二个参数是**整数元素下标**（特效总管里 enum Element { FIRE } = 0），
		# 传 StringName 会报 "Cannot convert argument 1 from StringName to int"。
		_vfx.burst_impact(0, _telegraph.global_position, SKILL_RADIUS)


## 外部伤害入口。返回 true 表示这次打死了
func take_hit(amount: float) -> bool:
	if _dying:
		return false
	hp -= amount
	if hp <= 0.0:
		_die()
		return true
	return false


func _die() -> void:
	_dying = true
	var p := global_position
	died.emit(p)
	queue_free()


## 玩家伤害入口：Boss 碰到玩家时按秒掉血，不是每帧判定
var _contact_cd: float = 0.0
func _process(delta: float) -> void:
	if _dying or _player == null:
		return
	_contact_cd -= delta
	if _contact_cd > 0.0:
		return
	var d: float = Vector2(
		_player.global_position.x - global_position.x,
		_player.global_position.z - global_position.z).length()
	if d <= BODY_RADIUS + 0.9:
		_contact_cd = 0.8
		if _prog != null and _prog.has_method("take_damage"):
			_prog.take_damage(12.0)
