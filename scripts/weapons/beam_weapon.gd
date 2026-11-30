class_name BeamWeapon
extends WeaponBase
## 连线武器：拴住最近的目标，伤害「玩家到目标」这条线附近的所有敌人。
## 覆盖：牵星索。
##
## 线本身不是实体，每 tick 沿着线段做一次「点到线段距离」筛选。
## 视觉用贴地剑痕（scar_mark）代 —— 那是一块沿路径铺开的地面贴花，
## 正好能被当成一道持续的光带。

var _buf: Array = []


func _try_fire() -> bool:
	var origin: Vector3 = ctx.player.global_position
	var target: int = ctx.nearest(origin, range_value())
	if target < 0:
		return false

	var end: Vector3 = ctx.aim_pos(target)
	var seg: Vector3 = end - origin
	var seg_len: float = seg.length()
	if seg_len < 0.1:
		return false

	# 线宽 = 体积倍率，默认 1.4m 半宽
	var half_w: float = 1.4 * size_mult()
	var half_w_sq: float = half_w * half_w
	var dmg: float = final_damage()

	_buf.clear()
	ctx.mgr.sphere_overlaps((origin + end) * 0.5, seg_len * 0.5 + half_w, _buf)
	var hit_any := false
	for t in _buf:
		var p: Vector3 = ctx.body_pos(int(t))
		if _dist_sq_to_segment(p, origin, seg, seg_len) > half_w_sq:
			continue
		hit_one(int(t), dmg, true)
		hit_any = true

	# 贴地光带：从玩家脚下指向目标
	var flat: Vector3 = Vector3(seg.x, 0.0, seg.z)
	if flat.length_squared() > 0.01:
		ctx.vfx.scar_mark(origin, flat.normalized(), flat.length())

	if not hit_any:
		return false
	ctx.events.weapon_fired.emit(def.id, origin, seg.normalized())
	return true


## 点到线段的距离平方。线段从 a 出发，向量 ab，长度 len。
func _dist_sq_to_segment(p: Vector3, a: Vector3, ab: Vector3, len: float) -> float:
	var ap: Vector3 = p - a
	var t: float = clampf(ap.dot(ab) / (len * len), 0.0, 1.0)
	return (ap - ab * t).length_squared()
