class_name ProjectileWeapon
extends WeaponBase
## 投射物武器。**一把代码覆盖 18 把武器**，靠 WeaponDef 的参数区分：
##
##   火球杖   count1 pierce1 blast>0       直射爆炸
##   穿云弓   pierce3 blast0               穿透
##   落星弩   pierce4 speed高               狙击
##   白骨钉   bounce2 crit高               弹射
##   连珠铳   count6 bounce1               齐射弹射
##   引雷杖   bounce3                      闪电弹跳
##   追影刃   homing1 bounce2              追踪弹射
##   追魂弹   homing1 cooldown低           追踪飞弹
##   玄月轮   boomerang                    回旋
##   毒瘴瓶   blast>0 tick>0               落地毒云（爆炸后由 DeployWeapon 处理）
##   散元枪   spread大 count多              扇形霰弹
##   断魂戟   pierce5 execute              穿刺秒杀
##
## 弹道规则：
##   水平直线（带提前量），高度保持在出膛高度，地形抬升时被顶起来
##   命中第一个目标后按 pierce 决定是否继续，blast>0 时在命中点炸一圈
##   bounce>0 时改向最近的其他敌人
##   boomerang 时飞到尽头折返，回程仍算命中

const VISUAL_RADIUS: float = 0.26   # 弹体视觉半径（再 × 体积倍率）
const GROUND_PAD: float = 0.35      # 弹体离地最小高度，避免钻进山坡

## 拦截检测用的球（复用以避免每帧 new）
static var _block_shape: SphereShape3D = null
## 发射前视线检测的半径 —— 比弹体略大，宁可少打也别打了撞墙
const SIGHT_RADIUS: float = 0.30
## 每帧最多检测几个候选目标（视线）
const SIGHT_CANDIDATES: int = 6
const BOUNCE_RANGE: float = 14.0    # 弹射找下一个目标的搜索半径

var _shots: Array = []
var _buf: Array = []


## 多发在时间上依次射出（每发间隔由 WeaponBase 的 burst 状态机控制）
func burst_count() -> int:
	return count()


func _try_fire() -> bool:
	var origin: Vector3 = ctx.player.global_position + Vector3(0.0, 1.0, 0.0)

	# 索敌：按距离取前 N 个候选，选第一个**视线没被挡**的。
	# 全被挡时打最近的 —— 玩家会看到火球撞墙炸开，知道该挪位置；
	# 一发不发的话会以为武器坏了。
	var cands: Array = []
	ctx.nearest_list(origin, range_value(), SIGHT_CANDIDATES, cands)
	if cands.is_empty():
		return false
	var target: int = -1
	for c in cands:
		if not ctx.blocked_between(origin, ctx.aim_pos(int(c)), SIGHT_RADIUS):
			target = int(c)
			break
	if target < 0:
		target = int(cands[0])

	var n: int = count()
	if ctx.orb_budget_left() < n:
		return false

	var base_dir: Vector3 = dir_to(target, origin)
	var speed: float = speed_value()
	var dmg: float = final_damage()
	var rng: float = range_value()
	var blast: float = blast_value()
	var right: Vector3 = cam_right()

	# 只发一发。第几发由 WeaponBase 的 burst 状态机给（_burst_index），
	# 方向按 k / n 在扇形里取位置 —— 所以多发是依次飞出去的，不是同帧叠在一起。
	var k: int = _burst_index
	var d: Vector3 = _spread_dir(base_dir, k, n, right)
	var start: Vector3 = origin + d * 0.6 + right * _lateral(k, n)
	start.y = maxf(start.y, ctx.ground_y(start.x, start.z) + GROUND_PAD)
	_launch(start, d, speed, rng, dmg, blast)

	ctx.events.weapon_fired.emit(def.id, origin, base_dir)
	return true


