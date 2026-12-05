extends Node3D
## 人物 / 动作 检查工具
##
## 用法：
##   1. 把人物 glb 丢进 `人物放这里/`
##   2. 把动作 glb 丢进 `动作放这里/`
##   3. 打开 人物动作检查.tscn → 左上角两个下拉框各选一个
##   4. 鼠标左键拖拽旋转视角，滚轮缩放，空格暂停/继续
##
## 它会自动把动作里的动画轨道重定向到人物骨架上 —— 相当于手动版的
## char_anim.load_inplace，但支持任意骨骼、任意动画名。

const CHAR_DIR := "res://人物动作检查工具/人物放这里"
const ANIM_DIR := "res://人物动作检查工具/动作放这里"

## 检查用的帧率档位。动画本身不存帧率，只有时长，所以「第几帧」全靠这个换算。
## 素材是 30 或 60 就选对应的，逐帧步长 = 1 / fps。
const FPS_STEPS: Array = [24, 30, 60, 120]
## 慢放档位。检查动作细节全靠它，1.0 是原速。
const SPEED_STEPS: Array = [0.1, 0.25, 0.5, 1.0, 2.0]

## 相机
const CAM_DIST_MIN: float = 1.2
const CAM_DIST_MAX: float = 40.0
const CAM_YAW_SPEED: float = 0.008
const CAM_PITCH_SPEED: float = 0.006
const CAM_PITCH_MIN: float = -1.2
const CAM_PITCH_MAX: float = 1.2

var _char_option: OptionButton = null
var _anim_option: OptionButton = null
var _status: Label = null
var _play_btn: Button = null

## 时间轴
var _slider: HSlider = null
var _frame_label: Label = null
var _fps_spin: SpinBox = null
var _speed_btn: Button = null
var _loop_btn: Button = null

var _char_paths: Array = []
var _anim_paths: Array = []

## 当前装着的模型
var _char_root: Node3D = null
var _anim_player: AnimationPlayer = null
## 当前套着的动画。不查 `_anim_player.current_animation` —— 暂停之后它读出来是空串，
## 循环按钮会拿个空名字去 get_animation 然后报 Animation not found。
var _cur_anim: Animation = null
var _anim_len: float = 0.0
var _fps: int = 30
var _speed: float = 1.0
var _loop: bool = true
## 上次写进 Label 的帧号，只有变了才重写，省掉每帧的文本重排
var _last_frame: int = -1

## 相机轨道
var _cam: Camera3D = null
var _yaw: float = 0.6
var _pitch: float = 0.25
var _dist: float = 3.0
var _drag: bool = false
## 相机看向的点。按模型包围盒重心算，不写死 —— 否则大象精那种 4 米高的
## 模型，低头看 0.9 米高度只能看到脚踝。
var _cam_target: Vector3 = Vector3(0, 0.9, 0)


