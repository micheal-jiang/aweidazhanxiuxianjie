extends Node
## 主攻击（自动索敌）
##
## 两套**互斥**的武器实现，由 Progression.orb_level 决定走哪条：
##   飞剑（0 层）：瞬时射线结算 + 装饰性弹道，40m 射程，瞬中
##   弹体（>0 层）：真投射物，**贴地滚动**（球底贴着地形起伏走），
##                 逐帧球体碰撞，命中点范围爆炸，22m 射程。当前元素是火
## （是替换，不是兜底：拿了弹体卡，飞剑那条永远不执行）
##
## 飞剑链路：① 选离玩家最近的敌人 -> ② 从出剑点朝它身体中心算方向
##           -> ③ 射线 vs 球解析求交（按距离排序取前 N，支持穿透）
##
## ⚠️ 方向必须"从出剑点指向敌人中心"算出来，不能沿用相机 forward。
##    第三人称相机在右肩，相机射线和从胸口出发的射线并不重合；
##    直接复用相机方向会让剑看着偏左、打不到敌人正中心（这就是之前的偏左问题）。
##    同理，射线起点也必须是出剑点，否则还要做视差补偿。
##
## 伤害 / 攻速 / 穿透 / 飞剑数统一从 Progression 读（词条加成实时生效）
## 命中结算一律走 DamageSystem.hit()，这样暴击、状态、combo 效果只有一条路径。
##
## 视觉：御剑弹道和火球一样只管飞行数据，外貌全部由特效总管负责 ——
## 出鞘时领一个整数槽位号，每帧报个坐标，飞完还回去。这里不建网格、不建材质。

const HITSTOP_SEC: float = 0.05
const HITSTOP_SCALE: float = 0.05
const HITSTOP_CD: float = 0.5

## 弹体走哪种元素不在这里定 —— 由拿到的卡决定，读 Progression.ORB_ELEMENT。

# ---------------- 飞剑飞行参数 ----------------
## 剑长什么样（尺寸 / 颜色 / 自发光）全在 特效/预制体/飞剑.tscn，这里一个数都不留。
const PROJECTILE_SPEED: float = 110.0    # m/s：40m 约 0.36s，与 2 发/s 射速只少量重叠
const MUZZLE_OFFSET: float = 0.6         # 起点前推，避免糊在镜头上
# 第三人称：出剑点在角色身上（player 原点 = 胶囊中心 ≈ 腰部），
# 不能再从相机飞出去，否则剑会穿过角色身体。
const MUZZLE_HEIGHT: float = 0.35        # 胸口高度（相对 player 原点）
const MUZZLE_FORWARD: float = 0.40       # 沿瞄准方向前移
const SWORD_SPREAD: float = 0.22         # 多剑横向间距（沿相机 right 轴）
const SWORD_DELAY: float = 0.045         # 多剑逐把出鞘的时间偏移

# ---------------- 弹体（武器替换）----------------
## 拿到火球卡后飞剑彻底停用，改发火球。
## 弹体是**真投射物**：逐帧推进 + 球体碰撞，跟飞剑的"瞬时射线结算"是两套机制。
## 撞到第一个敌人就在原地炸开，爆炸范围内全部受伤，然后消失。
##
## 外形不在这里：火球长什么样、怎么烧，全在 特效/预制体/火球本体.tscn。
## 这里只从特效总管领一个槽位号（整数），每帧报个坐标。
const ORB_SPREAD: float = 0.45           # 多发弹体沿相机 right 轴的横向间距
## 下坡时的下坠速度上限（m/s）。恒定速度，不是重力加速度 ——
## 加速坠落会让弹体看着像块石头，这里要的是"微微飘下去"。
## 上坡不走这个速度，直接贴上去，否则会穿进山体。
const ORB_FALL_SPEED: float = 5.0

@export var auto_fire: bool = true
## 飞剑最大飞行距离：索敌范围、命中判定与视觉终点都用它，超出就消失
@export var max_range: float = 40.0

var _player: Node3D = null
var _cam: Camera3D = null
var _mgr: Node3D = null
var _prog: Node = null
var _dmg: Node = null          # DamageSystem：所有命中的唯一结算入口
var _vfx: Node3D = null        # 特效总管：爆炸 / 剑 / 痕迹都只从这里要，不直接碰节点

