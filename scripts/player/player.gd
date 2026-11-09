extends CharacterBody3D
## 第三人称过肩角色控制器（走/冲刺读 Progression 词条，蹲走是本文件的常量）
##
## ⚠️ CROUCH_SPEED 是独立常量，不随 Progression 走。整体移速调整时必须同步改它，
##    固定为走路速度（BASE_MOVE_SPEED）的一半。

const CROUCH_SPEED: float = 1.25
const RenderLayers := preload("res://scripts/core/render_layers.gd")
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
const ARENA_R: float = 50.0

# ---------------- 动作 ----------------
## 动画库里两段动画的名字（由 _apply_anim() 建库时用同样的名字塞进去）
## 站住 <-> 跑动 没有单独的起步/停止片段，全靠 AnimationPlayer 的交叉淡化过渡。
const ANIM_IDLE: StringName = &"idle"
const ANIM_RUN: StringName = &"run"
## 站住与跑动之间交叉淡化的时长（秒）。这段就是"起步"和"停止"的全部：
## play() 会把当前姿势和下一段首帧按这个时长混合，等于引擎替我们做过渡动画。
const ANIM_BLEND: float = 0.18
## 「跑步过程」自我循环的淡化时长。这一段不是干净的循环（首末帧手差 53°、脚差 28°，
## 详见 char_anim.gd），硬循环每 0.93s 抽一下；改成播完再淡化重播，接缝被摊到 0.06s 里。
const ANIM_LOOP_BLEND: float = 0.06
## 小于这个水平速度（m/s）就算"站住了"。取 0.2 是为了不被浮点余量来回切状态。
const MOVE_EPS: float = 0.2

# ---------------- 第三人称相机 ----------------
const CAM_DISTANCE: float = 4.20     # 相机在角色后方的距离（米）
const CAM_HEIGHT: float = 1.45       # 轨道中心高度（胸口偏上）
const CAM_SHOULDER: float = 0.55     # 右肩偏移（过肩视角）；设 0 = 正后方
const CAM_PITCH_MIN_DEG: float = -62.0   # 抬头上限
const CAM_PITCH_MAX_DEG: float = 26.0    # 抬头上限（再大相机会绕到地面以下）
const CAM_MIN_Y: float = 0.35            # 相机离地最小高度，防穿地兜底
const MODEL_TARGET_HEIGHT: float = 1.75  # 模型自动缩放的目标身高（米）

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
var weapon = null

var _head: Node3D = null
var _model_root: Node3D = null
var _anim_player: AnimationPlayer = null
## 当前正在播的动画名（ANIM_IDLE / ANIM_RUN）。空 = 还没开播。
var _anim_state: StringName = &""
## 「跑步过程」这段素材自身隐含的地速（已换算到世界空间）。
## speed_scale 用它把腿速对齐到真实移速，避免滑步。
var _run_speed: float = 1.0
var _dash_cast: ShapeCast3D = null
var _yaw: float = 0.0
var _pitch: float = 0.0
var _dashing: bool = false
var _dash_t: float = 0.0
var _dash_from := Vector3.ZERO
var _dash_to := Vector3.ZERO
var _dash_cd: float = 0.0
var _invuln: float = 0.0
var _hit_fov: float = 0.0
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
	collision_mask = 1 | 64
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
## 模型：res://模型资源/人物/主角 (1).glb
## 内部结构（实测 dump）：主角 (1) > 根 > Skeleton3D > "martial artist 3d model"
##
## ⚠️ 该 glb 本身不带 AnimationPlayer（animations=0），没有任何动画。
##    站姿和跑动都是**外挂**的独立 glb，见 _apply_anim()。
func _build_model() -> void:
	_model_root = get_node_or_null("ModelRoot") as Node3D
	if _model_root == null:
		push_warning("[Player] 场景里找不到 ModelRoot 节点 -> 没有可见角色")
		return
	_fit_model()
	_apply_anim()