## 扇形 / 横向错位：spread_deg > 0 走角度，否则平行错开
func _spread_dir(base: Vector3, k: int, n: int, right: Vector3) -> Vector3:
	if def.spread_deg <= 0.01 or n <= 1:
		return base
	var half: float = deg_to_rad(def.spread_deg) * 0.5
	var t: float = float(k) / float(n - 1)
	return base.rotated(Vector3.UP, lerpf(-half, half, t))


func _lateral(k: int, n: int) -> float:
	if def.spread_deg > 0.01:
		return 0.0
	if n <= 1:
		return 0.0
	return (float(k) - (float(n) - 1.0) * 0.5) * 0.35


func _launch(start: Vector3, dir: Vector3, speed: float, rng: float,
		dmg: float, blast: float) -> void:
	ctx.claim_orb()
	var fx: int = ctx.vfx.orb_spawn(elem(), start, VISUAL_RADIUS * size_mult(), dir)
	_shots.append({
		"pos": start,
		"dir": dir,
		"speed": speed,
		"travel": 0.0,
		"range": rng,
		"damage": dmg,
		"blast": blast,
		"pierce": pierce_value(),
		"bounce": bounce_value(),
		"fx": fx,
		"phase": 0,          # 0 = 去程，1 = 回旋返程
		"hit": [],           # 已经打过的敌人下标，防止同一发反复抽同一个目标
	})


func _process(delta: float) -> void:
	_update_shots(delta)
	super._process(delta)


func _update_shots(delta: float) -> void:
	if _shots.is_empty():
		return
	var i: int = 0
	while i < _shots.size():
		if _step(_shots[i], delta):
			_kill_shot(_shots[i])
			_shots.remove_at(i)
			continue
		i += 1


## 推进一步。返回 true 表示该消失了。
func _step(s: Dictionary, delta: float) -> bool:
	var pos: Vector3 = s["pos"]
	var dir_v: Vector3 = s["dir"]

	# 追踪：每帧朝目标方向插值一点
	if def.homing > 0.0:
		var t: int = ctx.nearest(pos, BOUNCE_RANGE)
		if t >= 0:
			var want: Vector3 = dir_to(t, pos)
			dir_v = dir_v.slerp(want, clampf(def.homing * delta * 8.0, 0.0, 1.0)).normalized()
			s["dir"] = dir_v

	var step: float = s["speed"] * delta
	pos += dir_v * step
	s["travel"] = float(s["travel"]) + step
	# 纯直线弹道：不再每帧把 y 压到地面。
	# 原来那行 `pos.y = maxf(pos.y, floor_y)` 会让发射角完全消失 ——
	# 不管朝哪打，弹体都被拖回贴着地面爬。
	# 代价是坡陡时弹体会钻进地形（拦截系统做好后会在这里销毁）。
	s["pos"] = pos
	ctx.vfx.orb_move(elem(), int(s["fx"]), pos)

	# 拦截：撞地形 / 石头 / 山。放在敌人判定之前 ——
	# 弹体撞墙了就不该再打穿到后面的敌人身上。
	if _hit_obstacle(pos):
		_on_blocked(s, pos)
		return true

	# 命中判定
	_buf.clear()
	ctx.mgr.sphere_overlaps(pos, VISUAL_RADIUS * size_mult() + float(ctx.mgr.hit_radius), _buf)
	if not _buf.is_empty():
		var victim: int = _pick_victim(s)
		if victim >= 0:
			# _on_hit 返回 true = 这一发用完（穿透次数归零 / 弹射次数用完）。
			# 原来写成 `if not _on_hit(...): return true`，条件反了 ——
			# 结果 pierce=1 的火球打中人后不消失，一路穿过去。
			if _on_hit(s, victim, pos):
				return true

	# 射程 / 回旋
	var traveled: float = float(s["travel"])
	if def.boomerang and int(s["phase"]) == 0 and traveled >= float(s["range"]):
		s["phase"] = 1
		var to_player: Vector3 = ctx.player.global_position - pos
		to_player.y = 0.0
		s["dir"] = to_player.normalized()
		s["travel"] = 0.0
	elif int(s["phase"]) == 1:
		var d: Vector3 = ctx.player.global_position - pos
		d.y = 0.0
		if d.length() < 1.2 or traveled >= float(s["range"]) * 1.4:
			return true
	elif traveled >= float(s["range"]):
		return true

	return false


