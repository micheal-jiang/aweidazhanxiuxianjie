extends Node3D
## 敌人管理器
## 架构：SoA 数据数组 + 独立节点池（猪精模型）+ 均匀网格
## ============================================================
## 【全局团队规范】敌人不在物理层、没有 Area3D/CollisionShape3D。
## 因此 RayCast3D / intersect_ray() / intersect_shape() 一律打不到敌人。
## 所有对敌查询（命中、AoE、罗盘、最近目标）必须走本类的 API。
## ============================================================
## 【渲染层：独立节点池】
## 2026-11-01 抛弃 chunk 化 MultiMesh，改用独立节点，原因：
##   1. 敌人换成「猪精」模型（res://模型资源/猪精/猪精.glb）——
##      6006 三角形、带 JOINTS_0/WEIGHTS_0 蒙皮权重，MultiMesh 无法承载蒙皮网格。
##   2. 该模型 animations = 0（无动画），所以不需要 VAT 烘焙管线，
##      独立节点也不会退化成"为了动画而牺牲数量"。
##   3. 独立节点让每只猪精能独立朝向玩家、独立受击闪白、独立现形/死亡表现。
## 数据层（SoA 数组）与全部查询 API 保持原样，本次只替换渲染层。
##
## 猪精模型实测尺寸（glTF accessor min/max）：
##   高 0.971 / 宽 1.000 / 厚 0.340，min.y = 0 -> **模型原点就在脚底**，
##   所以落地不用额外偏移，节点 y 直接就是脚底高度。

const ENEMY_SCENE: String = "res://模型资源/猪精/猪精.glb"
const MAX_ENEMIES: int = 240          # 波次表最高 total_cap = 220，留 20 余量
const SEPARATION_RADIUS: float = 1.275 # 互推半径；相邻中心距 ≈ 2*R = 2.55m（在 0.85 基础上再拉开 0.5 倍）
const SEPARATION_STRENGTH: float = 5.0
const SPAWN_IN_TIME: float = 0.40     # 0.4s 三段式现形
const SPAWN_RISE: float = 0.90        # 现形时从地下多少米升上来
# 模型高 0.971 × MODEL_SCALE 1.575 ≈ 1.53m，半高 0.76
# BASE_Y 必须等于 FOOT_OFFSET：模型原点在脚底，只有 _py == FOOT_OFFSET 时脚底才正好落在 y=0
const BASE_Y: float = 0.76            # 身体中心高度（命中判定球心）
const FOOT_OFFSET: float = 0.76       # 脚底 -> 身体中心 的距离（模型原点在脚底）
## 瞄准点相对身体中心的抬高量：模型高约 1.53m，身体中心只有 0.76m（腰）。
## 玩家出招点在胸口（约 1.25m），如果瞄身体中心，弹道会明显朝下飞，看着像在打腹部。
const AIM_HEAD_OFFSET: float = 0.64   # 0.76 + 0.64 ≈ 1.40m = 头部
const MODEL_SCALE: float = 1.575      # 用户反馈「太小」-> 放大 1.5 倍
const BOB_UP: float = 0.06            # 跑动颠簸只向上，避免脚底穿地
const FLASH_EMISSION: float = 4.0     # 受击闪白的自发光强度
const RenderLayers := preload("res://scripts/core/render_layers.gd")

@export var move_speed: float = 2.25     # 原 4.5，现为 1/2
@export var contact_damage: float = 6.0
@export var hit_radius: float = 0.65  # 随模型放大：半宽约 0.79，0.35 的判定球明显偏小
@export var arena_radius: float = 50.0
## ⚠️ 临时：卡牌测试期提高到 10 倍，正式平衡时改回 2.0
@export var exp_drop: float = 20.0

## 敌人被击杀：pos 为死亡位置，exp_amount 为掉落经验
signal enemy_killed(pos: Vector3, exp_amount: float)

## 外部注入的击杀回调（可选，优先级低于信号）
var _on_kill_cb: Callable = Callable()


