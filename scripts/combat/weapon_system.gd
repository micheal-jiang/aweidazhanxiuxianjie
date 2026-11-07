extends Node
## 主攻击（自动索敌）
##
## 两套**互斥**的武器实现，由 Progression.fireball_level 决定走哪条：
##   飞剑（0 层）：瞬时射线结算 + 装饰性弹道，40m 射程，瞬中
##   火球（>0 层）：真投射物，**贴地滚动**（球底贴着地形起伏走），
##                 逐帧球体碰撞，命中点范围爆炸，22m 射程
## （是替换，不是兜底：拿了火球，飞剑那条永远不执行）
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
## 视觉：御剑弹道用对象池（预热 16 把）复用，挂在世界空间的 "SwordFX" 节点下，
## 不随玩家移动/旋转。

const HITSTOP_SEC: float = 0.05
const HITSTOP_SCALE: float = 0.05
const HITSTOP_CD: float = 0.5

# ---------------- 飞剑视觉参数 ----------------
const PROJECTILE_SPEED: float = 110.0    # m/s：40m 约 0.36s，与 2 发/s 射速只少量重叠
const POOL_SIZE: int = 16                # 预热把数（峰值：5 剑 x 0.36s x 2 发/s ≈ 4 把在飞）
const SWORD_SIZE: Vector3 = Vector3(0.05, 0.05, 0.85)
const SWORD_COLOR: Color = Color(1.0, 0.84, 0.42)   # 淡金，明显区别于敌人的亮青 (0.22,0.46,0.70)
const SWORD_EMISSION_ENERGY: float = 5.0            # 超过 glow_hdr_threshold(0.95) 才会起泛光
const MUZZLE_OFFSET: float = 0.6         # 起点前推，避免糊在镜头上
# 第三人称：出剑点在角色身上（player 原点 = 胶囊中心 ≈ 腰部），
# 不能再从相机飞出去，否则剑会穿过角色身体。
const MUZZLE_HEIGHT: float = 0.35        # 胸口高度（相对 player 原点）
const MUZZLE_FORWARD: float = 0.40       # 沿瞄准方向前移
const SWORD_SPREAD: float = 0.22         # 多剑横向间距（沿相机 right 轴）
const SWORD_DELAY: float = 0.045         # 多剑逐把出鞘的时间偏移

# ---------------- 火球（武器替换）----------------
## 拿「火球」卡后飞剑彻底停用，改发火球。
## 火球是**真投射物**：逐帧推进 + 球体碰撞，跟飞剑的"瞬时射线结算"是两套机制。
## 撞到第一个敌人就在原地炸开，爆炸范围内全部受伤，然后消失。
const ORB_POOL_SIZE: int = 16
const ORB_SPREAD: float = 0.45           # 多发火球沿相机 right 轴的横向间距
const ORB_COLOR: Color = Color(1.0, 0.42, 0.10)   # 橙红，区别于飞剑的淡金
const ORB_EMISSION_ENERGY: float = 6.0
## 下坡时的下坠速度上限（m/s）。恒定速度，不是重力加速度 ——
## 加速坠落会让火球看着像块石头，这里要的是"微微飘下去"。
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
var _scar: Node3D = null       # TerrainScar：飞剑沿途犁出的地面痕迹

var _cd: float = 0.0
var _hitstop_cd: float = 0.0
var _hits: Array = []

# ---------------- 飞剑对象池 ----------------
## 特效根节点：必须挂世界空间（arena 根 / current_scene），
## 否则作为 weapon(player 子节点) 的子物体会跟着玩家一起移动旋转，看起来"粘在身上"。
var _fx_root: Node3D = null
var _sword_mesh: BoxMesh = null
var _sword_mat: StandardMaterial3D = null
var _proj_pool: Array = []      # 空闲：Dictionary{node,pos,dir,remain,wait}
var _proj_active: Array = []    # 飞行中

# ---------------- 火球对象池 ----------------
var _orb_mesh: SphereMesh = null
var _orb_mat: StandardMaterial3D = null
var _orb_pool: Array = []       # 空闲
var _orb_active: Array = []     # 飞行中
var _blast_hits: Array = []     # sphere_overlaps 的查询缓冲


func setup(player: Node3D, cam: Camera3D, mgr: Node3D, prog: Node, dmg: Node, scar: Node3D) -> void:
	_player = player
	_cam = cam
	_mgr = mgr
	_prog = prog
	_dmg = dmg
	_scar = scar
	_init_fx()


