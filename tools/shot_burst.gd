extends SceneTree
## 只看不玩：把火球爆炸渲成一组图，检查"命中之后到底剩下了什么"。
## 跑法（必须带渲染器，不能 --headless）：
##   godot --path . --script tools/shot_burst.gd
## 产物：tools/_shot_burst.png（3 列 × 2 行时间序列）+ 每帧单图 _shot_burst_N.png
##
## 为什么不用真 arena 场景：TerraBrush 地形在离屏 SubViewport 里渲成一片近白色，
## 加法混合的爆炸压在白色上完全看不见，等于什么都验证不了。
## 这里换成一块起伏的深色地面（tools/fake_terrain.gd，接口和 TerraBrush 一致）——
## 既能看清光，又能验证贴地焦痕有没有真的顺着起伏铺下去。

## 输出路径可由命令行覆盖：godot --path . --script tools/shot_burst.gd -- res://tools/xxx.png
var _out := "res://tools/_shot_burst.png"
const SHOT_W: int = 900
const SHOT_H: int = 560
const COLS: int = 3
## 爆炸后第几秒截图。前密后疏：冲击在前 0.5s 内结束，余韵拖到 2.5s
const TIMES := [0.06, 0.20, 0.45, 0.90, 1.60, 2.40]
## 爆炸落点。挑在坡度最大的一处（假地形在 x=0、z≈2 处斜得最厉害），
## 焦痕要是没贴住地形，在这个位置一眼就能看出来。
const IMPACT_XZ := Vector2(0.0, 2.0)
const BLAST: float = 2.2      # 中级火球的爆炸半径

## 地面尺寸与细分。1 米一格，和真地形的采样密度一致
const GROUND_SIZE: float = 40.0
const GROUND_CELLS: int = 40

var _vp: SubViewport = null
var _terrain: Node = null
var _burst = null
var _frame: int = 0
var _t: float = 0.0
var _next: int = 0
var _shots: Array = []
var _impact: Vector3 = Vector3.ZERO
var _fired: bool = false


func _process(delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_build()
		return false

	# 先空转三帧让粒子进管线，再开始计时
	if _frame < 4:
		return false

	_t += delta
	if not _fired and _t > 0.15:
		_fired = true
		_fire()
	if _next < TIMES.size() and _t > 0.15 + float(TIMES[_next]):
		# 视口渲染目标的格式不一定和 montage 画布一致，先统一成 RGBA8 再拼
		var shot: Image = _vp.get_texture().get_image()
		shot.convert(Image.FORMAT_RGBA8)
		_shots.append(shot)
		shot.save_png(_out.get_basename() + "_%d.png" % _next)

		print("  截图 %.2fs" % TIMES[_next])
		_next += 1
	if _next >= TIMES.size():
		_save_montage()
		return true
	return false


func _build() -> void:
	var user: PackedStringArray = OS.get_cmdline_user_args()
	if user.size() > 0:
		_out = user[0]
	_vp = SubViewport.new()
	_vp.size = Vector2i(SHOT_W, SHOT_H)
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.035, 0.042, 0.062, 1.0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.30, 0.38, 0.58, 1.0)
	e.ambient_light_energy = 0.65
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.25
	e.glow_enabled = true
	e.glow_intensity = 0.7
	e.glow_bloom = 0.35
	e.glow_hdr_threshold = 0.6
	env.environment = e
	_vp.add_child(env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(0.7, 0.82, 1.0)
	sun.light_energy = 1.25
	sun.look_at_from_position(Vector3(6, 10, 4), Vector3.ZERO, Vector3.UP)
	_vp.add_child(sun)

	_terrain = load("res://tools/fake_terrain.gd").new()
	_vp.add_child(_terrain)
	_impact = Vector3(IMPACT_XZ.x, _terrain.height(IMPACT_XZ.x, IMPACT_XZ.y), IMPACT_XZ.y)
	_add_ground()

	var cam := Camera3D.new()
	cam.fov = 58.0
	_vp.add_child(cam)
	cam.look_at_from_position(_impact + Vector3(-4.6, 6.4, 9.4), _impact + Vector3(0.0, 0.8, 0.0), Vector3.UP)

	_burst = load("res://特效/预制体/火球爆炸.tscn").instantiate()
	_vp.add_child(_burst)
	# 贴片要靠地形知道地面高度（假地形有同名接口，和 TerraBrush 一致）
	_burst.set_terrain(_terrain)
	_burst.visible = false


## 起伏的深色地面：和贴片用的是同一个高度函数，网格要是没贴着走就一眼能看出来。
func _add_ground() -> void:
	var cols: int = GROUND_CELLS + 1
	var step: float = GROUND_SIZE / float(GROUND_CELLS)
	var half: float = GROUND_SIZE * 0.5
	var verts := PackedVector3Array()
	verts.resize(cols * cols)
	var norms := PackedVector3Array()
	norms.resize(cols * cols)
	var uvs := PackedVector2Array()
	uvs.resize(cols * cols)
	var idx := PackedInt32Array()
	idx.resize(GROUND_CELLS * GROUND_CELLS * 6)

	var vi: int = 0
	for j in range(cols):
		for i in range(cols):
			var x: float = -half + float(i) * step
			var z: float = -half + float(j) * step
			verts[vi] = Vector3(x, _terrain.height(x, z), z)
			norms[vi] = _terrain.normal_at(x, z)
			uvs[vi] = Vector2(float(i) / float(GROUND_CELLS), float(j) / float(GROUND_CELLS))
			vi += 1

	var ti: int = 0
	for j in range(GROUND_CELLS):
		for i in range(GROUND_CELLS):
			var a: int = j * cols + i
			var b: int = a + 1
			var c: int = a + cols
			var d: int = c + 1
			# 正面朝 +Y（'从正面看顺时针'），否则从上方看会被背面剔除，整片地面消失
			idx[ti] = a
			idx[ti + 1] = b
			idx[ti + 2] = c
			idx[ti + 3] = b
			idx[ti + 4] = d
			idx[ti + 5] = c
			ti += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mi := MeshInstance3D.new()
	mi.mesh = m
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.34, 0.32, 0.27)
	mat.roughness = 0.92
	mat.metallic = 0.0
	mi.material_override = mat
	_vp.add_child(mi)


func _fire() -> void:
	# 和游戏里一致：爆炸中心 = 火球中心 = 地面 + 球半径（约 0.3m），不是地面 + 爆炸半径
	_burst.play(_impact + Vector3(0.0, 0.30, 0.0), BLAST)
	print("  开火：位置 %s（地表 y=%.2f）" % [str(_impact), _impact.y])


func _save_montage() -> void:
	var rows: int = int(ceil(float(_shots.size()) / float(COLS)))
	var out := Image.create(SHOT_W * COLS, SHOT_H * rows, false, Image.FORMAT_RGBA8)
	for i in range(_shots.size()):
		var img: Image = _shots[i]
		out.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()),
			Vector2i((i % COLS) * SHOT_W, (i / COLS) * SHOT_H))
	var err := out.save_png(_out)
	if err != OK:
		push_error("存图失败 %d" % err)
		quit(1)
		return
	print("已存 %s  (%dx%d)" % [_out, out.get_width(), out.get_height()])
	quit(0)