var _cd: float = 0.0
var _hitstop_cd: float = 0.0
var _hits: Array = []

# ---------------- 飞剑对象池 ----------------
## 这里只存"飞行数据"。视觉是特效总管那边的槽位，用 fx 字段记着是哪一个；
## 多剑逐把出鞘，fx = -1 表示还没到出场时间、世界上根本没有这把剑。
var _proj_pool: Array = []      # 空闲：Dictionary{pos,dir,remain,wait,fx}
var _proj_active: Array = []    # 飞行中

# ---------------- 弹体对象池 ----------------
## 这里只存"飞行数据"。视觉是特效总管那边的槽位，用 fx 字段记着是哪一个。
var _orb_pool: Array = []       # 空闲
var _orb_active: Array = []     # 飞行中
var _blast_hits: Array = []     # sphere_overlaps 的查询缓冲


func setup(player: Node3D, cam: Camera3D, mgr: Node3D, prog: Node, dmg: Node,
		vfx: Node3D) -> void:
	_player = player
	_cam = cam
	_mgr = mgr
	_prog = prog
	_dmg = dmg
	_vfx = vfx
	_init_proj_pool()
	_init_orb_pool()


func _process(delta: float) -> void:
	# 弹道推进放在最前：即使武器还没拿到 mgr/cam，已在飞的剑/弹体也要正常回收
	_update_projectiles(delta)
	_update_orbs(delta)
	if _mgr == null or _cam == null:
		return
	if _hitstop_cd > 0.0:
		_hitstop_cd -= delta
	var want_fire := auto_fire or Input.is_action_pressed("fire")
	_cd -= delta
	if want_fire and _cd <= 0.0:
		# 只有真打出去了才进冷却。没目标就空转的话，敌人一进范围反而要干等一个周期
		if _fire():
			_cd = _fire_interval()


func _fire_interval() -> float:
	return maxf(0.05, float(_prog.fire_interval))


func _damage() -> float:
	return float(_prog.damage)


func _penetration() -> int:
	return int(_prog.penetration)


func _sword_count() -> int:
	return int(_prog.sword_count)


## 返回是否真的开火了。没有目标就返回 false —— 不消耗冷却。
## ⚠️ 这里是**武器替换**，不是兜底：拿了弹体卡，飞剑那条永远不执行。
func _fire() -> bool:
	if int(_prog.orb_level) > 0:
		return _fire_orb()
	return _fire_sword()


## 飞剑：瞬时射线结算 + 装饰性弹道
func _fire_sword() -> bool:
	# ① 自动索敌：不看视角，直接选离玩家最近的敌人
	var target: int = _mgr.nearest(_player.global_position, max_range)
	if target < 0:
		return false

	# ② 出剑点 + 精确指向敌人头部（不用相机方向，见文件头说明）
	var cam_dir := -_cam.global_basis.z
	var muzzle := _muzzle_position(cam_dir)
	var to_target: Vector3 = _mgr.aim_position(target) - muzzle
	var dir: Vector3 = to_target.normalized()

	# ③ 射线 vs 球解析求交，结果已按命中距离升序（穿透依赖此排序）
	_mgr.ray_hits(muzzle, dir, max_range, _hits)
	var n := mini(_penetration(), _hits.size())
	var killed_any := false
	# 一次出鞘 = 一组飞剑，所以伤害必须乘剑数。
	var dmg := _damage() * float(_sword_count())
	for k in range(n):
		var h: Dictionary = _hits[k]
		# 统一走 DamageSystem：暴击、状态、效果触发都在那里，这里只管打
		if _dmg.hit(int(h["idx"]), dmg):
			killed_any = true
	if killed_any:
		_hitstop()

	# ④ 视觉：射线起点就是出剑点，命中距离可以直接当飞行距离，不需要再补偿相机视差
	var fly_dist: float = maxf(_end_distance(_hits, n), 0.60)
	_spawn_swords(muzzle, dir, fly_dist)

	# ⑤ 沿途犁地：痕迹从出剑点贴地铺到落点
	_vfx.scar_mark(muzzle, dir, fly_dist)
	return true