## 当前位置有没有障碍物（地形 / 装饰碰撞体）。
## 查 layer 1 —— 地形 HeightMapShape 和所有 StaticBody3D 装饰都在这一层。
func _hit_obstacle(pos: Vector3) -> bool:
	if _block_shape == null:
		_block_shape = SphereShape3D.new()
		_block_shape.radius = VISUAL_RADIUS * 2.0
	var space: PhysicsDirectSpaceState3D = ctx.player.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _block_shape
	q.transform = Transform3D(Basis(), pos)
	q.collision_mask = 1
	q.exclude = [ctx.player.get_rid()]
	return not space.intersect_shape(q, 1).is_empty()


## 被障碍物拦下：按普通爆炸处理，但**不给任何敌人造成直击伤害**。
## 爆炸本身照常结算（`_explode` 会扫范围内的敌人），
## 所以"打在石头上炸了旁边的人"是成立的。
func _on_blocked(s: Dictionary, pos: Vector3) -> void:
	var blast: float = float(s["blast"])
	var dmg: float = float(s["damage"])
	if blast > 0.0:
		ctx.vfx.burst_impact(elem(), pos, blast)
		# exclude 传 -1：没有直击目标，范围内所有敌人平等吃伤害
		hit_blast(pos, blast, dmg, -1)
	else:
		ctx.vfx.burst_impact(elem(), pos, 0.6)


## 找一个还没打过的目标。优先最近的。
func _pick_victim(s: Dictionary) -> int:
	var hits: Array = s["hit"]
	var best: int = -1
	var best_d: float = INF
	for t in _buf:
		if hits.has(int(t)):
			continue
		var d: float = ctx.body_pos(int(t)).distance_squared_to(s["pos"])
		if d < best_d:
			best_d = d
			best = int(t)
	return best


## 打中一个目标。返回 true 表示这一发用完了。
func _on_hit(s: Dictionary, victim: int, pos: Vector3) -> bool:
	(s["hit"] as Array).append(victim)
	var dmg: float = float(s["damage"])
	var blast: float = float(s["blast"])

	if hit_one(victim, dmg):
		pass

	if blast > 0.0:
		ctx.vfx.burst_impact(elem(), pos, blast)
		# 排除被直击的那只：它已经吃过一次伤害，不该再吃一次爆炸
		hit_blast(pos, blast, dmg, victim)

	# 弹射：改向最近的其他敌人，不消耗穿透
	var b: int = int(s["bounce"])
	if b > 0:
		var next: int = _nearest_other(pos, s["hit"])
		if next >= 0:
			s["bounce"] = b - 1
			s["dir"] = dir_to(next, pos)
			s["travel"] = 0.0
			return false

	var p: int = int(s["pierce"]) - 1
	s["pierce"] = p
	return p <= 0


func _nearest_other(pos: Vector3, exclude: Array) -> int:
	var t: int = ctx.nearest(pos, BOUNCE_RANGE)
	if t >= 0 and not exclude.has(t):
		return t
	# 扫一圈找最近且不在 exclude 里的（nearest 只给一个）
	var all: Array = []
	ctx.mgr.sphere_overlaps(pos, BOUNCE_RANGE, all)
	var best: int = -1
	var best_d: float = INF
	for x in all:
		if exclude.has(int(x)):
			continue
		var d: float = ctx.body_pos(int(x)).distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best = int(x)
	return best


func _kill_shot(s: Dictionary) -> void:
	ctx.vfx.orb_release(elem(), int(s["fx"]))
	ctx.release_orb()


func _exit_tree() -> void:
	for s in _shots:
		ctx.vfx.orb_release(elem(), int(s["fx"]))
		ctx.release_orb()
	_shots.clear()