func _ready() -> void:
	_build_ui()
	_build_camera()
	_build_light()
	_scan_dirs()


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	panel.custom_minimum_size = Vector2(380, 0)
	layer.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	var t1 := Label.new()
	t1.text = "人物"
	box.add_child(t1)

	_char_option = OptionButton.new()
	_char_option.custom_minimum_size = Vector2(360, 0)
	_char_option.item_selected.connect(_on_char_selected)
	box.add_child(_char_option)

	var t2 := Label.new()
	t2.text = "动作"
	box.add_child(t2)

	_anim_option = OptionButton.new()
	_anim_option.custom_minimum_size = Vector2(360, 0)
	_anim_option.item_selected.connect(_on_anim_selected)
	box.add_child(_anim_option)

	# ---- 播放控制 ----
	var row := HBoxContainer.new()
	box.add_child(row)

	_play_btn = Button.new()
	_play_btn.text = "暂停"
	_play_btn.pressed.connect(_toggle_play)
	row.add_child(_play_btn)

	var prev_btn := Button.new()
	prev_btn.text = "◀ 帧"
	prev_btn.pressed.connect(_step_frame.bind(-1))
	row.add_child(prev_btn)

	var next_btn := Button.new()
	next_btn.text = "帧 ▶"
	next_btn.pressed.connect(_step_frame.bind(1))
	row.add_child(next_btn)

	_loop_btn = Button.new()
	_loop_btn.text = "循环"
	_loop_btn.pressed.connect(_on_loop)
	row.add_child(_loop_btn)

	var reload := Button.new()
	reload.text = "重扫"
	reload.pressed.connect(_scan_dirs)
	row.add_child(reload)

	# ---- 时间轴 ----
	_slider = HSlider.new()
	_slider.min_value = 0.0
	_slider.max_value = 0.001
	_slider.step = 0.0
	_slider.custom_minimum_size = Vector2(360, 22)
	_slider.value_changed.connect(_on_scrub)
	box.add_child(_slider)

	# ---- 帧号 / 帧率 / 速度 ----
	var info := HBoxContainer.new()
	box.add_child(info)

	_frame_label = Label.new()
	_frame_label.custom_minimum_size = Vector2(90, 0)
	_frame_label.text = "- / -"
	info.add_child(_frame_label)

	var fps_tag := Label.new()
	fps_tag.text = "FPS"
	fps_tag.modulate = Color(1, 1, 1, 0.6)
	info.add_child(fps_tag)

	_fps_spin = SpinBox.new()
	_fps_spin.min_value = 1
	_fps_spin.max_value = 240
	_fps_spin.step = 1
	_fps_spin.value = _fps
	_fps_spin.custom_minimum_size = Vector2(84, 0)
	_fps_spin.value_changed.connect(_on_fps_changed)
	info.add_child(_fps_spin)

	_speed_btn = Button.new()
	_speed_btn.text = str(_speed) + "x"
	_speed_btn.tooltip_text = "播放速度，慢放看动作细节"
	_speed_btn.pressed.connect(_on_speed)
	info.add_child(_speed_btn)

	_status = Label.new()
	_status.text = ""
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_status)

	var hint := Label.new()
	hint.text = "左键拖旋转 · 滚轮缩放 · 空格播/停 · ←→ 逐帧"
	hint.modulate = Color(1, 1, 1, 0.5)
	box.add_child(hint)


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.fov = 45.0
	_cam.far = 200.0
	add_child(_cam)
	_cam.current = true
	_update_camera()


func _build_light() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.17, 0.2)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.56, 0.62)
	e.ambient_light_energy = 1.0
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 35, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, -140, 0)
	fill.light_energy = 0.35
	add_child(fill)


## 扫描两个目录，填下拉框。文件名排序，去掉 .import
func _scan_dirs() -> void:
	_char_paths = _list_glb(CHAR_DIR)
	_anim_paths = _list_glb(ANIM_DIR)

	_char_option.clear()
	_anim_option.clear()

	if _char_paths.is_empty():
		_char_option.add_item("（人物放这里 里没有 glb）")
	else:
		for p in _char_paths:
			_char_option.add_item(String(p).get_file().get_basename())

	if _anim_paths.is_empty():
		_anim_option.add_item("（动作放这里 里没有 glb）")
	else:
		for p in _anim_paths:
			_anim_option.add_item(String(p).get_file().get_basename())

	_status.text = "人物 %d 个 · 动作 %d 个" % [_char_paths.size(), _anim_paths.size()]

	# ⚠️ 自动选中第一项并加载。
	# 只填下拉框不触发 item_selected 的话，打开场景就是一片空 —— 手动点一下才出东西，
	# 使用体验上等于"啥都没有"。
	if not _char_paths.is_empty():
		_char_option.select(0)
		_load_char(_char_paths[0])
	if not _anim_paths.is_empty():
		_anim_option.select(0)
		_apply_anim(_anim_paths[0])


