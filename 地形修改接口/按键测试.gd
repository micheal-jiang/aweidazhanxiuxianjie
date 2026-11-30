extends Node
## 地形修改接口的按键测试 —— **临时脚手架**，正式技能接上接口之后把这个节点删掉。
##
## 1 隆起 · 2 下陷 · 3 地脊 · 4 沟壑 · 5 削平 · 6 复原
## 作用点固定在角色**正前方 9 米**，方向取相机朝向（去掉俯仰），开局就能用。
##
## 参数都按坡度红线算过（平滑圆顶最大斜率 ≈ 1.5 × 高度 / 过渡带，红线 22°）：
##   隆起 2.5 / 半径 10  -> 20.6°
##   地脊 2.0 / 半宽  8  -> 20.6°
## 想更夸张就一起把半径调大，别只调高度 —— 陡壁会出黑面。

const DISTANCE: float = 9.0
const CIRCLE_RADIUS: float = 10.0
const CIRCLE_DELTA: float = 2.5
const STRIP_LENGTH: float = 18.0
const STRIP_HALF_WIDTH: float = 8.0
const STRIP_DELTA: float = 2.0
const FLATTEN_RADIUS: float = 12.0

## 玩家胶囊半高 + 余量（和 player.gd 的 GROUND_CLEARANCE 一致）。
## 地形抬到脚下时如果不把人抬起来，CharacterBody3D 会埋在 HeightMapShape3D 里
## —— 那个形状对深穿透没有恢复能力，埋进去就出不来了。
const BURY_MARGIN: float = 0.95

var _editor: Node = null
var _player: Node3D = null
var _status: Label = null


func setup(editor: Node, player: Node3D) -> void:
	_editor = editor
	_player = player
	_build_hint()


func _unhandled_input(event: InputEvent) -> void:
	if _editor == null:
		return
	if not (event is InputEventKey):
		return
	var k: InputEventKey = event as InputEventKey
	if not k.pressed or k.echo:
		return

	var t: Vector3 = _target()
	var f: Vector3 = _forward()
	match k.keycode:
		KEY_1:
			_run("隆起", func(): _editor.shift_circle(t, CIRCLE_RADIUS, CIRCLE_DELTA))
		KEY_2:
			_run("下陷", func(): _editor.shift_circle(t, CIRCLE_RADIUS, -CIRCLE_DELTA))
		KEY_3:
			_run("地脊", func(): _editor.shift_strip(t, f, STRIP_LENGTH, STRIP_HALF_WIDTH, STRIP_DELTA))
		KEY_4:
			_run("沟壑", func(): _editor.shift_strip(t, f, STRIP_LENGTH, STRIP_HALF_WIDTH, -STRIP_DELTA))
		KEY_5:
			_run("削平", func(): _editor.flatten_circle(t, FLATTEN_RADIUS))
		KEY_6:
			_run("复原", func(): _editor.restore())


## 执行一次修改，顺手把埋在土里的角色顶回地面。
func _run(name: String, action: Callable) -> void:
	var t0: int = Time.get_ticks_usec()
	action.call()
	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0

	var gh: float = _editor.height_at(_player.global_position.x, _player.global_position.z)
	if _player.global_position.y < gh + BURY_MARGIN:
		_player.snap_to_ground()

	print("[地形] %s  耗时 %.2f ms  目标点高度 %.2f" % [
		name, ms, _editor.height_at(_target().x, _target().z)])
	if _status != null:
		_status.text = "最近操作：%s（%.2f ms）" % [name, ms]


func _target() -> Vector3:
	return _player.global_position + _forward() * DISTANCE


## 相机朝向去掉俯仰 —— 抬头看天时也要沿脚下水平方向放地形
func _forward() -> Vector3:
	var f: Vector3 = -_player.camera.global_transform.basis.z
	f.y = 0.0
	if f.length() < 0.001:
		push_error("[地形按键] 相机朝向是竖直的 -> 取不到水平方向")
		return Vector3.FORWARD
	return f.normalized()


## 显示这排按键提示。默认关 —— 这是开发期的地形沙盒提示，
## 留在正式画面里很像半成品。要用的时候在检查器里打开。
@export var show_help: bool = false


func _build_hint() -> void:
	if not show_help:
		return
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "地形修改提示"
	layer.layer = 3
	add_child(layer)

	var lb: Label = Label.new()
	# HUD 的等级/境界文字在 (20, 14)，血条在 y=598 —— 这块空白刚好塞得下
	lb.position = Vector2(20.0, 200.0)
	lb.text = "地形修改（开局可用）\n1 隆起   2 下陷   3 地脊   4 沟壑   5 削平   6 复原"
	lb.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	lb.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0))
	lb.add_theme_constant_override("outline_size", 6)
	lb.add_theme_font_size_override("font_size", 20)
	layer.add_child(lb)

	_status = Label.new()
	_status.position = Vector2(20.0, 256.0)
	_status.text = "最近操作：—"
	_status.add_theme_color_override("font_color", Color(0.75, 0.9, 0.8))
	_status.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0))
	_status.add_theme_constant_override("outline_size", 6)
	_status.add_theme_font_size_override("font_size", 18)
	layer.add_child(_status)
