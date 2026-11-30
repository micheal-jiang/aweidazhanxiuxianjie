extends CharacterBody3D
## 第三人称角色控制器（Megabonk 式自由视角：相机后上方，能看到角色周围一圈）
##
## 走/冲刺读 StatSheet，蹲走是本文件的常量。
## ⚠️ CROUCH_SPEED 是独立常量，不随属性走。整体移速调整时必须同步改它。

const CROUCH_SPEED: float = 1.25
const RenderLayers := preload("res://scripts/core/render_layers.gd")
const Strokes := preload("res://风格化处理/描边.gd")
const Toon := preload("res://风格化处理/卡通材质.gd")
const BASE_FOV: float = 75.0
const SPRINT_FOV_BONUS: float = 6.0
const DASH_FOV_BONUS: float = 6.0
const FOV_HARD_CAP: float = 88.0
const FOV_RATE: float = 25.0
const GRAVITY_UP: float = 20.0
const GRAVITY_DOWN: float = 28.0
const JUMP_VELOCITY: float = 6.8
const ACCEL: float = 45.0
const DECEL: float = 50.0
const AIR_ACCEL: float = 16.0
const AIR_DRAG: float = 0.5
const MOUSE_SENS: float = 0.00065
const DASH_DIST: float = 8.0
const DASH_TIME: float = 0.20
const DASH_INVULN: float = 0.4
const INVULN_AFTER_HIT: float = 0.6
## 活动半径。沙丘的高度图是 256x256 像素（1 像素 = 1 米），
## 以原点为中心 → 地形范围 **-128 ~ +128 米**。
## 采样实测：x=128 处高度正好变 0，之后全是 0（已经出图，没有实际网格）。
## 125 留 3 米余量。改这个值必须同步改 EnemyManager / SpawnDirector 的 arena_radius。
## 活动半径和中心统一在 MapBounds 里定义
const ARENA_R: float = MapBounds.RADIUS

# ---------------- 动作 ----------------
## 动画库里两段动画的名字（由 _apply_anim() 建库时用同样的名字塞进去）
## 站住 <-> 跑动 没有单独的起步/停止片段，全靠 AnimationPlayer 的交叉淡化过渡。
const ANIM_IDLE: StringName = &"idle"
const ANIM_RUN: StringName = &"run"
## 站住与跑动之间交叉淡化的时长（秒）。这段就是"起步"和"停止"的全部：
## play() 会把当前姿势和下一段首帧按这个时长混合，等于引擎替我们做过渡动画。
## 2026-11-11 删掉了「跑步起步 / 跑步停止」两段素材，起步和停止只剩这一条路。
const ANIM_BLEND: float = 0.18
## 小于这个水平速度（m/s）就算"站住了"。取 0.2 是为了不被浮点余量来回切状态。
const MOVE_EPS: float = 0.2
## 模型转向移动方向的角速度（弧度/秒）。
## 12 rad/s ≈ 690°/s：0.1 秒能转 69°，横向跑一步的功夫就转过来了，
## 又不会像瞬移那样"啪"地翻个面。调小 = 转身发黏、走路像在冰上滑；
## 调大 = 转身太急，看着像抽帧。
const TURN_RATE: float = 12.0