func _list_glb(dir_path: String) -> Array:
	var out: Array = []
	var da := DirAccess.open(dir_path)
	if da == null:
		push_warning("[检查工具] 打不开目录：%s" % dir_path)
		return out
	for f in da.get_files():
		var low := String(f).to_lower()
		if low.ends_with(".glb") or low.ends_with(".gltf"):
			out.append(dir_path.path_join(f))
	out.sort()
	return out


func _on_char_selected(idx: int) -> void:
	if idx < 0 or idx >= _char_paths.size():
		return
	_load_char(_char_paths[idx])


func _on_anim_selected(idx: int) -> void:
	if idx < 0 or idx >= _anim_paths.size():
		return
	_apply_anim(_anim_paths[idx])


## 换人物：清掉旧的，装新的，再套一次当前动作
func _load_char(path: String) -> void:
	if _char_root != null:
		_char_root.queue_free()
		_char_root = null
	_anim_player = null
	_cur_anim = null
	_anim_len = 0.0
	_slider.max_value = 0.001
	_slider.set_value_no_signal(0.0)
	_last_frame = -1
	_update_frame_label()

	var ps := load(path) as PackedScene
	if ps == null:
		_status.text = "加载失败：%s" % path.get_file()
		return
	_char_root = ps.instantiate() as Node3D
	if _char_root == null:
		_status.text = "不是 Node3D"
		return
	add_child(_char_root)

	# 摆到原点，底部贴地
	var box := _aabb_of(_char_root)
	_char_root.position = Vector3(0, -box.position.y, 0)

	# 自动取景：看包围盒重心，距离按身高给
	_cam_target = Vector3(0, -box.position.y + box.size.y * 0.5, 0)
	_dist = clampf(maxf(box.size.y, 1.0) * 2.2, CAM_DIST_MIN, CAM_DIST_MAX)
	_update_camera()

	# 如果动作框有选中，立刻重套
	var ai: int = _anim_option.selected
	if ai >= 0 and ai < _anim_paths.size():
		_apply_anim(_anim_paths[ai])
	else:
		_status.text = "已加载人物：%s" % path.get_file().get_basename()


## 把动作 glb 的动画套到当前人物骨架上
func _apply_anim(path: String) -> void:
	if _char_root == null:
		_status.text = "先选一个人物"
		return

	var ps := load(path) as PackedScene
	if ps == null:
		_status.text = "动作加载失败：%s" % path.get_file()
		return
	var src := ps.instantiate() as Node3D
	if src == null:
		_status.text = "动作不是 Node3D"
		return

	# 从动作模型里挖出第一个 AnimationPlayer
	var src_ap: AnimationPlayer = null
	for c in src.find_children("*", "AnimationPlayer", true, false):
		src_ap = c as AnimationPlayer
		break

	# 动作 glb 也可能只有 Skeleton3D 内的动画 —— 有些导出不带 AnimationPlayer
	var lib: AnimationLibrary = null
	if src_ap != null:
		var names := src_ap.get_animation_list()
		if not names.is_empty():
			lib = AnimationLibrary.new()
			var first_name: String = String(names[0])
			var anim: Animation = src_ap.get_animation(first_name)
			lib.add_animation("preview", anim.duplicate())
		else:
			_status.text = "动作里没有动画"
	else:
		_status.text = "动作里没有 AnimationPlayer"

	src.queue_free()

	if lib == null:
		return

	# 重定向轨道到人物骨架
	var dst_sk := _find_skeleton(_char_root) as Skeleton3D
	if dst_sk == null:
		_status.text = "人物里没有 Skeleton3D"
		return
	var anim2: Animation = lib.get_animation("preview")
	var dropped := _retarget(anim2, dst_sk, _char_root.get_path_to(dst_sk))
	anim2.loop_mode = Animation.LOOP_LINEAR if _loop else Animation.LOOP_NONE

	# 装到人物自己的 AnimationPlayer
	var dst_ap: AnimationPlayer = null
	for c in _char_root.find_children("*", "AnimationPlayer", true, false):
		dst_ap = c as AnimationPlayer
		break
	if dst_ap == null:
		dst_ap = AnimationPlayer.new()
		dst_ap.name = "PreviewAnim"
		_char_root.add_child(dst_ap)

	var new_lib := AnimationLibrary.new()
	new_lib.add_animation("preview", anim2)
	if dst_ap.has_animation_library(""):
		dst_ap.remove_animation_library("")
	dst_ap.add_animation_library("", new_lib)
	dst_ap.play("preview")

	_anim_player = dst_ap
	_cur_anim = anim2
	_play_btn.text = "暂停"
	_status.text = "人物：%s  ·  动作：%s  ·  时长 %.2fs  ·  轨道 %d" % [
		_char_option.get_item_text(_char_option.selected),
		path.get_file().get_basename(),
		anim2.length,
		anim2.get_track_count()]
	if not dropped.is_empty():
		_status.text += "\n骨骼缺失，丢弃 %d 条轨道：%s" % [
			dropped.size(), ", ".join(dropped)]

	# 时间轴跟着换成新动画
	_anim_len = anim2.length
	_speed = 1.0
	_speed_btn.text = str(_speed) + "x"
	dst_ap.speed_scale = _speed
	_slider.max_value = maxf(_anim_len, 0.001)
	_slider.set_value_no_signal(0.0)
	_last_frame = -1
	_update_frame_label()


