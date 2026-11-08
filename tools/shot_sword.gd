extends SceneTree
## 只看不玩：飞剑和剑气犁地换到特效层之后，长什么样、贴不贴地。
## 专门回答三件事：
##   1. 剑身朝向对不对（长轴要沿飞行方向，不能横着飞）
##   2. 剑气痕迹在坡上会不会断成几截（这是换掉旧实现的唯一理由）
##   3. 痕迹的颜色/透明度对不对
##
## ⚠️ 必须主视口：TerraBrush 在离屏 SubViewport 里会渲成一片白。
## 跑法：godot --path . --script tools/shot_sword.gd [-- 炸点x 炸点z]
## 产物：tools/_shot_sword.png（2×2 时间序列，痕迹 1.4 秒淡完）

const ARENA := "res://scenes/levels/arena.tscn"
const OUT := "res://tools/_shot_sword.png"
## 痕迹活 1.4 秒，取四个点看它淡下去的过程
const TIMES := [0.10, 0.50, 1.00, 1.60]
const WARMUP: int = 12
const SCAR_LEN: float = 12.0

var _arena: Node = null
var _frame: int = 0
var _t: float = 0.0
var _next: int = 0
var _fired: bool = false
var _shots: Array = []
var _out: String = OUT
var _at: Vector3 = Vector3.ZERO
var _gx: float = 3.0
var _gz: float = 3.0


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
		_fire()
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
		_gx = float(user[0])
	if user.size() > 1:
		_gz = float(user[1])

	_arena = load(ARENA).instantiate()
	root.add_child(_arena)
	_arena.get_node("SpawnDirector").set_physics_process(false)
	_arena.get_node("WeaponSystem").set_process(false)
	_arena.get_node("Player").visible = false
	for c in _arena.get_children():
		if c is CanvasLayer:
			c.visible = false

	var terrain: Node = _arena.get_node("TerraBrush")
	_at = Vector3(_gx, float(terrain.getHeightAtPosition(_gx, _gz, true)) + 1.5, _gz)

	# 45° 俯视：23° 斜视时近处地形的隆起会把贴地痕迹下半截挡住，看起来像"缺了一半"
	var cam := Camera3D.new()
	cam.fov = 60.0
	root.add_child(cam)
	cam.look_at_from_position(Vector3(_gx + 0.5, _at.y + 9.0, _gz + 9.0), _at, Vector3.UP)
	cam.current = true


func _fire() -> void:
	var vfx: Node3D = _arena.get_node("VFX")
	# 三道不同方向的痕迹，横跨同一块坡地，能不能贴着起伏一眼就看出来
	var dirs := [
		Vector3(1.0, 0.0, 0.35).normalized(),
		Vector3(0.15, 0.0, -1.0).normalized(),
		Vector3(-0.9, 0.0, 0.5).normalized(),
	]
	for i in range(dirs.size()):
		var offset := Vector3(float(i) * 0.6 - 0.6, 0.0, 0.0)
		vfx.scar_mark(_at + offset, dirs[i], SCAR_LEN)

	# 五把剑摆在痕迹上方，方向各异 —— 朝向不对会立刻看出来（剑身要顺着飞的方向）
	for k in range(5):
		var ang: float = TAU * float(k) / 5.0
		var d := Vector3(cos(ang), 0.0, sin(ang))
		vfx.sword_spawn(_at + Vector3(float(k) * 0.9 - 1.8, 1.2, 0.0), d)
	print("开火：痕迹 3 道 + 飞剑 5 把，落点 %s" % str(_at))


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