# ---------------- 第三人称相机（Megabonk 式）----------------
## 相机拉远抬高，让角色周围一大片都进画面 —— 割草类要能看见"围过来的是哪一边"。
## 过肩贴背（distance 4.2 / shoulder 0.55）在怪多时等于把半个战场关在视野外，
## 2026-11-17 按用户要求整体改成这种自由第三人称。
const CAM_DISTANCE: float = 7.00     # 相机在角色后方的距离（米）
const CAM_HEIGHT: float = 2.35       # 轨道中心高度（胸口偏上）
const CAM_SHOULDER: float = 0.0      # 肩偏移：0 = 正后方，不再偏右
const CAM_PITCH_MIN_DEG: float = -72.0   # 最多俯视 72°（俯视看地面是主要观察方式）
const CAM_PITCH_MAX_DEG: float = 16.0    # 最多仰视 16°（再大相机会绕到地面以下）
## 初始俯角。0 = 平视，负值 = 略微向下看。
## Megabonk 的默认视角是微俯视的，平视会让地面上的敌人被自己身体挡住。
const CAM_PITCH_DEFAULT_DEG: float = -16.0
## 相机离**脚下那块地面**的最小高度（米）。
## ⚠️ 必须是相对地形的高度，不能写死世界坐标 —— 这张图地面在 −14 ~ +1.5 米之间，
##    写死一个世界 y 会把相机永远顶到半空，变成俯视角色（2026-11-11 踩过）。
const CAM_MIN_ABOVE_GROUND: float = 0.35
const MODEL_TARGET_HEIGHT: float = 1.75  # 模型自动缩放的目标身高（米）

const TerrainHeight := preload("res://scripts/core/terrain_height.gd")
## 出生落位：碰撞胶囊半高 0.9，节点原点在胶囊中心（脚底在原点下方 0.9）。
## 再留 5cm 余量，保证一落地就站住、又不会有看得见的掉落。
const GROUND_CLEARANCE: float = 0.95

@export var model_scale: float = 1.0        # 自动缩放之上的额外倍率
@export var cam_distance: float = CAM_DISTANCE
@export var cam_height: float = CAM_HEIGHT
@export var cam_shoulder: float = CAM_SHOULDER
@export var auto_fit_model: bool = true     # 关掉后缩放/落地完全由你在场景里手动调
## Shift 加速跑（sprint）。逻辑全部保留，只是先关掉 —— 计划做成卡牌解锁的能力。
## 打开后：移速读 Progression.sprint_speed，FOV 额外 +SPRINT_FOV_BONUS。
@export var sprint_enabled: bool = false

var hp: float = 100.0
var camera: Camera3D = null

var _head: Node3D = null
var _model_root: Node3D = null
## 地形高度场（出生落位 + 相机防穿地）。由 arena 在 _ready 里注入，见 set_terrain。
var _ground: RefCounted = null
var _anim_player: AnimationPlayer = null
## 当前正在播的动画名（ANIM_IDLE / ANIM_RUN）。空 = 还没开播。
var _anim_state: StringName = &""
## 模型在场景里摆好的朝向基准（弧度）。建模型时从 ModelRoot.rotation.y 读一次。
## ⚠️ 转身是叠在这个基准**之上**的，不能直接写 `rotation.y = 转身角` ——
##    player.tscn 里 ModelRoot 已经绕 Y 转了 180°（glTF 正面朝 +Z，Godot 前方是 -Z），
##    盖掉它角色就会倒着跑。基准从场景读，不在代码里重复写死那个 180°。
var _yaw_base: float = 0.0
## 模型当前朝向（弧度，相对基准）。0 = 面朝玩家前方（相机正前方）。
var _model_yaw: float = 0.0
## 模型想转向的目标朝向（弧度，相对基准）。没有移动输入时保持不变 ——
## 站住的那一刻角色停在最后走的方向上，不会自己转回相机前方。
var _want_yaw: float = 0.0
var _dash_cast: ShapeCast3D = null
var _yaw: float = 0.0
var _pitch: float = deg_to_rad(CAM_PITCH_DEFAULT_DEG)
var _dashing: bool = false
var _dash_t: float = 0.0
var _dash_from := Vector3.ZERO
var _dash_to := Vector3.ZERO
var _dash_cd: float = 0.0
var _invuln: float = 0.0
var _hit_fov: float = 0.0
## 相机震动强度（trauma 制 0~1）。加的是"冲击量"，衰减由自己算：
## 用 trauma² 而不是线性，小伤害几乎不抖、大伤害抖得明显 —— 线性的会让
## 每一次普通命中都在晃，玩十分钟就晕。
var _shake: float = 0.0
var _shake_t: float = 0.0
const SHAKE_DECAY: float = 1.9
const SHAKE_FREQ: float = 42.0
const SHAKE_POS: float = 0.30
const SHAKE_ROLL: float = 0.022
var _mgr: Node3D = null
var _prog: Node = null