## 接上主角的两段动画：站住播待机，动起来播跑步。
##
## 待机 res://模型资源/动作/静态姿势01.glb
## 跑步 res://模型资源/动作/跑步过程.glb
##
## 两段都和主角共用同一套骨骼命名（head.x / neck.x / shoulder.l ...），
## 且节点结构一致（ModelRoot > 根 > Skeleton3D），所以轨道路径可直接复用。
## 细节与「原地化」处理见 scripts/core/char_anim.gd。
##
## 两段放在同一个 AnimationPlayer 的同一个库里 —— 交叉淡化才可能生效；
## 分成多个 AnimationPlayer 会因为多条动画同时驱动同一批骨骼而互相打架。
func _apply_anim() -> void:
	# root 位置必须按主角自己的骨架对齐，否则整个人悬空 / 往前窜（详见 char_anim.gd 注释）
	var rest: Vector3 = CharAnim.rest_root_of(_model_root)
	# 锚点是各自动画首帧的 root.y：待机和跑步是两条独立素材，各对齐各的
	var anchor_y: float = CharAnim.first_root_y(CharAnim.RUN_PATH, CharAnim.RUN_NAME)
	var idle_anchor_y: float = CharAnim.first_root_y(CharAnim.IDLE_PATH, CharAnim.IDLE_NAME)
	# 跑步的地速要先算 —— load_inplace 会把 X/Z 锁掉，之后就量不出来了
	_run_speed = CharAnim.travel_speed(CharAnim.RUN_PATH, CharAnim.RUN_NAME,
		anchor_y, rest.y, _model_root.scale.x)

	_anim_player = AnimationPlayer.new()
	_anim_player.name = "Anim"
	_model_root.add_child(_anim_player)
	var lib := AnimationLibrary.new()
	lib.add_animation(ANIM_IDLE, CharAnim.load_inplace(
		CharAnim.IDLE_PATH, CharAnim.IDLE_NAME, idle_anchor_y, rest, true))
	lib.add_animation(ANIM_RUN, CharAnim.load_inplace(
		CharAnim.RUN_PATH, CharAnim.RUN_NAME, anchor_y, rest, false))
	_anim_player.add_animation_library("", lib)
	# 跑步段是 LOOP_NONE（它不是干净循环），靠这个信号淡化重播
	_anim_player.animation_finished.connect(_on_anim_finished)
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
	# 播放速度只写这一个地方：跑步跟着实际水平速度走，待机固定 1 倍速
	_anim_player.speed_scale = sp / _run_speed if _anim_state == ANIM_RUN else 1.0


## 跑步段播完接着播自己。
## 它首末帧不是同一副姿势（硬循环每 0.93s 抽一下），所以走淡化重播而不是 LOOP_LINEAR。
func _on_anim_finished(_name: StringName) -> void:
	if _anim_state == ANIM_RUN:
		_anim_player.play(ANIM_RUN, ANIM_LOOP_BLEND)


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


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * MOUSE_SENS
		_pitch -= event.relative.y * MOUSE_SENS
		# 第三人称下俯仰角要收窄：±85° 会让相机钻到地面以下或翻到头顶
		_pitch = clampf(_pitch, deg_to_rad(CAM_PITCH_MIN_DEG), deg_to_rad(CAM_PITCH_MAX_DEG))


func _physics_process(delta: float) -> void:
	if _dash_cd > 0.0:
		_dash_cd -= delta
	if _invuln > 0.0:
		_invuln -= delta
	if _hit_fov > 0.0:
		_hit_fov = move_toward(_hit_fov, 0.0, delta * 14.0)

	rotation.y = _yaw
	_head.rotation.x = _pitch
	_apply_camera_ground_clamp()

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

	# 移速与冲刺冷却的真相源是 Progression（御风 / 缩地 词条），不再用本地常量
	var target_speed: float = float(_prog.move_speed)
	if Input.is_action_pressed("crouch"):
		target_speed = CROUCH_SPEED
	elif sprint_enabled and Input.is_action_pressed("sprint"):
		target_speed = float(_prog.sprint_speed)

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
	_dash_cd = float(_prog.dash_cd)
	_invuln = DASH_INVULN


## 第三人称相机防穿地：轨道俯仰到极限时会把相机绕到地面以下，这里兜底抬高。
## 只改世界坐标的 y，不动 x/z，避免影响瞄准方向。
func _apply_camera_ground_clamp() -> void:
	if camera == null:
		return
	var gp: Vector3 = camera.global_position
	if gp.y < CAM_MIN_Y:
		gp.y = CAM_MIN_Y
		camera.global_position = gp


func _clamp_arena() -> void:
	var v := Vector2(global_position.x, global_position.z)
	if v.length() > ARENA_R - 0.5:
		v = v.limit_length(ARENA_R - 0.5)
		global_position.x = v.x
		global_position.z = v.y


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


## 视野后方的敌人方向提示：改成屏幕边缘的 2D 箭头（HUD 层）。
##
## ⚠️ 第一人称时代这里是挂在玩家身上的 3D 罗盘（CompassRoot，位于局部 (0,-0.84,-1.8)）。
##    改成第三人称后相机后移 4.2m，那个罗盘就变成悬在玩家前方 1.8m 空中的实体环，
##    正对镜头糊在画面中央 —— 已整段删除，不再有 3D 罗盘。
##    方向提示改由 HUD 的 2D 箭头承担，查询入口是 EnemyManager.behind_query()。
