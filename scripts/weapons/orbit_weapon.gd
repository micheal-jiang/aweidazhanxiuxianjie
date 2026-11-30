class_name OrbitWeapon
extends WeaponBase
## 环绕武器：若干实体绕着玩家转，碰到谁伤谁。
## 覆盖：绕体石（3 个石块）、护身符（2 片盾）。
##
## 和投射物不一样：它没有冷却、没有飞行结束，是**常驻**的。
## 所以不用 WeaponBase 的 _try_fire 计时，直接在自己的 _process 里转。
##
## 单个敌人有独立命中冷却 —— 否则站在怪堆里每帧都结算，伤害会翻几十倍。

const HIT_CD: float = 0.35        # 同一个敌人被同一颗球再打一次的间隔
const VISUAL_R: float = 0.30

var _angle: float = 0.0
var _fx: Array = []               # 槽位号
var _hit_cd: Dictionary = {}      # 敌人下标 -> 剩余冷却
var _buf: Array = []


func _ready() -> void:
	set_process(true)


func _process(delta: float) -> void:
	if ctx == null or def == null:
		return
	if _fx.is_empty():
		_spawn_orbs()
	_angle = fmod(_angle + def.speed * delta, TAU)
	_tick_cooldowns(delta)
	_move_and_hit()


func _spawn_orbs() -> void:
	var n: int = count()
	if ctx.orb_budget_left() < n:
		return
	for i in range(n):
		var p: Vector3 = ctx.player.global_position
		var fx: int = ctx.vfx.orb_spawn(elem(), p, VISUAL_R * size_mult(), Vector3.FORWARD)
		ctx.claim_orb()
		_fx.append(fx)


func _slot_pos(i: int) -> Vector3:
	var n: int = _fx.size()
	var a: float = _angle + TAU * float(i) / maxf(1.0, float(n))
	var r: float = radius_value()
	var p: Vector3 = ctx.player.global_position
	var x: float = p.x + cos(a) * r
	var z: float = p.z + sin(a) * r
	return Vector3(x, ctx.ground_y(x, z) + 0.55, z)


func _move_and_hit() -> void:
	var dmg: float = final_damage()
	var hit_r: float = 0.85 * size_mult()
	for i in range(_fx.size()):
		var p: Vector3 = _slot_pos(i)
		ctx.vfx.orb_move(elem(), int(_fx[i]), p)
		_buf.clear()
		ctx.mgr.sphere_overlaps(p, hit_r, _buf)
		for t in _buf:
			var k: int = int(t)
			if float(_hit_cd.get(k, 0.0)) > 0.0:
				continue
			_hit_cd[k] = HIT_CD
			hit_one(k, dmg)


func _tick_cooldowns(delta: float) -> void:
	if _hit_cd.is_empty():
		return
	var dead: Array = []
	for k in _hit_cd:
		var v: float = float(_hit_cd[k]) - delta
		if v <= 0.0:
			dead.append(k)
		else:
			_hit_cd[k] = v
	for k in dead:
		_hit_cd.erase(k)


func _exit_tree() -> void:
	for fx in _fx:
		ctx.vfx.orb_release(elem(), int(fx))
		ctx.release_orb()
	_fx.clear()
