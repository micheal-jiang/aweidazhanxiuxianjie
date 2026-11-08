extends SceneTree
## 只看不玩：把 arena 从玩家视角渲一张图，用来判断"游戏现在长什么样"。
## 跑法（必须带渲染器，不能 --headless）：
##   godot --path . --script tools/shot_scene.gd
## 产物：tools/_shot_scene.png

const ARENA := "res://scenes/levels/arena.tscn"
const OUT := "res://tools/_shot_scene.png"
const W: int = 1100
const H: int = 620
const WARMUP: int = 24

var _vp: SubViewport = null
var _frame: int = 0


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_build()
		return false
	if _frame < WARMUP:
		return false
	var img: Image = _vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	img.save_png(OUT)
	print("已存 %s (%dx%d)" % [OUT, img.get_width(), img.get_height()])
	quit(0)
	return true


func _build() -> void:
	_vp = SubViewport.new()
	_vp.size = Vector2i(W, H)
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	var arena: Node = load(ARENA).instantiate()
	_vp.add_child(arena)
	# 关掉刷怪：只要世界长什么样
	arena.get_node("SpawnDirector").set_physics_process(false)
	arena.get_node("WeaponSystem").set_process(false)

	var player: Node3D = arena.get_node("Player")
	var eye: Vector3 = player.global_position + Vector3(0.0, 1.55, 0.0)

	var cam := Camera3D.new()
	cam.fov = 70.0
	_vp.add_child(cam)
	# 第三人称过肩：在玩家后上方，稍微往下看
	cam.look_at_from_position(eye + Vector3(1.1, 1.0, 4.2), eye + Vector3(-1.0, -0.6, -8.0), Vector3.UP)
	print("玩家位置 = %s" % str(player.global_position))
