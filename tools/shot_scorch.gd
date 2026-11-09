extends SceneTree
## 只看不玩：在**真 arena + 真 TerraBrush 地形**上炸一发，看地面上留下的贴花对不对。
## 专门用来回答两件事：
##   1. 四层（冲击环 / 焦痕暗 / 余烬 / 焦痕亮）是不是每层都在，会不会只剩一层
##   2. 贴花在起伏处有没有缺失
##
## ⚠️ 必须主视口：TerraBrush 在离屏 SubViewport 里会渲成一片白。
## 跑法：godot --path . --script tools/shot_scorch.gd [-- 相机距离 输出路径 炸点x 炸点z 相机高度 元素]
## 元素：0 = 火（火球爆炸）。省略就是火。
## 产物：tools/_shot_scorch.png（2×2 时间序列）+ tools/_shot_scorch_N.png
## 相机拉远能顺便检查远处地形 LOD 变粗以后，贴花会不会又被啃掉。
## 默认落点 (6, 0) 附近几乎全是平地 —— 想看"跟着起伏走"要换到 (3, 3) 这种坡上。

const ARENA := "res://scenes/levels/arena.tscn"
const VFX := preload("res://特效/脚本/特效总管.gd")
const OUT := "res://tools/_shot_scorch.png"
const TIMES := [0.30, 0.90, 1.80, 2.70]
const BLAST: float = 2.2
const WARMUP: int = 12

var _arena: Node = null
var _frame: int = 0
var _t: float = 0.0
var _next: int = 0
var _fired: bool = false
var _shots: Array = []
var _out: String = OUT
var _elem: int = VFX.Element.FIRE
var _at: Vector3 = Vector3.ZERO
var _cam_dist: float = 7.5
## 相机高度 / 距离。0.42 约 23°，0.9 约 42° —— 太斜的话近处地形的隆起会把贴花下半截挡住，
## 那样看起来像"缺一半"，其实是对的遮挡。
var _cam_h: float = 0.42


func _process(delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_build()
		return false
	if _frame < WARMUP:
		return false

	_t += delta
	if not _fired and _t > 0.15:
		_fired = true
		_arena.get_node("VFX").burst_impact(_elem, _at, BLAST)
		print("开火：%s（元素 %d）" % [str(_at), _elem])

	if _next < TIMES.size() and _t > 0.15 + float(TIMES[_next]):
		var img: Image = root.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		_shots.append(img)
		img.save_png(_out.get_basename() + "_%d.png" % _next)
		print("  截图 %.2fs" % TIMES[_next])
		_next += 1
	if _next >= TIMES.size():
		_montage()
		return true
	return false


func _build() -> void:
	var user: PackedStringArray = OS.get_cmdline_user_args()
	if user.size() > 0:
		_cam_dist = float(user[0])
	if user.size() > 1:
		_out = user[1]

	_arena = load(ARENA).instantiate()
	root.add_child(_arena)
	_arena.get_node("SpawnDirector").set_physics_process(false)
	_arena.get_node("WeaponSystem").set_process(false)
	_arena.get_node("Player").visible = false
	for c in _arena.get_children():
		if c is CanvasLayer:
			c.visible = false

	var terrain: Node = _arena.get_node("TerraBrush")
	var gx: float = 6.0
	var gz: float = 0.0
	if user.size() > 2:
		gx = float(user[2])
	if user.size() > 3:
		gz = float(user[3])
	if user.size() > 4:
		_cam_h = float(user[4])
	if user.size() > 5:
		_elem = int(user[5])
	_at = Vector3(gx, float(terrain.getHeightAtPosition(gx, gz, true)) + 0.35, gz)

	var cam := Camera3D.new()
	cam.fov = 60.0
	root.add_child(cam)
	cam.look_at_from_position(Vector3(gx - _cam_dist * 0.2, _at.y + _cam_dist * _cam_h, gz + _cam_dist),
		Vector3(gx, _at.y - 0.4, gz), Vector3.UP)
	cam.current = true


func _montage() -> void:
	var w: int = _shots[0].get_width()
	var h: int = _shots[0].get_height()
	var out := Image.create(w * 2, h * 2, false, Image.FORMAT_RGBA8)
	for i in range(_shots.size()):
		var img: Image = _shots[i]
		out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()),
			Vector2i((i % 2) * w, (i / 2) * h))
	var err: int = out.save_png(_out)
	if err != OK:
		push_error("存图失败 %d" % err)
		quit(1)
		return
	print("已存 %s" % _out)
	quit(0)
