extends SceneTree
## 只看不玩：走一遍主角的动作切换 —— 待机 -> 跑 -> 待机。
##
## 验四件事：
##   1. 站着时播 "idle"，speed_scale = 1，且骨骼真的在动
##   2. 脚底落在地面上（root 高度重定向没搞错，否则整个人悬空）
##   3. 给上速度 -> 切 "run"，speed_scale 跟着水平速度走（对齐地速，不滑步）
##   4. 速度归零 -> 立刻淡化回 "idle"，speed_scale 回 1
##
## 站<->跑之间没有独立的起步/停止片段，靠 play(名字, ANIM_BLEND) 交叉淡化。
##
## ⚠️ 必须主视口：TerraBrush 在离屏 SubViewport 里会渲成一片白。
## 跑法：godot --path . --script tools/shot_idle.gd
## 产物：tools/_shot_idle.png（4×2：待机两帧 + 跑动三帧 + 回待机三帧）

const ARENA := "res://scenes/levels/arena.tscn"
const OUT := "res://tools/_shot_idle.png"
## 待机采样时刻（秒）。待机是 1.5s 的循环
const IDLE_TIMES := [0.30, 1.00]
## 跑起来之后按这些时刻采样（跑步段 0.933s，播完会淡化重播）
const RUN_TIMES := [0.20, 0.70, 1.30, 1.90]
const RUN_WANT := ["run", "run", "run", "run"]
## 速度归零之后按这些时刻采样，看淡化回待机的过程
const STOP_TIMES := [0.10, 0.45]
const STOP_WANT := ["idle", "idle"]
const WARMUP: int = 10
## 假的移动速度，用来逼出跑步态
const FAKE_SPEED: float = 3.0

var _arena: Node = null
var _player: Node = null
var _frame: int = 0
var _t: float = 0.0
var _next: int = 0
var _phase: int = 0
var _shots: Array = []
var _fails: Array[String] = []
var _bone0: Transform3D
var _bone1: Transform3D