func set_on_kill(cb: Callable) -> void:
	_on_kill_cb = cb

var _px: PackedFloat32Array
var _py: PackedFloat32Array
var _pz: PackedFloat32Array
var _hp: PackedFloat32Array
var _bob: PackedFloat32Array
var _spawn_t: PackedFloat32Array
var _flash: PackedFloat32Array
var _alive: PackedByteArray
var _active: Array = []
var _free: Array = []
var _nodes: Array = []                # 索引 -> 敌人节点（猪精根节点 Node3D）
var _mats: Array = []                 # 索引 -> 独立材质副本（受击闪白要逐只独立）
var _aps: Array = []                  # 索引 -> AnimationPlayer（只在存活时播放）
var _anim: Animation = null           # 共享的「原地化」跑步动画
var _grid = null
var _nbr: Array = []
var _player: Node3D = null
var _terrain: Node = null      # TerraBrush 节点，由 arena 注入；取高度用

# ---------------- 状态系统（SoA 并行列）----------------
## 每种状态一列，槽位由 register_status() 依次分配。
## 为什么按列存而不是每只敌人挂一个 Dictionary：
##   敌人本来就没有节点，240 只 × 每人一个 Dictionary 会在每帧衰减时产生大量分配；
##   按列存就是 PackedFloat32Array 下标访问，和 _hp 一个待遇。
##
## 存储是「一维扁平」的：下标 = slot * MAX_ENEMIES + 敌人索引。
## 用扁平一维而不是 Array[PackedFloat32Array]，是因为后者改一个元素要走 COW 回写，
## 写法又长又容易漏，扁平数组直接下标赋值即可。
var _status_defs: Array = []                 # slot -> StatusDef / Resource
var _slot_count: int = 0
var _st_time: PackedFloat32Array = PackedFloat32Array()    # 剩余时间，<=0 表示没有该状态
var _st_stack: PackedInt32Array = PackedInt32Array()       # 层数
var _st_tick: PackedFloat32Array = PackedFloat32Array()    # 距下一跳的倒计时


## 地形高度采样入口。地形有起伏后，敌人的 _py 必须贴着地面走，
## 否则会整群悬空或陷进地里。
func set_terrain(t: Node) -> void:
	_terrain = t


func _ground_y(x: float, z: float) -> float:
	return float(_terrain.getHeightAtPosition(x, z, true))


func _ready() -> void:
	_px = PackedFloat32Array(); _px.resize(MAX_ENEMIES)
	_py = PackedFloat32Array(); _py.resize(MAX_ENEMIES)
	_pz = PackedFloat32Array(); _pz.resize(MAX_ENEMIES)
	_hp = PackedFloat32Array(); _hp.resize(MAX_ENEMIES)
	_bob = PackedFloat32Array(); _bob.resize(MAX_ENEMIES)
	_spawn_t = PackedFloat32Array(); _spawn_t.resize(MAX_ENEMIES)
	_flash = PackedFloat32Array(); _flash.resize(MAX_ENEMIES)
	_alive = PackedByteArray(); _alive.resize(MAX_ENEMIES)
	_free.clear()
	for i in range(MAX_ENEMIES - 1, -1, -1):
		_free.append(i)
	_grid = load("res://scripts/core/spatial_grid.gd").new(4.0)
	_build_pool()


func set_player(p: Node3D) -> void:
	_player = p