## 递归设渲染层。glb 模型的 mesh 都挂在子节点上，只设根节点不管用 ——
## 漏一个部件，那块就会在爆炸后被贴花染色。
func _set_render_layer(n: Node, mask: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = mask
	for c in n.get_children():
		_set_render_layer(c, mask)


func _ready() -> void:
	# 渲染层：贴地贴花只投地形那一层，玩家必须挪出去，
	# 否则站在爆炸痕迹里会被染上痕迹的颜色（物理碰撞层是另一回事，见下面的 collision_layer）
	_set_render_layer(self, RenderLayers.CHARACTER)
	Input.set_use_accumulated_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	up_direction = Vector3.UP
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.30
	max_slides = 4
	safe_margin = 0.02
	collision_layer = 2
	collision_mask = 1 | 4 | 64   # 1=地形 4=Boss 64=重物
	_build_children()


func _build_children() -> void:
	var col := CollisionShape3D.new()
	# 碰撞胶囊：0.35(直径 0.7m) -> 0.30(直径 0.6m)。
	# 原来太宽，贴墙/擦身而过时手感发木，也让玩家对自己体积没有准确概念。
	var cap := CapsuleShape3D.new()
	cap.radius = 0.30
	cap.height = 1.80
	col.shape = cap
	add_child(col)

	# 相机轨道中心（第三人称）：不再放在头部，而是抬到胸口偏上，
	# 相机作为它的子节点、往 +Z 退 CAM_DISTANCE，于是自然落在角色背后。
	_head = Node3D.new()
	_head.name = "CamPivot"
	_head.position = Vector3(0.0, cam_height, 0.0)
	add_child(_head)

	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.position = Vector3(cam_shoulder, 0.0, cam_distance)
	camera.fov = BASE_FOV
	camera.near = 0.10
	camera.far = 500.0
	_head.add_child(camera)
	camera.current = true

	_dash_cast = ShapeCast3D.new()
	_dash_cast.name = "DashCast"
	var cs := CapsuleShape3D.new()
	cs.radius = 0.30
	cs.height = 1.80
	_dash_cast.shape = cs
	_dash_cast.collision_mask = 1
	_dash_cast.max_results = 1
	add_child(_dash_cast)

	_build_model()


## 取到场景里挂的人物模型，并做「自动缩放 + 落地对齐」。
##
## 模型**只挂在场景里**（scenes/player/player.tscn 的 ModelRoot 节点），
## 代码不再实例化模型 —— 换模型、调朝向、调位置一律在编辑器里做。
## 这里只负责「自动缩放 + 落地对齐」这类换模型后仍需重算的事。
##
## 模型：res://模型资源/人物/人物182.glb
## 内部结构（实测 dump）：人物182 > root > Skeleton3D > renwumoxing
##   骨骼 60 根，命名和动画素材一致（root.x / head.x / hand.l ...）
##   骨架尺度：root.x 静止高 0.977，包围盒 1.828 × 1.892 × 0.345
##   （上一版 人物18 是 1.029 / 1.752 × 1.813 × 0.330，同源，只是尺度不同）
##
## ⚠️ 该 glb 本身不带 AnimationPlayer（animations=0），没有任何动画。
##    站姿和跑动都是**外挂**的独立 glb，见 _apply_anim()。
func _build_model() -> void:
	_model_root = get_node_or_null("ModelRoot") as Node3D
	if _model_root == null:
		push_warning("[Player] 场景里找不到 ModelRoot 节点 -> 没有可见角色")
		return
	# 转身的基准朝向（场景里摆的那个 180°），必须在第一次写 rotation 之前读
	_yaw_base = _model_root.rotation.y
	_fit_model()
	_apply_style()
	_apply_anim()


## 主角的卡通化 + 描边。和敌人走同一套（风格化处理/），只是档位取 NORMAL。
##
## 去的是 get_active_material（而不是 get_surface_override_material）——
## 主角身上没挂过 override，材质就是 glb 自带的那个，拿它当「外观来源」转成着色器材质。
func _apply_style() -> void:
	for node in _mesh_instances(_model_root):
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh.get_surface_count() != 1:
			push_error("[Player] %s 有 %d 个 surface -> material_override 只能套一份贴图，会串色" % [
				mi.name, mi.mesh.get_surface_count()])
		var mat: ShaderMaterial = Toon.build(mi.get_active_material(0), "主角 %s" % mi.name)
		if mat == null:
			continue
		# 暖色边缘光：主角贴图偏灰，在地形上很容易糊成一块，靠这道轮廓把人抠出来
		mat.set_shader_parameter("rim_strength", 0.55)
		mat.set_shader_parameter("rim_color", Color(1.0, 0.86, 0.58))
		Strokes.apply(mat, Strokes.Tier.NORMAL)
		mi.material_override = mat


## 接上主角的两段动画：站住播待机，动起来播跑步。
##
## 待机 res://模型资源/动作/静态姿势01.glb
## 跑步 res://模型资源/动作/跑步3.glb —— 和敌人共用同一份
##
## 两段都和主角共用同一套骨骼命名（head.x / neck.x / shoulder.l ...），
## 且节点结构一致（ModelRoot > 根 > Skeleton3D），所以轨道路径可直接复用。
## 细节与「原地化」处理见 scripts/core/char_anim.gd。
##
## 两段放在同一个 AnimationPlayer 的同一个库里 —— 交叉淡化才可能生效；
## 分成多个 AnimationPlayer 会因为多条动画同时驱动同一批骨骼而互相打架。
func _apply_anim() -> void:
	# 锚点是各自动画首帧的 root.y：待机和跑步是两条独立素材，各对齐各的
	var anchor_y: float = CharAnim.first_root_y(CharAnim.RUN_PATH, CharAnim.RUN_NAME)
	var idle_anchor_y: float = CharAnim.first_root_y(CharAnim.IDLE_PATH, CharAnim.IDLE_NAME)

	_anim_player = AnimationPlayer.new()
	_anim_player.name = "Anim"
	_model_root.add_child(_anim_player)
	var lib := AnimationLibrary.new()
	lib.add_animation(ANIM_IDLE, CharAnim.load_inplace(
		CharAnim.IDLE_PATH, CharAnim.IDLE_NAME, idle_anchor_y, _model_root))
	lib.add_animation(ANIM_RUN, CharAnim.load_inplace(
		CharAnim.RUN_PATH, CharAnim.RUN_NAME, anchor_y, _model_root))
	_anim_player.add_animation_library("", lib)
	_anim_state = ANIM_IDLE
	_anim_player.play(ANIM_IDLE)


## 只在「跑起来」「停下来」这两个时刻切状态，跑动过程中不重播。
## 过渡完全交给 play(名字, ANIM_BLEND)：引擎把当前姿势和新动画首帧混合，
## 于是「起步」「停止」不需要单独的动画片段。
## 跑步的播放速度跟着实际水平速度走，避免滑步；待机固定 1 倍速。
func _update_anim() -> void:
	if _anim_player == null:
		return
	var sp: float = Vector2(velocity.x, velocity.z).length()
	var moving: bool = sp > MOVE_EPS
	var want: StringName = ANIM_RUN if moving else ANIM_IDLE
	if want != _anim_state:
		_anim_state = want
		_anim_player.play(want, ANIM_BLEND)
	# 播放速度只写这一个地方：跑步跟着实际水平速度走，待机固定 1 倍速。
	# 基准是「素材 1 倍速对应多少米/秒」，见 CharAnim.RUN_GROUND_SPEED 的说明 ——
	# 素材是原地跑，量不出天然地速，所以这个基准是人给定的。
	_anim_player.speed_scale = sp / CharAnim.RUN_GROUND_SPEED if _anim_state == ANIM_RUN else 1.0


## 自动缩放 + 落地对齐。想完全手动调就把 auto_fit_model 设成 false。
func _fit_model() -> void:
	if not auto_fit_model:
		return
	var inst: Node3D = _model_root

	# 自动缩放：按模型自身包围盒高度归一到目标身高，
	# 这样以后换模型不用手动重调数字。
	var b := _aabb_under(inst)
	if b.size.y > 0.001:
		var s: float = (MODEL_TARGET_HEIGHT / b.size.y) * model_scale
		inst.scale = Vector3(s, s, s)

	# 落地对齐：让脚底贴在胶囊底部（player 局部 y = -0.90），避免悬空或插进地面
	b = _aabb_under(inst)
	inst.position.y -= b.position.y + 0.90


## 求 node 下所有网格在世界父级空间里的整体包围盒（不依赖 is_inside_tree）
func _aabb_under(node: Node) -> AABB:
	var out := AABB()
	var started := false
	var stop: Node = node.get_parent() if node.get_parent() != null else node
	for mi in _mesh_instances(node):
		var b: AABB = mi.get_aabb()
		var t: Transform3D = _xform_up_to(mi, stop)
		for c in _aabb_corners(b):
			var p: Vector3 = t * c
			if not started:
				out = AABB(p, Vector3.ZERO)
				started = true
			else:
				out = out.expand(p)
	return out


## 从 n 逐级向上累乘 transform，直到 stop（不含 stop）
func _xform_up_to(n: Node3D, stop: Node) -> Transform3D:
	var t := n.transform
	var p: Node = n.get_parent()
	while p != null and p != stop and p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


func _aabb_corners(b: AABB) -> Array:
	var out: Array = []
	for cx in range(2):
		for cy in range(2):
			for cz in range(2):
				out.append(b.position + Vector3(
					b.size.x * float(cx),
					b.size.y * float(cy),
					b.size.z * float(cz)
				))
	return out


func _mesh_instances(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_mesh_instances(c))
	return out


func bind_enemies(mgr: Node3D) -> void:
	_mgr = mgr


## 由 arena 注入 Progression 节点（血量真相源）
func bind_progression(prog: Node) -> void:
	_prog = prog


## 注入地形并建高度场。出生落位和相机防穿地都要用它。
## 必须在 arena 的 _ready 里注入 —— 那时场景里的 TerraBrush 才就位。
func set_terrain(t: Node) -> void:
	_ground = TerrainHeight.new()
	_ground.build(t)


## 地形被局部改动后同步 CPU 高度场 —— 不调的话角色还站在旧高度上（表现为悬空 / 埋进土里）。
## 区域用纹素下标给，实际同步在 TerrainHeight.patch_rect() 里。
func patch_ground(img: Image, ix0: int, iz0: int, ix1: int, iz1: int) -> void:
	if _ground == null:
		push_error("[Player] 地形没注入 -> 无法同步高度场")
		return
	_ground.patch_rect(img, ix0, iz0, ix1, iz1)


## 把角色放到脚下地面上。
##
## ⚠️ 出生点**不写死在场景里**。地形高度一改，写死的 y 就变成
##    「开场从十几米高空自由落体」——2026-11-11 地形从 +15 米降到 −6 米时就是这么炸的。
##    所以一律按地形高度算：原点 = 地面 + 胶囊半高。
func snap_to_ground() -> void:
	if _ground == null:
		push_error("[Player] 还没注入地形 -> 无法落位，角色会悬在出生点往下掉")
		return
	global_position.y = _ground.height_at(global_position.x, global_position.z) + GROUND_CLEARANCE
	velocity = Vector3.ZERO


## 任意世界坐标处的地面高度。传送门这类场景物件落地用它 ——
## 和角色贴地读的是同一张 CPU 高度表，不会出现「物件挂在渲染面上、角色走在物理面上」。
func ground_height_at(x: float, z: float) -> float:
	if _ground == null:
		push_error("[Player] 还没注入地形 -> 取不到地面高度")
		return NAN
	return _ground.height_at(x, z)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * MOUSE_SENS
		_pitch -= event.relative.y * MOUSE_SENS
		# 第三人称下俯仰角要收窄：±85° 会让相机钻到地面以下或翻到头顶
		_pitch = clampf(_pitch, deg_to_rad(CAM_PITCH_MIN_DEG), deg_to_rad(CAM_PITCH_MAX_DEG))


func _physics_process(delta: float) -> void:
	# Progression 由 arena.gd 的 _wire() 注入。拿不到就别往下跑 ——
	# 否则会在 _move() 里报 "Nonexistent function 'stat' in base 'Nil'"，
	# 那个报错完全看不出真因。这里直接说清楚，然后停掉物理。
	if _prog == null:
		push_error("[Player] 没有绑定 Progression，物理已停。检查场景根节点的 _wire() 是否执行。")
		set_physics_process(false)
		return

	if _dash_cd > 0.0:
		_dash_cd -= delta
	if _invuln > 0.0:
		_invuln -= delta
	if _hit_fov > 0.0:
		_hit_fov = move_toward(_hit_fov, 0.0, delta * 14.0)

	rotation.y = _yaw
	_head.rotation.x = _pitch
	_apply_shake(delta)
	_apply_camera_ground_clamp()
	_turn_model(delta)

	if Input.is_action_just_pressed("dash") and _dash_cd <= 0.0 and not _dashing:
		_start_dash()

	if _dashing:
		_dash_t += delta
		var t := clampf(_dash_t / DASH_TIME, 0.0, 1.0)
		var e := 1.0 - (1.0 - t) * (1.0 - t)
		global_position = _dash_from.lerp(_dash_to, e)
		velocity = Vector3.ZERO
		if t >= 1.0:
			_dashing = false
	else:
		_move(delta)

	_clamp_arena()
	_update_fov(delta)
	_update_anim()


func _move(delta: float) -> void:
	var wish := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var right := fwd.cross(Vector3.UP)
	var wish_dir := (right * wish.x + fwd * -wish.y)
	if wish_dir.length_squared() > 1.0:
		wish_dir = wish_dir.normalized()

	# 转身目标：身体朝**实际走的方向**，不是相机方向。
	# 于是按 A/D 是侧身转过去跑、按 S 是转过头朝后跑，而不是保持正脸侧滑/倒退。
	# 只要摇杆有偏移就更新目标，长度不足 1 也没关系 —— 方向才是要的。
	if wish_dir.length_squared() > 0.0001:
		_want_yaw = _facing_for(wish_dir)

	# 移速与冲刺冷却的真相源是 StatSheet
	var target_speed: float = float(_prog.stat(&"move_speed"))
	if Input.is_action_pressed("crouch"):
		target_speed = CROUCH_SPEED
	elif sprint_enabled and Input.is_action_pressed("sprint"):
		target_speed = float(_prog.sprint_speed())

	var target_vel := wish_dir * target_speed
	var on_floor := is_on_floor()
	var rate: float
	if wish_dir.length_squared() < 0.001:
		rate = DECEL if on_floor else AIR_DRAG
	else:
		rate = ACCEL if on_floor else AIR_ACCEL
	velocity.x = move_toward(velocity.x, target_vel.x, rate * delta)
	velocity.z = move_toward(velocity.z, target_vel.z, rate * delta)

	if on_floor:
		if Input.is_action_just_pressed("jump"):
			velocity.y = JUMP_VELOCITY
	else:
		velocity.y -= (GRAVITY_UP if velocity.y > 0.0 else GRAVITY_DOWN) * delta

	move_and_slide()


## 让模型正面朝向世界方向 dir 时，模型自己（相对基准）该转多少弧度。
##
## 三层旋转要一起算，少一层朝向就错：
##   1. 模型正面朝 **+Z**（glTF 规范）—— 所以目标是 `atan2(dir.x, dir.z)`
##   2. 场景基准 `_yaw_base`（player.tscn 里那个 180°，把 +Z 掰回 -Z）
##   3. 机体本身的 `_yaw` —— ModelRoot 是 player 的子节点，玩家转鼠标它跟着转
## 模型的世界朝向 = `_yaw + _yaw_base + _model_yaw`，反解出最后一项就是下面这行。
func _facing_for(dir: Vector3) -> float:
	return atan2(dir.x, dir.z) - _yaw_base - _yaw


## 把模型朝向平滑转到 _want_yaw。
##
## ⚠️ 写的是 `_yaw_base + _model_yaw`，不是 `_model_yaw` ——
##    场景里 ModelRoot 那个 180° 是模型的正面基准，盖掉就会倒着跑。
##
## 用固定角速度而不是 lerp：lerp 的转速会随差值变小而变慢，
## 表现出来是"快转好了却一直差最后几度"，转身发黏。
func _turn_model(delta: float) -> void:
	if _model_root == null:
		return
	var d: float = angle_difference(_model_yaw, _want_yaw)
	_model_yaw += clampf(d, -TURN_RATE * delta, TURN_RATE * delta)
	_model_root.rotation.y = _yaw_base + _model_yaw


func _start_dash() -> void:
	var wish := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var fwd := Vector3(-sin(_yaw), 0.0, -cos(_yaw))
	var right := fwd.cross(Vector3.UP)
	var dir := (right * wish.x + fwd * -wish.y)
	if dir.length_squared() < 0.001:
		dir = fwd
	dir = dir.normalized()

	var dist := DASH_DIST
	_dash_cast.target_position = Vector3(0.0, 0.0, -DASH_DIST)
	_dash_cast.force_shapecast_update()
	if _dash_cast.is_colliding():
		var p := _dash_cast.get_collision_point(0)
		dist = clampf(global_position.distance_to(p) - 0.5, 0.0, DASH_DIST)
	if dist < 0.5:
		return

	_dash_from = global_position
	var dest := _dash_from + dir * dist
	var v := Vector2(dest.x, dest.z)
	if v.length() > ARENA_R - 0.5:
		v = v.limit_length(ARENA_R - 0.5)
		dest.x = v.x
		dest.z = v.y
	_dash_to = dest
	_dash_t = 0.0
	_dashing = true
	# 冲刺期间不走 _move()，转身目标得在这里给，否则身体会横着窜出去
	_want_yaw = _facing_for(dir)
	_dash_cd = float(_prog.stat(&"dash_cd"))
	_invuln = DASH_INVULN


## 命中停顿（顿帧）。dur 是**真实时间**，不受 time_scale 影响 ——
## 否则顿帧会把自己也冻住，永远醒不过来。
##
## ⚠️ busy 锁：一秒钟十几次命中时，多个 await 会互相把 time_scale 抢回 1.0，
##    表现是时间一直在 0.05~1.0 之间乱跳，比不顿帧还难受。
##    这里一次只放一个，结束才开下一次。
var _hitstop_busy: bool = false

func hitstop(dur: float, scale: float) -> void:
	if _hitstop_busy:
		return
	var comfort := get_node_or_null("/root/MotionComfort")
	if comfort != null and float(comfort.hitstop_scale) <= 0.0:
		return
	_hitstop_busy = true
	Engine.time_scale = scale
	await get_tree().create_timer(dur, true, false, true).timeout
	Engine.time_scale = 1.0
	_hitstop_busy = false


## 加一次震动。amount 是"冲击量"不是"时长"：
##   普通命中 0.04 / 暴击 0.06 / 击杀 0.09 / 精英击杀 0.18 / 自己挨打 0.35
## 多次叠加会被 1.0 截住 —— 高频攻击不会把镜头晃飞。
func shake(amount: float) -> void:
	_shake = minf(1.0, _shake + amount)


## 三个不同频率的正弦叠出来的抖动。不用真噪声，肉眼看不出区别，
## 而且 sin 是确定性的，录像复现时抖动轨迹一致。
func _apply_shake(delta: float) -> void:
	var base := Vector3(cam_shoulder, 0.0, cam_distance)
	if _shake <= 0.0:
		camera.position = base
		camera.rotation.z = 0.0
		return
	_shake_t += delta * SHAKE_FREQ
	var k: float = _shake * _shake
	camera.position = base + Vector3(
		sin(_shake_t * 1.7) * SHAKE_POS * k,
		sin(_shake_t * 2.3 + 1.1) * SHAKE_POS * k,
		sin(_shake_t * 1.3 + 2.7) * SHAKE_POS * 0.5 * k
	)
	camera.rotation.z = sin(_shake_t * 2.9) * SHAKE_ROLL * k
	_shake = maxf(0.0, _shake - delta * SHAKE_DECAY)


## 第三人称相机防穿地：轨道俯仰到极限时会把相机绕到地面以下，这里兜底抬高。
## 只改世界坐标的 y，不动 x/z，避免影响瞄准方向。
## 基准是**相机脚下那块地形**的高度（见 CAM_MIN_ABOVE_GROUND）。
func _apply_camera_ground_clamp() -> void:
	# 地形没注入时不钳位。这种漏注入由 snap_to_ground() 在开场就 push_error 暴露，
	# 这里再报只会变成每帧刷屏。
	if camera == null or _ground == null:
		return
	var gp: Vector3 = camera.global_position
	var floor_y: float = _ground.height_at(gp.x, gp.z) + CAM_MIN_ABOVE_GROUND
	if gp.y < floor_y:
		gp.y = floor_y
		camera.global_position = gp


func _clamp_arena() -> void:
	var c := MapBounds.clamp_xz(global_position.x, global_position.z)
	global_position.x = c.x
	global_position.z = c.y


func _update_fov(delta: float) -> void:
	var want := BASE_FOV
	var comfort := get_node_or_null("/root/MotionComfort")
	var dyn := true
	if comfort != null:
		want = float(comfort.base_fov)
		dyn = bool(comfort.dynamic_fov_enabled)
	if dyn:
		if _dashing:
			want += DASH_FOV_BONUS
		elif sprint_enabled and Input.is_action_pressed("sprint") and is_on_floor():
			want += SPRINT_FOV_BONUS
	want = minf(want, FOV_HARD_CAP) - _hit_fov
	camera.fov = move_toward(camera.fov, want, FOV_RATE * delta)


## 受伤入口
## 血量唯一真相源是 Progression（autoload），本类的 hp 仅作镜像，
## 避免"玩家有两套血条"的经典 bug。EnemyManager 走自研判定后调这里。
func take_damage(amount: float) -> void:
	if _invuln > 0.0:
		return
	if _prog != null and _prog.has_method("take_damage"):
		_prog.take_damage(amount)
		hp = float(_prog.hp)
	else:
		hp -= amount
	_invuln = INVULN_AFTER_HIT
	_hit_fov = 2.0
	shake(0.35)


## 视野后方的敌人方向提示：改成屏幕边缘的 2D 箭头（HUD 层）。
##
## ⚠️ 第一人称时代这里是挂在玩家身上的 3D 罗盘（CompassRoot，位于局部 (0,-0.84,-1.8)）。
##    改成第三人称后相机后移 4.2m，那个罗盘就变成悬在玩家前方 1.8m 空中的实体环，
##    正对镜头糊在画面中央 —— 已整段删除，不再有 3D 罗盘。
##    方向提示改由 HUD 的 2D 箭头承担，查询入口是 EnemyManager.behind_query()。
