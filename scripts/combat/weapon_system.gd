extends Node
## 手动御剑（主攻击）
##
## 链路：① 锥角内选最近目标 -> ② 弹道偏转（上限 = 辅助档位角）-> ③ 射线 vs 球解析求交（按距离排序取前 N，支持穿透）
## auto_fire：仅替换"扳机来源"，上面三步不变
##
## 伤害 / 攻速 / 穿透 / 飞剑数统一从 Progression 读（词条加成实时生效）
## 命中结算一律走 DamageSystem.hit()，这样暴击、状态、combo 效果只有一条路径。
##
## 视觉：御剑弹道用对象池（预热 16 把）复用，挂在世界空间的 "SwordFX" 节点下，
## 不随玩家移动/旋转。命中判定仍走 ray_hits() 纯数学，视觉只是"演算回放"。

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

@export var auto_fire: bool = false
@export var assist_angle: float = 12.0    # 关 0 / 弱 6 / 中 12(默认) / 强 15
## 飞剑最大飞行距离：命中判定与视觉终点都用它，超出就消失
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


func setup(player: Node3D, cam: Camera3D, mgr: Node3D, prog: Node, dmg: Node, scar: Node3D) -> void:
	_player = player
	_cam = cam
	_mgr = mgr
	_prog = prog
	_dmg = dmg
	_scar = scar
	_init_fx()


func _process(delta: float) -> void:
	# 弹道推进放在最前：即使武器还没拿到 mgr/cam，已在飞的剑也要正常回收
	_update_projectiles(delta)
	if _mgr == null or _cam == null:
		return
	if _hitstop_cd > 0.0:
		_hitstop_cd -= delta
	var want_fire := auto_fire or Input.is_action_pressed("fire")
	_cd -= delta
	if want_fire and _cd <= 0.0:
		_cd = _fire_interval()
		_fire()


func _fire_interval() -> float:
	return maxf(0.05, float(_prog.fire_interval))


func _damage() -> float:
	return float(_prog.damage)


func _penetration() -> int:
	return int(_prog.penetration)


func _sword_count() -> int:
	return int(_prog.sword_count)


func _fire() -> void:
	var origin := _cam.global_position
	var dir := -_cam.global_basis.z

	# ② 软锁定：锥角内选最近目标并偏转弹道（上限 = 辅助档位角）
	if assist_angle > 0.0:
		var target: int = _mgr.nearest_in_cone(origin, dir, assist_angle, max_range)
		if target >= 0:
			# 注意：_mgr 静态类型为 Node3D，position_of() 是其挂载脚本的动态方法，
			# 编译器无法推断返回值类型，故必须显式标注，不能用 := 推断。
			var to: Vector3 = (_mgr.position_of(target) - origin).normalized()
			var ang: float = dir.angle_to(to)
			if ang > 0.0001:
				var w: float = minf(1.0, deg_to_rad(assist_angle) / ang)
				dir = dir.slerp(to, w)

	# ③ 射线 vs 球解析求交，结果已按命中距离升序（穿透依赖此排序）
	_mgr.ray_hits(origin, dir, max_range, _hits)
	var n := mini(_penetration(), _hits.size())
	var killed_any := false
	# 一次出鞘 = 一组飞剑，所以伤害必须乘剑数。
	# ⚠️ 这里以前只算了单剑伤害，导致「万剑诀」纯粹是视觉上的多把剑、
	#    实战伤害一点没涨，而 Progression.current_dps() 里却乘了 sword_count —— 两边对不上。
	var dmg := _damage() * float(_sword_count())
	for k in range(n):
		var h: Dictionary = _hits[k]
		# 统一走 DamageSystem：暴击、状态、效果触发都在那里，这里只管打
		if _dmg.hit(int(h["idx"]), dmg):
			killed_any = true
	if killed_any:
		_hitstop()

	# ④ 视觉回放：命中判定走相机射线（保证准星所指 = 判定所向），
	#    但飞剑从角色胸口出鞘，所以要把「相机→命中点」的距离换算成「出剑点→命中点」。
	#    少了这一步，剑会多飞约一个相机距离，看起来像穿过了敌人再消失。
	var muzzle := _muzzle_position(dir)
	var visual_dist: float = _end_distance(_hits, n) - (muzzle - origin).dot(dir)
	visual_dist = maxf(visual_dist, 0.60)
	_spawn_swords(muzzle, dir, visual_dist)

	# ⑤ 沿途犁地：痕迹从出剑点贴地铺到落点
	_scar.mark_path(muzzle, dir, visual_dist)


## 出剑点：角色胸口偏上，再沿瞄准方向前移一点，避免剑糊在模型上
func _muzzle_position(dir: Vector3) -> Vector3:
	return _player.global_position + Vector3(0.0, MUZZLE_HEIGHT, 0.0) + dir * MUZZLE_FORWARD


## 神通「万剑归宗」：朝前方扇形齐射，每条射线独立判定 + 独立穿透。
## 由 SkillSystem 调用（剑数 / 扇形角 / 伤害倍率都配在 SkillSystem 上）。
func cast_volley(count: int, fan_deg: float, damage_ratio: float) -> void:
	var origin := _cam.global_position
	var base := -_cam.global_basis.z
	var half: float = deg_to_rad(fan_deg) * 0.5
	var dmg := _damage() * float(_sword_count()) * damage_ratio
	for k in range(count):
		var t: float = 0.0 if count <= 1 else float(k) / float(count - 1)
		var dir := base.rotated(Vector3.UP, lerpf(-half, half, t))

		_mgr.ray_hits(origin, dir, max_range, _hits)
		var n := mini(_penetration(), _hits.size())
		for j in range(n):
			_dmg.hit(int(_hits[j]["idx"]), dmg)

		var muzzle := _muzzle_position(dir)
		var vd: float = maxf(_end_distance(_hits, n) - (muzzle - origin).dot(dir), 0.60)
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


## 弹道终点距离：命中时取"最后一个被打到的敌人"的距离（穿透时剑才不会半路停住），
## 未命中则打满 MAX_RANGE。_hits 已按距离升序，字段名以 enemy_manager.ray_hits() 为准：dist。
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