## 建节点池：instantiate 一次拿到模板，其余 duplicate（比逐个 instantiate 快得多）。
## 每只一份材质副本 —— 受击闪白必须逐只独立，共享材质会导致一只挨打全场一起闪。
func _build_pool() -> void:
	var scene: PackedScene = load(ENEMY_SCENE)
	var first: Node3D = scene.instantiate()

	# 阶段 1：复制模型节点 + 准备独立材质。
	# ⚠️ 必须和「加 AnimationPlayer」分开：一旦先给 first 挂了 AnimationPlayer，
	#    后面的 first.duplicate() 会把它一起复制，导致每只身上叠出多个 AnimationPlayer。
	for i in range(MAX_ENEMIES):
		var n: Node3D = first.duplicate() if i > 0 else first
		n.name = "Enemy%d" % i
		n.visible = false
		add_child(n)
		# 贴花只投地形层。敌人必须站在别的层，否则爆炸后会整只被染上痕迹的颜色
		_set_render_layer(n, RenderLayers.CHARACTER)

		var mi: MeshInstance3D = _find_mesh_instance(n)
		var base: Material = mi.get_surface_override_material(0)
		if base == null:
			base = mi.mesh.surface_get_material(0)
		# 预先打开自发光：运行时只改 emission / energy 这两个 uniform，
		# 绝不切换 emission_enabled —— 那会触发 shader 变体重编译，几百只一起卡死。
		var mat: StandardMaterial3D = base.duplicate() as StandardMaterial3D
		if mat == null:
			push_error("[EnemyManager] 猪精材质不是 StandardMaterial3D -> 该只无法受击闪白")
		else:
			mat.emission_enabled = true
			mat.emission = Color(0.0, 0.0, 0.0)
			mat.emission_energy_multiplier = 0.0
			mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

		_nodes.append(n)
		_mats.append(mat)

	# 阶段 2：挂跑步动画。
	# 主角用的是待机 + 跑步过程两段；猪精用另一段跑步（跑步.glb），骨骼一致可直接复用。
	# 骨骼命名与节点结构和跑步.glb 完全一致（详见 char_anim.gd 的注释），
	# 所以轨道路径可直接复用，不需要做骨骼重定向。
	# root 高度必须按猪精自己的骨架对齐，否则整群悬空。
	var rest: Vector3 = CharAnim.rest_root_of(_nodes[0])
	var anchor_y: float = CharAnim.first_root_y(CharAnim.ENEMY_RUN_PATH, CharAnim.ENEMY_RUN_NAME)
	# 素材隐含的地速要按猪精骨架 + MODEL_SCALE 换算，否则腿速和实际位移对不上（滑步）
	var base_speed: float = CharAnim.travel_speed(
		CharAnim.ENEMY_RUN_PATH, CharAnim.ENEMY_RUN_NAME, anchor_y, rest.y, MODEL_SCALE)
	_anim = CharAnim.load_inplace(
		CharAnim.ENEMY_RUN_PATH, CharAnim.ENEMY_RUN_NAME, anchor_y, rest, true)
	var lib := AnimationLibrary.new()
	lib.add_animation("run", _anim)
	for i in range(MAX_ENEMIES):
		var ap := AnimationPlayer.new()
		ap.name = "RunAnim"
		_nodes[i].add_child(ap)
		ap.add_animation_library("", lib)
		ap.speed_scale = move_speed / base_speed
		_aps.append(ap)


