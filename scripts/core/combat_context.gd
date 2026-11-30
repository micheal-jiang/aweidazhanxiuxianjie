class_name CombatContext
extends RefCounted
## 一次运行里所有战斗系统共享的只读上下文。
##
## 为什么打包成一个对象：武器有 6 种行为、道具无数件，如果每个都
## setup(player, cam, mgr, prog, dmg, vfx, events, terrain) 这样传 8 个参数，
## 加第 9 个依赖时要改全部调用点。打包后只在 arena 里构造一次。
##
## ⚠️ 这里只放**引用**，不放状态。武器和道具自己的状态在自己身上。

var stats: StatSheet = null        # 角色属性表（全局唯一）
var mgr: Node3D = null             # EnemyManager
var dmg: Node = null               # DamageSystem（唯一伤害入口）
var player: Node3D = null          # 玩家
var cam: Camera3D = null           # 当前相机
var vfx: Node3D = null             # 特效总管
var events: Node = null            # CombatEvents 总线
var prog: Node = null              # Progression（等级/经验/境界）

## 全场共享的弹体视觉预算。视觉槽位是有限资源，多把武器同时开火时
## 必须有一个总数上限，否则两把武器各自以为有 16 个槽位，一起 over 到崩溃。
var _orb_in_use: int = 0
var _orb_cap: int = 0


func bind_orb_cap(n: int) -> void:
	_orb_cap = n
	_orb_in_use = 0


## 领一个弹体预算。领不到就不许开火（不消耗冷却），
## 这是「场上弹体太多」的唯一刹车，不是降级。
func claim_orb() -> bool:
	if _orb_in_use >= _orb_cap:
		return false
	_orb_in_use += 1
	return true


func release_orb() -> void:
	_orb_in_use = maxi(0, _orb_in_use - 1)


## 还剩几个视觉预算。多发射击前先问一次，不够就不开火 ——
## 不要「先领几个再退回」，那种回滚路径迟早漏掉一个。
func orb_budget_left() -> int:
	return _orb_cap - _orb_in_use


## 统一伤害入口的转发。武器和道具一律走这里，不许直接摸 EnemyManager.damage()。
## 返回是否击杀。
func hit(target: int, amount: float, source_id: StringName = &"",
		aoe: bool = false, crit_bonus: float = 0.0) -> bool:
	return bool(dmg.hit(target, amount, source_id, aoe, crit_bonus))


## 击退倍率 -> 初速（米/秒）。1.0 倍 = 推出去约 0.7 米，见 EnemyManager.KB_DAMPING。
const KB_SPEED: float = 5.5

## 以世界坐标为中心的范围伤害。返回击杀数。
## knock_force > 0 时，活下来的目标会被从中心推出去。
## exclude：从范围伤害里排除的敌人下标。投射物直击时传被命中的那只 ——
## 否则它会同时吃「直击 + 爆炸」两段，看起来像火球打出了双倍伤害。
func blast(center: Vector3, radius: float, amount: float, source_id: StringName = &"",
		knock_force: float = 0.0, exclude: int = -1) -> int:
	if radius >= 1.0 and events != null:
		events.explosion.emit(center, radius)
	var targets: Array = []
	mgr.sphere_overlaps(center, radius, targets)
	var kills := 0
	for t in targets:
		var idx: int = int(t)
		if idx == exclude:
			continue
		if hit(idx, amount, source_id, true):
			kills += 1
		elif knock_force > 0.0:
			knock(idx, center, knock_force)
	return kills


## 把目标从 from 推开。force 是倍率（武器击退 × 角色击退）。
func knock(target: int, from: Vector3, force: float) -> void:
	if force <= 0.0:
		return
	var dir: Vector3 = mgr.position_of(target) - from
	dir.y = 0.0
	mgr.apply_knockback(target, dir, force * KB_SPEED)


## 取地形高度。直接复用 EnemyManager 的那张 CPU 高度表 ——
## 另建一份会和敌人贴地打架（一个在地形上、一个在渲染面上）。
func ground_y(x: float, z: float) -> float:
	return float(mgr._ground_y(x, z))


## 最近敌人。没有返回 -1。
func nearest(pos: Vector3, max_dist: float) -> int:
	return int(mgr.nearest(pos, max_dist))


func nearest_list(pos: Vector3, max_dist: float, limit: int, out: Array) -> void:
	mgr.nearest_list(pos, max_dist, limit, out)


## 从 a 到 b 之间有没有遮挡物。用物理射线查地形 + 装饰（都在 layer 1）。
func blocked_between(a: Vector3, b: Vector3, hurt_radius: float = 0.0) -> bool:
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	if hurt_radius <= 0.01:
		var q := PhysicsRayQueryParameters3D.create(a, b)
		q.collision_mask = 1
		q.exclude = [player.get_rid()]
		return not space.intersect_ray(q).is_empty()
	# 有半径时用三条平行射线（中心 + 两侧偏移）模拟粗细。
	# ⚠️ 不能用 intersect_shape + motion —— 那个接口不认 motion，
	# 扫掠要 cast_motion。三条射线更便宜也更可预测。
	var dir: Vector3 = (b - a)
	if dir.length_squared() < 0.0001:
		return false
	dir = dir.normalized()
	var up := Vector3.UP
	if absf(dir.dot(up)) > 0.95:
		up = Vector3.RIGHT
	var side: Vector3 = dir.cross(up).normalized()
	var perp: Vector3 = side.cross(dir).normalized()
	for offset in [Vector3.ZERO, side * hurt_radius, perp * hurt_radius]:
		var q2 := PhysicsRayQueryParameters3D.create(a + offset, b + offset)
		q2.collision_mask = 1
		q2.exclude = [player.get_rid()]
		if not space.intersect_ray(q2).is_empty():
			return true
	return false


func aim_pos(i: int) -> Vector3:
	return mgr.aim_position(i)


func body_pos(i: int) -> Vector3:
	return mgr.position_of(i)


func velocity_of(i: int) -> Vector3:
	return mgr.velocity_of(i)


func hp_ratio(i: int) -> float:
	return float(mgr.hp_ratio(i))


func is_elite(i: int) -> bool:
	return bool(mgr.is_elite(i))


func is_valid(i: int) -> bool:
	return bool(mgr.is_valid(i))