## 弹体：发射贴地滚动的投射物。命中在 _update_orbs 里逐帧检测，这里只负责出膛。
func _fire_orb() -> bool:
	var rng: float = float(_prog.orb_range)
	var target: int = _mgr.nearest(_player.global_position, rng)
	if target < 0:
		return false

	var radius: float = float(_prog.orb_radius)
	var speed: float = float(_prog.orb_speed)
	var dmg: float = _damage() * float(_prog.orb_damage_mult)
	var blast: float = float(_prog.orb_blast)
	var count: int = maxi(1, _sword_count())
	var right: Vector3 = _cam.global_basis.x.normalized()

	# 方向只取水平分量：弹体的高度由地形决定，见 _update_orbs
	var base: Vector3 = _orb_origin(radius, Vector3.ZERO)
	var lead: Vector3 = _lead_point(target, base, speed)
	var dir: Vector3 = lead - base
	dir.y = 0.0
	dir = dir.normalized()

	for k in range(count):
		var lateral: float = (float(k) - (float(count) - 1.0) * 0.5) * ORB_SPREAD
		var start: Vector3 = _orb_origin(radius, dir * MUZZLE_OFFSET + right * lateral)
		_launch_orb(start, dir, speed, rng, dmg, radius, blast)
	return true


## 弹体起点：贴地。球心 = 地形高度 + 球半径（球底正好贴住地面），
## 再沿水平方向偏移，避免弹体糊在玩家模型上。
func _orb_origin(radius: float, offset: Vector3) -> Vector3:
	var p: Vector3 = _player.global_position
	var bx: float = p.x + offset.x
	var bz: float = p.z + offset.z
	return Vector3(bx, float(_mgr._ground_y(bx, bz)) + radius, bz)


## 提前量：敌人朝玩家直线走，按飞行时间推出它届时的位置。
## 弹体只走水平直线，所以飞行时间用水平距离算。
## 一次近似，不考虑中途变向 —— 敌人转向时会打偏，这正是慢速武器的代价。
func _lead_point(target: int, origin: Vector3, speed: float) -> Vector3:
	var p: Vector3 = _mgr.aim_position(target)
	var flat: Vector3 = Vector3(p.x - origin.x, 0.0, p.z - origin.z)
	var flight: float = flat.length() / maxf(speed, 0.001)
	return p + _mgr.velocity_of(target) * flight


## 出剑点：角色胸口偏上，再沿瞄准方向前移一点，避免剑糊在模型上
func _muzzle_position(dir: Vector3) -> Vector3:
	return _player.global_position + Vector3(0.0, MUZZLE_HEIGHT, 0.0) + dir * MUZZLE_FORWARD


## 神通「万剑归宗」：朝前方扇形齐射，每条射线独立判定 + 独立穿透。
## 由 SkillSystem 调用（剑数 / 扇形角 / 伤害倍率都配在 SkillSystem 上）。
func cast_volley(count: int, fan_deg: float, damage_ratio: float) -> void:
	var base := -_cam.global_basis.z
	var muzzle := _muzzle_position(base)
	var half: float = deg_to_rad(fan_deg) * 0.5
	var dmg := _damage() * float(_sword_count()) * damage_ratio
	for k in range(count):
		var t: float = 0.0 if count <= 1 else float(k) / float(count - 1)
		var dir := base.rotated(Vector3.UP, lerpf(-half, half, t))

		_mgr.ray_hits(muzzle, dir, max_range, _hits)
		var n := mini(_penetration(), _hits.size())
		for j in range(n):
			_dmg.hit(int(_hits[j]["idx"]), dmg)

		var vd: float = maxf(_end_distance(_hits, n), 0.60)
		# 齐射每条射线只出一把剑：12 道 × 5 把会把对象池打空，视觉反而更乱
		_launch(muzzle + dir * MUZZLE_OFFSET, muzzle + dir * vd, dir, 0.0)
		_vfx.scar_mark(muzzle, dir, vd)


# ---------------- 飞剑视觉 ----------------

## 飞剑槽位表：只存飞行数据，外貌由特效总管按 fx 槽位号负责。
## 槽位数量直接问特效总管要，不在这里另写一个数字。
func _init_proj_pool() -> void:
	for i in range(int(_vfx.sword_capacity())):
		_proj_pool.append({
			"pos": Vector3.ZERO,
			"dir": Vector3.FORWARD,
			"remain": 0.0,
			"wait": 0.0,
			"fx": -1,
		})


