extends SceneTree
## 只看不玩：把一颗弹体本体渲成一张图，用来看着色器和拖尾到底长什么样。
## 跑法（必须带渲染器，不能 --headless）：
##   godot --path . --script tools/shot_orb.gd [-- 场景路径 输出路径]
## 默认渲火球（特效/预制体/火球本体.tscn -> tools/_shot_orb.png）；
## 想看别的弹体就传：-- res://特效/预制体/<名字>.tscn res://tools/_shot_xxx.png
##
## 默认是 A/B 对比模式：上边用 tscn 里的内核配色，下边用 DARK_CORE 覆盖，
## 同一帧、同一镜头、同一速度，只有内核颜色不同 —— 用来判断"暗芯"到底有没有用。

const SCENE := "res://特效/预制体/火球本体.tscn"
const OUT := "res://tools/_shot_orb.png"
const SPEED := 0.267        # 16 m/s @60fps，游戏里的真实速度
const WARMUP := 26          # 等拖尾积满
const START_X := -4.00
const LANE_Y := 0.60        # 两条泳道的间距（一半）
const DARK_CORE := Color(0.06, 0.018, 0.004, 1.0)
const AB_MODE := false       # false 就只渲一颗（用 tscn 里的原配色）

var _scene: String = SCENE
var _out: String = OUT
var _vp: SubViewport = null
var _orbs: Array = []
var _frame: int = 0
var _x: float = START_X


func _process(delta: float) -> bool:
	_frame += 1

	# 第一帧才建：SceneTree 的 _init 阶段 root 还不在树里，节点进不去
	if _frame == 1:
		_build()
		return false

	_x += SPEED
	for i in range(_orbs.size()):
		_orbs[i].move_to(Vector3(_x, _lane_y(i), 0.0))

	if _frame > WARMUP:
		var img: Image = _vp.get_texture().get_image()
		var err := img.save_png(_out)
		if err != OK:
			push_error("存图失败 %d" % err)
			quit(1)
			return true
		print("已存 %s  (%dx%d)" % [_out, img.get_width(), img.get_height()])
		quit(0)
		return true
	return false


func _lane_y(i: int) -> float:
	if not AB_MODE:
		return 0.0
	return LANE_Y if i == 1 else -LANE_Y


func _build() -> void:
	var user: PackedStringArray = OS.get_cmdline_user_args()
	if user.size() > 0:
		_scene = user[0]
	if user.size() > 1:
		_out = user[1]

	_vp = SubViewport.new()
	_vp.size = Vector2i(720, 480)
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.04, 0.045, 0.065, 1.0)
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	e.glow_intensity = 0.55
	e.glow_bloom = 0.2
	e.glow_hdr_threshold = 0.95
	env.environment = e
	_vp.add_child(env)

	var cam := Camera3D.new()
	cam.fov = 55.0
	cam.position = Vector3(0.0, 0.0, 9.0)
	_vp.add_child(cam)
	cam.look_at_from_position(cam.position, Vector3(0.0, 0.0, 0.0), Vector3.UP)

	_add_ground()
	_spawn_orb()
	if AB_MODE:
		_spawn_orb()


## 一块暗色地面。没有地面就看不出"火球到底有没有照亮环境" ——
## 这是判断光照效果的唯一办法。球心在 y=0，半径 0.66，所以地面放在 -0.66，球正好贴地。
func _add_ground() -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30.0, 30.0)
	mi.mesh = plane
	mi.position = Vector3(0.0, -0.66, 0.0)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.15, 0.14)
	mat.roughness = 0.9
	mat.metallic = 0.0
	mi.material_override = mat
	_vp.add_child(mi)


func _spawn_orb() -> void:
	var orb: Node3D = load(_scene).instantiate()
	_vp.add_child(orb)
	var i: int = _orbs.size()
	_orbs.append(orb)
	# 弹体沿 +X 飞，所以朝向就是 +X —— 尖头弹体方向给错会横着飞
	orb.play(Vector3(_x, _lane_y(i), 0.0), 0.66, Vector3.RIGHT)

	# 第二颗：复制一份内核材质再改颜色，否则两颗共用同一个 ShaderMaterial
	if AB_MODE and i == 1:
		var core: MeshInstance3D = orb.get_node("内核")
		var mat: ShaderMaterial = core.material_override.duplicate()
		mat.set_shader_parameter("core_color", DARK_CORE)
		core.material_override = mat