## 把轨道路径里的骨架段替换成目标人物的实际路径。
## 返回：目标骨架里根本没有的骨骼名列表 —— 这些轨道留着也只会静默失效，
## 直接删掉并报出来，比留一堆不动的手指骨清楚得多。
func _retarget(an: Animation, sk: Skeleton3D, sk_path: NodePath) -> Array:
	var names := {}
	for b in sk.get_bone_count():
		names[sk.get_bone_name(b)] = true

	var dropped: Array = []
	var i: int = an.get_track_count() - 1
	while i >= 0:
		var s := String(an.track_get_path(i))
		var colon := s.rfind(":")
		if colon < 0:
			i -= 1
			continue
		var sub := s.substr(colon + 1)
		# ⚠️ 骨骼名本身就带点（`root.x`、`c_index1.l`），不能按 `.` 拆成「骨名 + 属性」，
		# ARP 导出就是这么命名的。
		var real := _match_bone(names, sub)
		if real == "":
			dropped.append(sub)
			an.remove_track(i)
		else:
			an.track_set_path(i, NodePath("%s:%s" % [sk_path, real]))
		i -= 1

	dropped.reverse()
	return dropped


## 骨骼名映射。只认一条已知规则：Auto-Rig Pro 的修正骨带 `c_` 前缀，
## 动作文件导出时不带、绑到 ARP 骨架上的人体带 —— 所以 rank 就是这两次查询，
## 两次都没中就返回空串，由调用方丢弃轨道，不留半死轨道。
func _match_bone(names: Dictionary, bone: String) -> String:
	if names.has(bone):
		return bone
	if names.has("c_" + bone):
		return "c_" + bone
	return ""


func _find_skeleton(n: Node) -> Node:
	if n.get_class() == "Skeleton3D":
		return n
	for c in n.get_children():
		var r := _find_skeleton(c)
		if r != null:
			return r
	return null