## 弹体槽位表：只存飞行数据，外貌由特效总管按 fx 槽位号负责。
## 槽位数量直接问特效总管要，不在这里另写一个数字。
func _init_orb_pool() -> void:
	for i in range(int(_vfx.orb_capacity(int(_prog.ORB_ELEMENT)))):
		_orb_pool.append({
			"fx": -1,
			"pos": Vector3.ZERO,
			"dir": Vector3.FORWARD,
			"speed": 0.0,
			"travel": 0.0,
			"range": 0.0,
			"damage": 0.0,
			"radius": 0.0,
			"blast": 0.0,
		})


## 弹道终点距离：命中时取"最后一个被打到的敌人"的距离（穿透时剑才不会半路停住），
## 未命中则打满 max_range。距离从**出剑点**算起（射线起点就是这个点）。
## _hits 已按距离升序，字段名以 enemy_manager.ray_hits() 为准：dist。
func _end_distance(hits: Array, n: int) -> float:
	if hits.is_empty():
		return max_range
	var last: int = clampi(maxi(n, 1), 1, hits.size())
	var h: Dictionary = hits[last - 1]
	if not h.has("dist"):
		return max_range
	return clampf(float(h["dist"]), 0.0, max_range)


## 一次攻击发射 n 把剑（数量走 _sword_count()，受词条影响），带横向 + 时间错位
func _spawn_swords(origin: Vector3, dir: Vector3, end_dist: float) -> void:
	var count: int = maxi(1, _sword_count())
	var right := _cam.global_basis.x
	if right.length_squared() < 0.000001:
		right = Vector3.RIGHT
	right = right.normalized()
	for k in range(count):
		var lateral: float = (float(k) - (float(count) - 1.0) * 0.5) * SWORD_SPREAD
		var base := origin + right * lateral
		var start := base + dir * MUZZLE_OFFSET
		var endp := base + dir * end_dist
		_launch(start, endp, dir, float(k) * SWORD_DELAY)


func _launch(start: Vector3, endp: Vector3, dir: Vector3, wait: float) -> void:
	var p := _acquire()
	if p.is_empty():
		return
	p["pos"] = start
	p["dir"] = dir
	p["remain"] = maxf(start.distance_to(endp), 0.05)
	p["wait"] = wait
	# 还没出鞘：等 wait 走完再向特效总管要槽位，在此之前世界上一把剑都没有
	p["fx"] = -1
	_proj_active.append(p)


## 取一个空闲槽位；槽位用光时抢占发射最早的那把，保证不掉帧时"看得见"
func _acquire() -> Dictionary:
	if _proj_pool.is_empty():
		if _proj_active.is_empty():
			return {}
		var oldest: Dictionary = _proj_active.pop_front()
		_recycle(oldest)
	var p: Dictionary = _proj_pool.pop_back()
	return p


func _recycle(p: Dictionary) -> void:
	if int(p["fx"]) >= 0:
		_vfx.sword_release(int(p["fx"]))
		p["fx"] = -1
	p["remain"] = 0.0
	p["wait"] = 0.0
	_proj_pool.append(p)


func _update_projectiles(delta: float) -> void:
	if _proj_active.is_empty():
		return
	var step: float = PROJECTILE_SPEED * delta
	var i := 0
	while i < _proj_active.size():
		var p: Dictionary = _proj_active[i]
		var wait: float = p["wait"]
		if wait > 0.0:
			wait = maxf(wait - delta, 0.0)
			p["wait"] = wait
			if wait > 0.0:
				i += 1
				continue
		if int(p["fx"]) < 0:
			p["fx"] = _vfx.sword_spawn(p["pos"], p["dir"])
		var remain: float = p["remain"]
		var pos: Vector3 = p["pos"]
		var move: float = minf(step, remain)
		pos += (p["dir"] as Vector3) * move
		remain -= move
		p["pos"] = pos
		p["remain"] = remain
		_vfx.sword_move(int(p["fx"]), pos)
		if remain <= 0.0:
			_recycle(p)
			_proj_active.remove_at(i)
			continue
		i += 1


# ---------------- 弹体运行时 ----------------

