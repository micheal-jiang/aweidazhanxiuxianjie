class_name DeployWeapon
extends WeaponBase
## 布置型武器：在地上放一片持续生效的场。
## 覆盖：
##   布雷符   前方 2m 布设，敌人靠近就炸（lifetime 长）
##   断岳斧   前方 6m 落地，落地那一下先炸一次，之后滞留
##   焚地靴   脚下不断滴落，移动就形成火焰轨迹（cooldown 极短、lifetime 短）
##   归墟珠   前方放一片大范围的持续伤害场
##   毒瘴瓶   投到前方，落地成毒云（持续伤害）
##
## 一片场 = {pos, radius, left, tick, damage, fx, blast}。
## 场有上限（MAX_FIELDS），到顶后最老的那片直接消失 —— 这是有意的：
## 火焰轨迹本来就是"新的顶掉旧的"，不然跑一圈满地图都是火。

const MAX_FIELDS: int = 16
const VISUAL_R: float = 0.32

var _fields: Array = []
var _buf: Array = []


func _try_fire() -> bool:
	var p: Vector3 = ctx.player.global_position
	var fwd: Vector3 = -ctx.cam.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var place: Vector3 = p + fwd * def.max_range
	place.y = ctx.ground_y(place.x, place.z) + 0.25

	var blast: float = blast_value()
	var dmg: float = final_damage()
	if blast > 0.0:
		ctx.vfx.burst_impact(elem(), place, blast)
		hit_blast(place, blast, dmg)

	if _fields.size() >= MAX_FIELDS:
		_drop(0)

	ctx.claim_orb()
	var fx: int = ctx.vfx.orb_spawn(elem(), place, VISUAL_R * size_mult(), Vector3.FORWARD)
	_fields.append({
		"pos": place,
		"radius": radius_value(),
		"left": maxf(def.lifetime, 0.2),
		"tick": 0.0,
		"damage": dmg,
		"fx": fx,
	})
	ctx.events.weapon_fired.emit(def.id, place, fwd)
	return true


func _process(delta: float) -> void:
	_tick_fields(delta)
	super._process(delta)


func _tick_fields(delta: float) -> void:
	if _fields.is_empty():
		return
	var i: int = 0
	while i < _fields.size():
		var f: Dictionary = _fields[i]
		f["left"] = float(f["left"]) - delta
		if float(f["left"]) <= 0.0:
			_drop(i)
			continue
		f["tick"] = float(f["tick"]) - delta
		if float(f["tick"]) <= 0.0:
			f["tick"] = maxf(def.tick_interval, 0.1)
			_buf.clear()
			ctx.mgr.sphere_overlaps(f["pos"], float(f["radius"]), _buf)
			for t in _buf:
				hit_one(int(t), float(f["damage"]), true)
		i += 1


func _drop(i: int) -> void:
	var f: Dictionary = _fields[i]
	ctx.vfx.orb_release(elem(), int(f["fx"]))
	ctx.release_orb()
	_fields.remove_at(i)


func _exit_tree() -> void:
	for f in _fields:
		ctx.vfx.orb_release(elem(), int(f["fx"]))
		ctx.release_orb()
	_fields.clear()