func _aabb_of(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for c in root.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi.mesh == null:
			continue
		var b: AABB = mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _toggle_play() -> void:
	if _anim_player == null:
		return
	if _anim_player.is_playing():
		_anim_player.pause()
		_play_btn.text = "继续"
	else:
		# 播到尾巴上再按播放，从头来，不然没反应
		if not _loop and _anim_player.current_animation_position >= _anim_len - 0.001:
			_anim_player.seek(0.0, true)
		_anim_player.play()
		_play_btn.text = "暂停"


# ---------------- 时间轴 ----------------

## 每帧把播放头同步回滑块。拖动时播放器已被 _on_scrub 暂停，
## 所以 is_playing() 为假 → 不会跟手抢滑块。
func _process(_delta: float) -> void:
	if _anim_player == null or _slider == null:
		return
	if _anim_player.is_playing():
		_slider.set_value_no_signal(_anim_player.current_animation_position)
		_update_frame_label()


## 拖滑块：立即暂停并跳到该时刻。检查动作时基本都是拖着看，不该边播边拖。
func _on_scrub(v: float) -> void:
	if _anim_player == null:
		return
	if _anim_player.is_playing():
		_anim_player.pause()
		_play_btn.text = "继续"
	_anim_player.seek(v, true)
	_update_frame_label()


## 逐帧。dir = -1 上一帧 / 1 下一帧。跨过头尾就绕回去，方便首尾对比。
## ⚠️ 按整数帧走，不要在 current_animation_position 上累加 1/fps —— 秒累加会攒浮点误差，
## 走 5 步之后 round 出来就少一帧，逐帧按钮看着像"卡住不走"。
func _step_frame(dir: int) -> void:
	if _anim_player == null or _anim_len <= 0.0:
		return
	if _anim_player.is_playing():
		_anim_player.pause()
		_play_btn.text = "继续"
	var total := _total_frames()
	var cur: int = posmod(_cur_frame() + dir, total + 1)
	var t: float = clampf(float(cur) / float(_fps), 0.0, _anim_len)
	_anim_player.seek(t, true)
	_slider.set_value_no_signal(t)
	_update_frame_label()


## 总帧数 = 时长 × 帧率。动画不存帧率，所以这只是检查用的刻度。
func _total_frames() -> int:
	return maxi(1, int(round(_anim_len * float(_fps))))


func _cur_frame() -> int:
	return clampi(int(round(_anim_player.current_animation_position * float(_fps))), 0, _total_frames())


func _update_frame_label() -> void:
	if _anim_player == null or _anim_len <= 0.0:
		_frame_label.text = "- / -"
		_last_frame = -1
		return
	var cur := _cur_frame()
	if cur == _last_frame:
		return
	_last_frame = cur
	_frame_label.text = "%d / %d" % [cur, _total_frames()]


func _on_fps_changed(v: float) -> void:
	_fps = int(v)
	_last_frame = -1
	_update_frame_label()


func _on_speed() -> void:
	var i: int = SPEED_STEPS.find(_speed)
	_speed = SPEED_STEPS[(i + 1) % SPEED_STEPS.size()]
	_speed_btn.text = str(_speed) + "x"
	if _anim_player != null:
		_anim_player.speed_scale = _speed


func _on_loop() -> void:
	_loop = not _loop
	_loop_btn.text = "循环" if _loop else "单次"
	if _cur_anim != null:
		_cur_anim.loop_mode = Animation.LOOP_LINEAR if _loop else Animation.LOOP_NONE


# ---------------- 相机 ----------------

func _update_camera() -> void:
	if _cam == null:
		return
	var target := _cam_target
	var offset := Vector3(
		cos(_pitch) * sin(_yaw),
		sin(_pitch),
		cos(_pitch) * cos(_yaw)) * _dist
	_cam.look_at_from_position(target + offset, target, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_drag = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_dist = clampf(_dist * 0.92, CAM_DIST_MIN, CAM_DIST_MAX)
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_dist = clampf(_dist * 1.08, CAM_DIST_MIN, CAM_DIST_MAX)
			_update_camera()
	elif event is InputEventMouseMotion and _drag:
		var mm := event as InputEventMouseMotion
		_yaw -= mm.relative.x * CAM_YAW_SPEED
		_pitch = clampf(_pitch + mm.relative.y * CAM_PITCH_SPEED, CAM_PITCH_MIN, CAM_PITCH_MAX)
		_update_camera()
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.keycode == KEY_SPACE:
			_toggle_play()
		elif k.keycode == KEY_LEFT or k.keycode == KEY_COMMA:
			_step_frame(-1)
		elif k.keycode == KEY_RIGHT or k.keycode == KEY_PERIOD:
			_step_frame(1)
		elif k.keycode == KEY_R:
			_scan_dirs()