func _process(delta: float) -> void:
	# 弹道推进放在最前：即使武器还没拿到 mgr/cam，已在飞的剑/火球也要正常回收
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
## ⚠️ 这里是**武器替换**，不是兜底：拿了火球，飞剑那条永远不执行。
func _fire() -> bool:
	if int(_prog.fireball_level) > 0:
		return _fire_fireball()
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
	_scar.mark_path(muzzle, dir, fly_dist)
	return true


## 火球：发射贴地滚动的投射物。命中在 _update_orbs 里逐帧检测，这里只负责出膛。
func _fire_fireball() -> bool:
	var rng: float = float(_prog.fireball_range)
	var target: int = _mgr.nearest(_player.global_position, rng)
	if target < 0:
		return false

	_sync_orb_mesh()

	var radius: float = float(_prog.fireball_radius)
	var speed: float = float(_prog.fireball_speed)
	var dmg: float = _damage() * float(_prog.fireball_damage_mult)
	var blast: float = float(_prog.fireball_blast)
	var count: int = maxi(1, _sword_count())
	var right: Vector3 = _cam.global_basis.x.normalized()

	# 方向只取水平分量：火球的高度由地形决定，见 _update_orbs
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


## 火球起点：贴地。球心 = 地形高度 + 球半径（球底正好贴住地面），
## 再沿水平方向偏移，避免火球糊在玩家模型上。
func _orb_origin(radius: float, offset: Vector3) -> Vector3:
	var p: Vector3 = _player.global_position
	var bx: float = p.x + offset.x
	var bz: float = p.z + offset.z
	return Vector3(bx, float(_mgr._ground_y(bx, bz)) + radius, bz)


## 提前量：敌人朝玩家直线走，按飞行时间推出它届时的位置。
## 火球只走水平直线，所以飞行时间用水平距离算。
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
		_scar.mark_path(muzzle, dir, vd)


# ---------------- 飞剑视觉 ----------------