func _process(delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_build()
		return false
	if _frame < WARMUP:
		return false

	_t += delta

	if _phase == 0:
		if _next < IDLE_TIMES.size() and _t > float(IDLE_TIMES[_next]):
			_check_idle_pose()
			_grab()
			_next += 1
		if _next >= IDLE_TIMES.size():
			_check_idle_motion()
			_phase = 1
			_next = 0
			_t = 0.0
			_player.velocity = Vector3(FAKE_SPEED, 0.0, 0.0)
		return false

	if _phase == 1:
		# 物理关掉了，速度是我们自己写死的；状态机要每帧推一次才会自己往下走
		_player._update_anim()
		if _next < RUN_TIMES.size() and _t > float(RUN_TIMES[_next]):
			_check_state(RUN_WANT[_next], "t=%.2fs" % float(RUN_TIMES[_next]))
			_grab()
			_next += 1
		if _next >= RUN_TIMES.size():
			_phase = 2
			_next = 0
			_t = 0.0
			_player.velocity = Vector3.ZERO
		return false

	_player._update_anim()
	if _next < STOP_TIMES.size() and _t > float(STOP_TIMES[_next]):
		_check_state(STOP_WANT[_next], "停 t=%.2fs" % float(STOP_TIMES[_next]))
		_grab()
		_next += 1
	if _next >= STOP_TIMES.size():
		_montage()
		return true
	return false


func _build() -> void:
	_arena = load(ARENA).instantiate()
	root.add_child(_arena)
	for n in ["SpawnDirector", "EnemyManager", "WeaponSystem", "GameDirector", "Progression"]:
		var nd: Node = _arena.get_node_or_null(n)
		if nd != null:
			nd.set_physics_process(false)
			nd.set_process(false)
	for c in _arena.get_children():
		if c is CanvasLayer:
			c.visible = false

	_player = _arena.get_node("Player")
	# 只关物理，动画照跑（_update_anim 由 _physics_process 驱动，我们在测试里手动调）
	_player.set_physics_process(false)

	# 相机摆到角色正前方 2.6m、略高于胸口，3/4 侧一点点，方便看姿势
	var feet: Vector3 = _player.global_position
	var eye := Vector3(feet.x + 1.1, feet.y + 1.15, feet.z - 2.4)
	var cam := Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	cam.look_at_from_position(eye, Vector3(feet.x, feet.y + 0.35, feet.z), Vector3.UP)
	cam.current = true

	print("动画库 = %s" % str(_player._anim_player.get_animation_list()))
	print("跑步段地速 _run_speed = %.3f m/s（模型缩放 %.3f）" % [
		_player._run_speed, _player.get_node("ModelRoot").scale.x])
	print("当前动画 = %s  在播 = %s  speed_scale = %.2f" % [
		_player._anim_player.current_animation, str(_player._anim_player.is_playing()),
		_player._anim_player.speed_scale])


func _bone_xf() -> Transform3D:
	var sk: Node = _find_skel(_player.get_node("ModelRoot"))
	return (sk as Skeleton3D).global_transform * (sk as Skeleton3D).get_bone_global_pose(8)


func _find_skel(n: Node) -> Node:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var r: Node = _find_skel(c)
		if r != null:
			return r
	return null


func _check_idle_pose() -> void:
	_check_state("idle", "待机")
	# 脚底必须落在地面上：模型包围盒最低点 ≈ 胶囊底部（player 局部 -0.90）
	var low: float = _model_low_world()
	var want: float = _player.global_position.y - 0.90
	print("脚底 world_y = %.3f，期望 %.3f（差 %+.3f m）" % [low, want, low - want])
	if absf(low - want) > 0.12:
		_fails.append("脚底离期望高度差 %.3f m —— root 高度重定向错了，人悬空/陷地" % (low - want))
	if _shots.is_empty():
		_bone0 = _bone_xf()


func _check_idle_motion() -> void:
	_bone1 = _bone_xf()
	var d: float = _bone0.origin.distance_to(_bone1.origin)
	print("0.7s 内骨骼位移 = %.5f m（待机是微动，> 0 就说明动画在驱动骨架）" % d)
	if d < 0.0002:
		_fails.append("骨骼完全没动，待机动画没驱动骨架")


## 断言当前动画名 + speed_scale 是否符合预期
func _check_state(want: String, tag: String) -> void:
	var cur: String = String(_player._anim_player.current_animation)
	var rate: float = _player._anim_player.speed_scale
	if cur != want:
		_fails.append("%s 播的是 %r，应为 %r" % [tag, cur, want])
	# 只有跑步跟着速度走；待机固定 1 倍速
	var want_rate: float = FAKE_SPEED / _player._run_speed if want == "run" else 1.0
	if absf(rate - want_rate) > 0.01:
		_fails.append("%s 的 speed_scale = %.3f，应为 %.3f" % [tag, rate, want_rate])
	print("%s -> %s  speed_scale = %.3f（应 %.3f）" % [tag, cur, rate, want_rate])


## 模型所有网格在世界空间的最低点
func _model_low_world() -> float:
	var low: float = INF
	for mi in _meshes(_player.get_node("ModelRoot")):
		var b: AABB = mi.global_transform * mi.get_aabb()
		low = minf(low, b.position.y)
	return low


func _meshes(n: Node) -> Array:
	var out: Array = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out


func _grab() -> void:
	var img: Image = root.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	_shots.append(img)
	img.save_png(OUT.get_basename() + "_%d.png" % _shots.size())


func _montage() -> void:
	var w: int = _shots[0].get_width()
	var h: int = _shots[0].get_height()
	var cols: int = 4
	var rows: int = (_shots.size() + cols - 1) / cols
	var out := Image.create(w * cols, h * rows, false, Image.FORMAT_RGBA8)
	for i in range(_shots.size()):
		var img: Image = _shots[i]
		out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()),
			Vector2i((i % cols) * w, (i / cols) * h))
	var err: int = out.save_png(OUT)
	if err != OK:
		push_error("存图失败 %d" % err)
		quit(1)
		return
	print("\n===== 结果 =====")
	if _fails.is_empty():
		print("全部通过")
	else:
		for f in _fails:
			print("  ✗ ", f)
	print("已存 %s" % OUT)
	quit(0)