func _launch_orb(start: Vector3, dir: Vector3, speed: float, rng: float,
		dmg: float, radius: float, blast: float) -> void:
	var o := _acquire_orb()
	if o.is_empty():
		return
	o["pos"] = start
	o["dir"] = dir
	o["speed"] = speed
	o["travel"] = 0.0
	o["range"] = rng
	o["damage"] = dmg
	o["radius"] = radius
	o["blast"] = blast
	# 视觉从这一行开始接管：给个坐标和半径，剩下的不归这里管
	o["fx"] = _vfx.orb_spawn(int(_prog.ORB_ELEMENT), start, radius, dir)
	_orb_active.append(o)


func _acquire_orb() -> Dictionary:
	if _orb_pool.is_empty():
		if _orb_active.is_empty():
			return {}
		var oldest: Dictionary = _orb_active.pop_front()
		_recycle_orb(oldest)
	var o: Dictionary = _orb_pool.pop_back()
	return o


func _recycle_orb(o: Dictionary) -> void:
	_vfx.orb_release(int(_prog.ORB_ELEMENT), int(o["fx"]))
	o["fx"] = -1
	o["travel"] = 0.0
	o["range"] = 0.0
	_orb_pool.append(o)


## 每帧推进 + 球体碰撞检测。
## ⚠️ 步长必须远小于判定半径才不会隧穿：16 m/s @60fps = 0.27m/帧，
##    而 Lv1 判定半径已经是 0.22+0.65 = 0.87m，安全。
func _update_orbs(delta: float) -> void:
	if _orb_active.is_empty():
		return
	var i := 0
	while i < _orb_active.size():
		var o: Dictionary = _orb_active[i]
		var travel: float = o["travel"]
		var rng: float = o["range"]
		var step: float = minf(float(o["speed"]) * delta, rng - travel)
		var dir_v: Vector3 = o["dir"]
		var pos: Vector3 = o["pos"] + dir_v * step
		# 贴地跟随：地形抬升要立刻跟上去，否则弹体会穿进山坡；
		# 地形下降时用恒定速度慢慢坠下去，不加重力加速度。
		var gy: float = float(_mgr._ground_y(pos.x, pos.z)) + float(o["radius"])
		if gy >= pos.y:
			pos.y = gy
		else:
			pos.y = move_toward(pos.y, gy, ORB_FALL_SPEED * delta)
		travel += step
		o["pos"] = pos
		o["travel"] = travel
		_vfx.orb_move(int(_prog.ORB_ELEMENT), int(o["fx"]), pos)

		# 判定球 = 弹体半径 + 敌人半径。球越大越容易在飞行中擦到人，这是体积的实际收益
		_mgr.sphere_overlaps(pos, float(o["radius"]) + float(_mgr.hit_radius), _blast_hits)
		if not _blast_hits.is_empty():
			_explode(o)
			_recycle_orb(o)
			_orb_active.remove_at(i)
			continue
		if travel >= rng - 0.001:
			_recycle_orb(o)
			_orb_active.remove_at(i)
			continue
		i += 1


## 命中点炸开：爆炸范围内所有敌人吃同一份伤害，然后弹体消失。
## 这是"体积大"的第二重收益 —— 球大，爆炸范围也大。
func _explode(o: Dictionary) -> void:
	var center: Vector3 = o["pos"]
	var blast: float = float(o["blast"])
	var dmg: float = float(o["damage"])
	# 视觉先出去：爆炸半径就是视觉尺寸，两个用的是同一个数
	_vfx.burst_impact(int(_prog.ORB_ELEMENT), center, blast)
	# ⚠️ 每次新建：sphere_overlaps 会 clear 传入数组，而 hit() 可能连锁触发别的查询
	var targets: Array = []
	_mgr.sphere_overlaps(center, blast, targets)
	var killed := false
	for t in targets:
		if _dmg.hit(int(t), dmg):
			killed = true
	if killed:
		_hitstop()


## 武器被移除时清空槽位表（视觉节点归特效总管，不用这里收）
func _exit_tree() -> void:
	_proj_pool.clear()
	_proj_active.clear()
	_orb_pool.clear()
	_orb_active.clear()


func _hitstop() -> void:
	var comfort := get_node_or_null("/root/MotionComfort")
	if comfort != null and float(comfort.hitstop_scale) <= 0.0:
		return
	if _hitstop_cd > 0.0:
		return
	_hitstop_cd = HITSTOP_CD
	Engine.time_scale = HITSTOP_SCALE
	await get_tree().create_timer(HITSTOP_SEC, true, false, true)
	Engine.time_scale = 1.0