## 建池。特效根挂 player.get_parent()（= arena 根），取不到再退 current_scene。
func _init_fx() -> void:
	_sword_mesh = BoxMesh.new()
	_sword_mesh.size = SWORD_SIZE

	_sword_mat = StandardMaterial3D.new()
	_sword_mat.albedo_color = Color(0.05, 0.06, 0.08, 1.0)
	_sword_mat.emission_enabled = true
	_sword_mat.emission = SWORD_COLOR
	_sword_mat.emission_energy_multiplier = SWORD_EMISSION_ENERGY
	_sword_mat.metallic = 0.25
	_sword_mat.roughness = 0.30

	_fx_root = Node3D.new()
	_fx_root.name = "SwordFX"
	_fx_root.top_level = true      # 忽略父节点变换，飞剑一律用世界坐标

	var host: Node = null
	if _player != null:
		host = _player.get_parent()
	if host == null:
		var tree := get_tree()
		if tree != null:
			host = tree.current_scene
	if host != null:
		host.add_child(_fx_root)

	for i in range(POOL_SIZE):
		var mi := MeshInstance3D.new()
		mi.name = "Sword_%d" % i
		mi.mesh = _sword_mesh
		mi.material_override = _sword_mat
		# 飞剑不投影：剑身只有 5cm 宽，落到地面是一条 2~3 像素的细线，
		# 而它以 110 m/s 飞行，每帧跳约 1.8m —— 落影不可读且会逐帧闪烁，收益为负。
		# 剑是全自发光体，玩家靠辉光读位置，不靠影子。
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_fx_root.add_child(mi)
		_proj_pool.append({
			"node": mi,
			"pos": Vector3.ZERO,
			"dir": Vector3.FORWARD,
			"remain": 0.0,
			"wait": 0.0,
		})

	# ---- 火球 ----
	# 池里所有球共用一个 SphereMesh：同一时刻玩家的球体尺寸是一样的，改一次全变。
	_orb_mesh = SphereMesh.new()
	_orb_mesh.radius = float(_prog.fireball_radius)
	_orb_mesh.height = _orb_mesh.radius * 2.0
	_orb_mesh.radial_segments = 24
	_orb_mesh.rings = 12

	_orb_mat = StandardMaterial3D.new()
	_orb_mat.albedo_color = Color(0.16, 0.03, 0.0, 1.0)
	_orb_mat.emission_enabled = true
	_orb_mat.emission = ORB_COLOR
	_orb_mat.emission_energy_multiplier = ORB_EMISSION_ENERGY
	_orb_mat.roughness = 0.55

	for i in range(ORB_POOL_SIZE):
		var oi := MeshInstance3D.new()
		oi.name = "Orb_%d" % i
		oi.mesh = _orb_mesh
		oi.material_override = _orb_mat
		# 同飞剑：全自发光体靠辉光读位置，落影只会逐帧闪烁
		oi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		oi.visible = false
		_fx_root.add_child(oi)
		_orb_pool.append({
			"node": oi,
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
	if _fx_root == null:
		return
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
	var node: MeshInstance3D = p["node"]
	node.global_position = start
	node.global_basis = _blade_basis(dir)
	node.visible = (wait <= 0.0)
	_proj_active.append(p)


## 取一把空闲剑；池空时抢占最早发射的那把，保证不掉帧时"看得见"
func _acquire() -> Dictionary:
	if _proj_pool.is_empty():
		if _proj_active.is_empty():
			return {}
		var oldest: Dictionary = _proj_active.pop_front()
		_recycle(oldest)
	var p: Dictionary = _proj_pool.pop_back()
	return p


func _recycle(p: Dictionary) -> void:
	var node: MeshInstance3D = p["node"]
	node.visible = false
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
			p["wait"] = wait - delta
			i += 1
			continue
		var node: MeshInstance3D = p["node"]
		node.visible = true
		var remain: float = p["remain"]
		var pos: Vector3 = p["pos"]
		var d: Vector3 = p["dir"]
		var move: float = minf(step, remain)
		pos += d * move
		remain -= move
		p["pos"] = pos
		p["remain"] = remain
		node.global_position = pos
		if remain <= 0.0:
			_recycle(p)
			_proj_active.remove_at(i)
			continue
		i += 1


# ---------------- 火球运行时 ----------------

## 球体尺寸跟着卡牌层数走。升级时会瞬间变大 —— 但升级那一刻整棵树是暂停的，看不到突变。
func _sync_orb_mesh() -> void:
	var r: float = float(_prog.fireball_radius)
	if is_equal_approx(_orb_mesh.radius, r):
		return
	_orb_mesh.radius = r
	_orb_mesh.height = r * 2.0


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
	var node: MeshInstance3D = o["node"]
	node.global_position = start
	node.visible = true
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
	var node: MeshInstance3D = o["node"]
	node.visible = false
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
		# 贴地跟随：地形抬升要立刻跟上去，否则火球会穿进山坡；
		# 地形下降时用恒定速度慢慢坠下去，不加重力加速度。
		var gy: float = float(_mgr._ground_y(pos.x, pos.z)) + float(o["radius"])
		if gy >= pos.y:
			pos.y = gy
		else:
			pos.y = move_toward(pos.y, gy, ORB_FALL_SPEED * delta)
		travel += step
		o["pos"] = pos
		o["travel"] = travel
		var node: MeshInstance3D = o["node"]
		node.global_position = pos

		# 判定球 = 火球半径 + 敌人半径。球越大越容易在飞行中擦到人，这是体积的实际收益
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


## 命中点炸开：爆炸范围内所有敌人吃同一份伤害，然后火球消失。
## 这是"体积大"的第二重收益 —— 球大，爆炸范围也大。
func _explode(o: Dictionary) -> void:
	var center: Vector3 = o["pos"]
	var dmg: float = float(o["damage"])
	# ⚠️ 每次新建：sphere_overlaps 会 clear 传入数组，而 hit() 可能连锁触发别的查询
	var targets: Array = []
	_mgr.sphere_overlaps(center, float(o["blast"]), targets)
	var killed := false
	for t in targets:
		if _dmg.hit(int(t), dmg):
			killed = true
	if killed:
		_hitstop()


## 剑刃长轴是 BoxMesh 的局部 Z，用 looking_at 让 -Z 对准飞行方向
func _blade_basis(d: Vector3) -> Basis:
	var fwd := d
	if fwd.length_squared() < 0.000001:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var up := Vector3.UP
	if absf(fwd.dot(up)) > 0.99:
		up = Vector3.BACK
	return Basis.looking_at(fwd, up)


func _exit_tree() -> void:
	# 武器被移除时连带清掉特效根，避免重开一局后残留空节点
	if _fx_root != null and is_instance_valid(_fx_root):
		_fx_root.queue_free()
	_fx_root = null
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
