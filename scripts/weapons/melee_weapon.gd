class_name MeleeWeapon
extends WeaponBase
## 近战武器。**一把代码覆盖 5 把**：
##
##   飞剑      arc60  range18  pierce2      扇形挥砍
##   豪侠剑    arc90  range20  pierce3      前方多目标 + 剑气
##   斩魄刀    arc25  range16  pierce1 高攻速  锁敌速斩
##   凶煞剑    arc180 range14  pierce4      前后双向
##   收割镰    arc360 range9   pierce99     全周横扫
##
## 实现方式：以玩家为球心取范围内全部敌人，再按「与瞄准方向的夹角」筛一遍。
## 不做真实挥砍动画判定 —— 割草类里近战是"范围伤害 + 剑气视觉"，
## 逐帧扫掠判定既贵又难平衡。

const SWORD_VISUAL_SPEED: float = 90.0

## 处于飞行中的装饰性剑气：[{pos, dir, remain, fx}]
var _waves: Array = []
var _cand: Array = []


func _try_fire() -> bool:
	var origin: Vector3 = ctx.player.global_position + Vector3(0.0, 1.0, 0.0)
	var target: int = ctx.nearest(origin, range_value())
	if target < 0:
		return false

	var aim: Vector3 = dir_flat_to(target, origin)
	var r: float = range_value()
	var half_cos: float = cos(deg_to_rad(clampf(def.spread_deg, 1.0, 360.0)) * 0.5)

	# 候选：以玩家为中心的一个球
	_cand.clear()
	ctx.mgr.sphere_overlaps(ctx.player.global_position, r, _cand)
	if _cand.is_empty():
		return false

	# 按角度筛 + 按距离排序（穿透取最近的几个）
	var picked: Array = []
	for t in _cand:
		var to: Vector3 = ctx.body_pos(int(t)) - ctx.player.global_position
		to.y = 0.0
		if to.length_squared() < 0.0001:
			picked.append({"idx": int(t), "d": 0.0})
			continue
		if half_cos < 0.999:
			var dot: float = to.normalized().dot(aim)
			# 双向：正反两个半圆都算
			if def.spread_deg >= 170.0 and def.spread_deg < 350.0:
				if absf(dot) < half_cos:
					continue
			elif dot < half_cos:
				continue
		picked.append({"idx": int(t), "d": to.length()})
	if picked.is_empty():
		return false

	picked.sort_custom(func(a, b): return float(a["d"]) < float(b["d"]))
	var n: int = mini(pierce_value(), picked.size())
	var dmg: float = final_damage()
	for k in range(n):
		hit_one(int(picked[k]["idx"]), dmg)

	_spawn_waves(origin, aim, r, n)
	ctx.vfx.scar_mark(origin, aim, r)
	ctx.events.weapon_fired.emit(def.id, origin, aim)
	return true


## 剑气视觉：数量跟着「打到几个人」走，最多 4 道，避免糊满屏
func _spawn_waves(origin: Vector3, dir: Vector3, dist: float, n: int) -> void:
	var vis: int = clampi(n, 1, 4)
	var right: Vector3 = cam_right()
	for k in range(vis):
		if ctx.vfx.sword_capacity() <= 0:
			return
		var lateral: float = (float(k) - (float(vis) - 1.0) * 0.5) * 0.35
		var start: Vector3 = origin + right * lateral + dir * 0.5
		var fx: int = ctx.vfx.sword_spawn(start, dir)
		_waves.append({
			"pos": start,
			"dir": dir,
			"remain": maxf(dist, 1.0),
			"fx": fx,
		})


func _process(delta: float) -> void:
	_update_waves(delta)
	super._process(delta)


func _update_waves(delta: float) -> void:
	if _waves.is_empty():
		return
	var step: float = SWORD_VISUAL_SPEED * delta
	var i: int = 0
	while i < _waves.size():
		var w: Dictionary = _waves[i]
		var move: float = minf(step, float(w["remain"]))
		var p: Vector3 = w["pos"] + (w["dir"] as Vector3) * move
		w["pos"] = p
		w["remain"] = float(w["remain"]) - move
		ctx.vfx.sword_move(int(w["fx"]), p)
		if float(w["remain"]) <= 0.0:
			ctx.vfx.sword_release(int(w["fx"]))
			_waves.remove_at(i)
			continue
		i += 1


func _exit_tree() -> void:
	for w in _waves:
		ctx.vfx.sword_release(int(w["fx"]))
	_waves.clear()