## 递归设渲染层。glb 实例的 mesh 都挂在子节点上，只设根节点不管用 ——
## 漏一个部件，那块就会在爆炸后被贴花染色。
func _set_render_layer(n: Node, mask: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = mask
	for c in n.get_children():
		_set_render_layer(c, mask)


func _find_mesh_instance(n: Node) -> MeshInstance3D:
	if n is MeshInstance3D:
		return n as MeshInstance3D
	for c in n.get_children():
		var r: MeshInstance3D = _find_mesh_instance(c)
		if r != null:
			return r
	return null


# ---------------- 生命周期 ----------------

func spawn(pos: Vector3, hp: float) -> int:
	if _free.is_empty():
		return -1
	var i: int = _free.pop_back()
	_px[i] = pos.x
	# 起始高度必须等于现形公式在 p=0 时的值（见 _physics_process 里的现形分支），
	# 否则刷出来那一帧先出现在地面之上，下一帧又掉进地里再升起来 —— 视觉上就是"闪一下"
	_py[i] = _ground_y(pos.x, pos.z) + BASE_Y - SPAWN_RISE
	_pz[i] = pos.z
	_hp[i] = hp
	_spawn_t[i] = SPAWN_IN_TIME
	_flash[i] = 0.0
	_bob[i] = randf() * TAU
	_alive[i] = 1
	# 用的是复用池，上一只死时挂的状态必须清干净，否则新刷出来的怪会带着燃烧
	for slot in range(_slot_count):
		var k: int = slot * MAX_ENEMIES + i
		_st_time[k] = 0.0
		_st_stack[k] = 0
		_st_tick[k] = 0.0
	_active.append(i)
	# ⚠️ 必须立刻同步节点位置：槽位是复用的，节点还停在上一只死掉的地方。
	#    只设 visible 不设位置的话，会先在旧位置闪一帧，再被 _update_render 挪走。
	_nodes[i].position = Vector3(_px[i], _py[i] - FOOT_OFFSET, _pz[i])
	_nodes[i].visible = true
	# 每只从随机相位起跑，否则几百只猪精会整齐划一地同步抬腿
	var ap: AnimationPlayer = _aps[i]
	ap.play("run")
	ap.seek(randf() * _anim.length, true)
	return i


func kill(i: int) -> void:
	if i < 0 or i >= MAX_ENEMIES or _alive[i] == 0:
		return
	var pos := Vector3(_px[i], _py[i], _pz[i])
	_alive[i] = 0
	_free.append(i)
	var k := _active.find(i)
	if k >= 0:
		_active.remove_at(k)
	_nodes[i].visible = false
	_aps[i].stop()          # 死了就停动画，省下每帧的骨骼更新
	enemy_killed.emit(pos, exp_drop)
	if _on_kill_cb.is_valid():
		_on_kill_cb.call(pos, exp_drop)


## 返回是否击杀。现形期内免疫（含 DoT 光环）。
## flash=false 用于持续伤害：燃烧每 0.5s 一跳，闪白会让敌人不停抽搐。
func damage(i: int, amount: float, flash: bool = true) -> bool:
	if i < 0 or i >= MAX_ENEMIES or _alive[i] == 0:
		return false
	if _spawn_t[i] > 0.0:
		return false
	_hp[i] -= amount
	if flash:
		_flash[i] = 1.0
	if _hp[i] <= 0.0:
		kill(i)
		return true
	return false


func alive_count() -> int:
	return _active.size()


func is_valid(i: int) -> bool:
	return i >= 0 and i < MAX_ENEMIES and _alive[i] == 1 and _spawn_t[i] <= 0.0


func position_of(i: int) -> Vector3:
	return Vector3(_px[i], _py[i], _pz[i])


## 瞄准点（头部）。武器瞄准敌人和射线判定都用它 —— 用身体中心会让弹道朝下。
## 伤害飘字、爆炸中心、掉落位置仍然用 position_of()（身体中心看着更自然）。
func aim_position(i: int) -> Vector3:
	return Vector3(_px[i], _py[i] + AIM_HEAD_OFFSET, _pz[i])


## 敌人当前的速度向量（朝玩家直线追，含减速状态倍率）。
## 火球发射时算提前量用 —— 火球慢，照当前位置射必空。
func velocity_of(i: int) -> Vector3:
	if not is_valid(i):
		return Vector3.ZERO
	if _player == null:
		return Vector3.ZERO
	var dx: float = _player.global_position.x - _px[i]
	var dz: float = _player.global_position.z - _pz[i]
	var d: float = sqrt(dx * dx + dz * dz)
	if d < 0.001:
		return Vector3.ZERO
	var spd: float = move_speed * _speed_factor(i)
	return Vector3(dx / d, 0.0, dz / d) * spd


# ---------------- 状态 API（供 DamageSystem 调用）----------------

## 注册一种状态，返回它的槽位。必须在敌人刷出来之前调用（arena 里在刷怪前 setup）。
func register_status(def: Resource) -> int:
	var slot: int = _slot_count
	_status_defs.append(def)
	_slot_count += 1
	var n: int = _slot_count * MAX_ENEMIES
	_st_time.resize(n)
	_st_stack.resize(n)
	_st_tick.resize(n)
	return slot


## 叠层 + 刷新持续时间。返回 true 表示"这一次刚好叠满"（已满层再打不会重复触发）。
func apply_status(i: int, slot: int, stacks: int) -> bool:
	if not is_valid(i):
		return false
	var def: Resource = _status_defs[slot]
	var k: int = slot * MAX_ENEMIES + i
	var was: int = _st_stack[k]
	var mx: int = maxi(1, int(def.max_stacks))
	var now: int = mini(was + stacks, mx)
	_st_stack[k] = now
	_st_time[k] = float(def.duration)
	if _st_tick[k] <= 0.0:
		_st_tick[k] = float(def.tick_interval)
	return now == mx and was < mx


func status_stacks(i: int, slot: int) -> int:
	if i < 0 or i >= MAX_ENEMIES:
		return 0
	if _st_time[slot * MAX_ENEMIES + i] <= 0.0:
		return 0
	return _st_stack[slot * MAX_ENEMIES + i]


## 清空层数并返回被消费掉的层数（0 = 本来就没有）
func consume_status(i: int, slot: int) -> int:
	if i < 0 or i >= MAX_ENEMIES:
		return 0
	var k: int = slot * MAX_ENEMIES + i
	var n: int = _st_stack[k]
	if n <= 0:
		return 0
	_st_stack[k] = 0
	_st_time[k] = 0.0
	_st_tick[k] = 0.0
	return n


## 所有状态的移速倍率连乘（两种减速叠在一起会更慢）
func _speed_factor(i: int) -> float:
	var f: float = 1.0
	for slot in range(_slot_count):
		var k: int = slot * MAX_ENEMIES + i
		if _st_time[k] > 0.0:
			f *= float(_status_defs[slot].speed_mult)
	return f


## 每帧推进：剩余时间衰减 + 燃烧按 tick 结算。
## ⚠️ 反向遍历 _active：damage() 可能击杀并从 _active 里 remove_at，
##    正序遍历会跳过元素。倒序遍历时被删掉的下标都在当前位置之后，索引仍然有效。
func _tick_statuses(delta: float) -> void:
	if _slot_count == 0:
		return
	for slot in range(_slot_count):
		var def: Resource = _status_defs[slot]
		var base: int = slot * MAX_ENEMIES
		var dps: float = float(def.damage_per_sec)
		var iv: float = maxf(0.05, float(def.tick_interval))
		for n in range(_active.size() - 1, -1, -1):
			var i: int = _active[n]
			var k: int = base + i
			if _st_time[k] <= 0.0:
				continue
			_st_time[k] -= delta
			if _st_time[k] <= 0.0:
				_st_time[k] = 0.0
				_st_stack[k] = 0
				_st_tick[k] = 0.0
				continue
			if dps <= 0.0:
				continue
			_st_tick[k] -= delta
			if _st_tick[k] <= 0.0:
				_st_tick[k] = iv
				# 持续伤害不闪白（否则燃烧的敌人会一直抽搐），也不走 DamageSystem 的 on_hit
				damage(i, dps * iv * float(_st_stack[k]), false)


# ---------------- 查询 API ----------------

## 最近的敌人（不限方向）。没有就返回 -1。
## 自动攻击用：不依赖视角，只按距离选。
func nearest(origin: Vector3, max_dist: float) -> int:
	var best := -1
	var best_d := max_dist * max_dist
	for i in _active:
		if not is_valid(i):
			continue
		var dx := _px[i] - origin.x
		var dy := _py[i] - origin.y
		var dz := _pz[i] - origin.z
		var d2 := dx * dx + dy * dy + dz * dz
		if d2 < best_d:
			best_d = d2
			best = i
	return best


## 射线 vs 球解析求交；结果按命中距离升序（穿透词条依赖此排序）
## ⚠️ 判定球心和武器瞄准点都取头部（aim_position）：球心留在腰部的话，
##    朝头部飞的射线会擦着判定球边缘过，稍微有点误差就打空。
func ray_hits(origin: Vector3, dir: Vector3, max_dist: float, out: Array) -> void:
	out.clear()
	var r2 := hit_radius * hit_radius
	for i in _active:
		if not is_valid(i):
			continue
		var ox := _px[i] - origin.x
		var oy := (_py[i] + AIM_HEAD_OFFSET) - origin.y
		var oz := _pz[i] - origin.z
		var t := ox * dir.x + oy * dir.y + oz * dir.z
		if t < 0.0 or t > max_dist:
			continue
		var d2 := ox * ox + oy * oy + oz * oz - t * t
		if d2 > r2:
			continue
		out.append({"idx": i, "dist": t - sqrt(maxf(r2 - d2, 0.0))})
	out.sort_custom(func(a, b): return a["dist"] < b["dist"])


## 球体重叠查询（AoE / 护体罡气 / 火球飞行碰撞）。判定球心一律取腰部。
func sphere_overlaps(center: Vector3, radius: float, out: Array) -> void:
	out.clear()
	var r2 := radius * radius
	for i in _active:
		if not is_valid(i):
			continue
		var dx := _px[i] - center.x
		var dy := _py[i] - center.y
		var dz := _pz[i] - center.z
		if dx * dx + dy * dy + dz * dz <= r2:
			out.append(i)


## 背后扇区查询（HUD 屏幕边缘方向箭头用）：min_ang_deg 之外、按距离升序、最多 limit_n 个
func behind_query(origin: Vector3, fwd: Vector3, min_ang_deg: float, max_dist: float, limit_n: int, out: Array) -> void:
	out.clear()
	var cos_limit := cos(deg_to_rad(min_ang_deg))
	for i in _active:
		if not is_valid(i):
			continue
		var dx := _px[i] - origin.x
		var dz := _pz[i] - origin.z
		var d := sqrt(dx * dx + dz * dz)
		if d > max_dist or d < 0.001:
			continue
		var c := (dx * fwd.x + dz * fwd.z) / d
		if c > cos_limit:
			continue
		out.append({"idx": i, "dist": d})
	out.sort_custom(func(a, b): return a["dist"] < b["dist"])
	if out.size() > limit_n:
		out.resize(limit_n)


## 视野内可见数（刷怪器第二套节流）
func count_visible(cam_pos: Vector3, fwd: Vector3, half_fov_cos: float, max_dist: float) -> int:
	var n := 0
	for i in _active:
		if not is_valid(i):
			continue
		var dx := _px[i] - cam_pos.x
		var dy := _py[i] - cam_pos.y
		var dz := _pz[i] - cam_pos.z
		var d := sqrt(dx * dx + dy * dy + dz * dz)
		if d > max_dist or d < 0.001:
			continue
		if (dx * fwd.x + dy * fwd.y + dz * fwd.z) / d >= half_fov_cos:
			n += 1
	return n


# ---------------- 每帧更新 ----------------

func _physics_process(delta: float) -> void:
	if _player == null:
		return
	var ppx := _player.global_position.x
	var ppz := _player.global_position.z

	# 状态先结算：燃烧可能打死人、减速要在本帧移动里生效，且必须跑在建网格之前
	_tick_statuses(delta)

	_grid.clear()
	for i in _active:
		_grid.insert(i, _px[i], _pz[i])

	for i in _active:
		if _spawn_t[i] > 0.0:
			_spawn_t[i] -= delta
			var p := 1.0 - clampf(_spawn_t[i] / SPAWN_IN_TIME, 0.0, 1.0)
			_py[i] = _ground_y(_px[i], _pz[i]) + BASE_Y - SPAWN_RISE * (1.0 - p)
			continue
		if _flash[i] > 0.0:
			_flash[i] = maxf(0.0, _flash[i] - delta * 8.0)
		var dx := ppx - _px[i]
		var dz := ppz - _pz[i]
		var d := sqrt(dx * dx + dz * dz)
		if d > 0.001:
			# 移速乘状态倍率（减速词条 / 状态）
			var spd: float = move_speed * _speed_factor(i)
			_px[i] += (dx / d) * spd * delta
			_pz[i] += (dz / d) * spd * delta
		_bob[i] += delta * 6.0
		# 颠簸只向上：模型原点在脚底，向下沉会穿进地面
		_py[i] = _ground_y(_px[i], _pz[i]) + BASE_Y + (sin(_bob[i]) * 0.5 + 0.5) * BOB_UP

	var sr2 := SEPARATION_RADIUS * SEPARATION_RADIUS
	for i in _active:
		if _spawn_t[i] > 0.0:
			continue
		_grid.query(_px[i], _pz[i], _nbr)
		var push_x := 0.0
		var push_z := 0.0
		for j in _nbr:
			if j == i or _spawn_t[j] > 0.0:
				continue
			var dx := _px[i] - _px[j]
			var dz := _pz[i] - _pz[j]
			var d2 := dx * dx + dz * dz
			if d2 > sr2 or d2 < 1e-8:
				continue
			var d := sqrt(d2)
			var w := SEPARATION_RADIUS * 2.0 - d
			push_x += (dx / d) * w
			push_z += (dz / d) * w
		_px[i] += push_x * SEPARATION_STRENGTH * delta
		_pz[i] += push_z * SEPARATION_STRENGTH * delta

	var lim := arena_radius - 1.0
	for i in _active:
		var v := Vector2(_px[i], _pz[i])
		if v.length() > lim:
			v = v.limit_length(lim)
			_px[i] = v.x
			_pz[i] = v.y

	for i in _active:
		if _spawn_t[i] > 0.0:
			continue
		var dx := _px[i] - ppx
		var dz := _pz[i] - ppz
		if dx * dx + dz * dz < 0.81:
			if _player.has_method("take_damage"):
				_player.take_damage(contact_damage)
			break

	_update_render()


## 把 SoA 数据写进节点：位置（脚底对齐）、朝向玩家、现形缩放、受击闪白
func _update_render() -> void:
	for i in range(MAX_ENEMIES):
		_nodes[i].visible = (_alive[i] == 1)
	var ppx := _player.global_position.x
	var ppz := _player.global_position.z
	for i in _active:
		var n: Node3D = _nodes[i]
		n.visible = true
		# 模型原点在脚底 -> 节点 y = 身体中心 - 脚底偏移
		n.position = Vector3(_px[i], _py[i] - FOOT_OFFSET, _pz[i])
		# 面向玩家：绕 Y 旋转 θ 后，模型的 +Z 面朝向 (sinθ, 0, cosθ)。
		# 令其等于指向玩家的 (dx, dz)，得 θ = atan2(dx, dz)。
		# 实测猪精正面是 +Z（不是 Godot 惯例的 -Z），所以第一版写成 atan2(-dx,-dz) 时全部背对玩家。
		var dx := ppx - _px[i]
		var dz := ppz - _pz[i]
		n.rotation.y = atan2(dx, dz)
		var s := MODEL_SCALE
		if _spawn_t[i] > 0.0:
			s *= 0.6 + 0.4 * (1.0 - clampf(_spawn_t[i] / SPAWN_IN_TIME, 0.0, 1.0))
		n.scale = Vector3(s, s, s)

		var mat: StandardMaterial3D = _mats[i]
		if mat != null:
			# 只有受击闪白。状态（燃烧 / 剑印 / 迟滞）不再染色 ——
			# 按状态给自发光会让敌人一挂状态就整只变色，看起来像身上糊了张贴图。
			# 状态本身照旧生效（减速、持续伤害），只是不再有颜色提示。
			mat.emission = Color(1.0, 1.0, 1.0)
			mat.emission_energy_multiplier = _flash[i] * FLASH_EMISSION
