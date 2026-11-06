extends SceneTree
## 性能归因 v3：用引擎自带 viewport 渲染耗时（GPU ms / CPU ms）逐项隔离测量。
## 相比 FPS 均值法，GPU ms 噪声小，且能区分 GPU 瓶颈与 CPU 瓶颈。
##
## 必须带渲染跑（--headless 测不到 GPU 开销，且植被不生成）
##   Godot_v4.7.1-stable_win64.exe --path . --script tools/perf_breakdown.gd

const ENEMY_N: int = 200
const WARMUP: float = 2.5
const SETTLE: float = 1.2
const WINDOW: float = 4.0

var _scene: Node = null
var _tb: Node = null
var _terrain_mesh: Node = null
var _foliages: Array = []
var _sun: Node = null
var _mgr: Node = null
var _env_obj: Environment = null

var _t: float = 0.0
var _step_t: float = 0.0
var _sub: int = 0
var _idx: int = -1
var _acc: float = 0.0      # 墙钟累计
var _frames: int = 0
var _gpu: float = 0.0      # GPU 渲染耗时累计
var _cpu: float = 0.0      # 渲染 CPU 耗时累计
var _proc: float = 0.0     # 脚本 process 耗时累计
var _dc: int = 0
var _prim: int = 0
var _ready_wait: float = 0.0
var _done: bool = false

var _steps: Array = []
var _results: Array = []

func _find_child_class(n: Node, cls: String) -> Node:
	for c in n.get_children():
		if c.get_class() == cls:
			return c
		var r: Node = _find_child_class(c, cls)
		if r != null:
			return r
	return null

func _collect_foliages(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c.get_class() == "Foliage":
			out.append(c)
		else:
			_collect_foliages(c, out)

func _foliage_chunk_count(f: Node) -> int:
	# ⚠️ 植被层级是 Foliage > Node3D > MultiMeshInstance3D，必须递归数
	var k: int = 0
	for c in f.get_children():
		if c is MultiMeshInstance3D:
			k += 1
		else:
			k += _foliage_chunk_count(c)
	return k

func _all_on() -> void:
	_tb.visible = true
	_terrain_mesh.visible = true
	for f in _foliages:
		f.visible = true
	_sun.shadow_enabled = true
	_env_obj.ssao_enabled = true
	_env_obj.ssil_enabled = true
	_env_obj.glow_enabled = true
	_mgr.visible = true
	_mgr.set_physics_process(true)

func _build_steps() -> void:
	_steps = [
		{"name": "基线 A（全开）", "apply": func() -> void: pass},
		{"name": "关全部植被", "apply": func() -> void:
			for f in _foliages:
				f.visible = false},
		{"name": "只关植被#0", "apply": func() -> void: _foliages[0].visible = false},
		{"name": "只关植被#1", "apply": func() -> void: _foliages[1].visible = false},
		{"name": "只关植被#2", "apply": func() -> void: _foliages[2].visible = false},
		{"name": "只关植被#3", "apply": func() -> void: _foliages[3].visible = false},
		{"name": "只关地形网格", "apply": func() -> void: _terrain_mesh.visible = false},
		{"name": "关方向光阴影", "apply": func() -> void: _sun.shadow_enabled = false},
		{"name": "关 SSAO+SSIL", "apply": func() -> void:
			_env_obj.ssao_enabled = false
			_env_obj.ssil_enabled = false},
		{"name": "关 Glow", "apply": func() -> void: _env_obj.glow_enabled = false},
		{"name": "隐藏敌人", "apply": func() -> void: _mgr.visible = false},
		{"name": "敌人停 AI", "apply": func() -> void: _mgr.set_physics_process(false)},
		{"name": "基线 B（漂移校准）", "apply": func() -> void: pass},
	]

func _acc_mm(n: Node, st: Array) -> void:
	# st = [分块数, instance_count 合计, visible_instance_count 合计]
	for c in n.get_children():
		if c is MultiMeshInstance3D:
			var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
			if mm != null:
				st[0] += 1
				st[1] += mm.instance_count
				var v: int = mm.visible_instance_count
				st[2] += mm.instance_count if v < 0 else v
		else:
			_acc_mm(c, st)

func _dump_foliage_stats() -> void:
	print("\n===== 植被实例统计 =====")
	var gt: int = 0
	var gv: int = 0
	var gc: int = 0
	for i in range(_foliages.size()):
		var st: Array = [0, 0, 0]
		_acc_mm(_foliages[i], st)
		gc += st[0]
		gt += st[1]
		gv += st[2]
		print("  植被#%d  分块=%3d  容量=%6d  实际可见=%6d" % [i, st[0], st[1], st[2]])
	print("  合计     分块=%3d  容量=%6d  实际可见=%6d" % [gc, gt, gv])

	var zones = _tb.terrainZones
	var imgs: Array = zones.zones[0].foliagesImage
	print("\n===== 密度图（R>0 的像素 = 允许生长的位置数）=====")
	for i in range(imgs.size()):
		var img: Image = imgs[i]
		var hit: int = 0
		for y in range(img.get_height()):
			for x in range(img.get_width()):
				if img.get_pixel(x, y).r > 0.0:
					hit += 1
		print("  #%d  %dx%d  format=%d  非零像素=%d" % [i, img.get_width(), img.get_height(), img.get_format(), hit])

func _begin_step() -> void:
	_idx += 1
	if _idx >= _steps.size():
		_report()
		_done = true
		return
	_all_on()
	(_steps[_idx]["apply"] as Callable).call()
	_step_t = 0.0
	_acc = 0.0
	_frames = 0
	_gpu = 0.0
	_cpu = 0.0
	_proc = 0.0
	_dc = 0
	_prim = 0
	_sub = 0

func _process(delta: float) -> bool:
	if _done:
		return true

	if _scene == null:
		_scene = load("res://scenes/levels/arena.tscn").instantiate()
		root.add_child(_scene)
		_tb = _scene.get_node("TerraBrush")
		_sun = _scene.get_node("Sun")
		_mgr = _scene.get_node("EnemyManager")
		_env_obj = (_scene.get_node("WorldEnvironment") as WorldEnvironment).environment
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
		_build_steps()
		_scene.get_node("SpawnDirector").set_physics_process(false)
		_mgr.move_speed = 0.0
		_mgr.contact_damage = 0.0
		var rng := RandomNumberGenerator.new()
		rng.seed = 4242
		var o: Vector3 = (_scene.get_node("Player") as Node3D).global_position
		for i in range(ENEMY_N):
			var a: float = TAU * float(i) / float(ENEMY_N)
			var r: float = 9.0 + rng.randf() * 22.0
			_mgr.spawn(Vector3(o.x + cos(a) * r, 0.0, o.z + sin(a) * r), 99999.0)
		_t = 0.0
		return false

	# 等植被分块真正生成完（异步，按相机距离逐块出）
	_ready_wait += delta
	if _foliages.is_empty():
		_collect_foliages(_tb, _foliages)
	if _foliages.size() > 0 and _foliage_chunk_count(_foliages[0]) == 0:
		if _ready_wait < 15.0:
			return false
	_terrain_mesh = _find_child_class(_tb, "Terrain")

	_t += delta
	if _t < WARMUP:
		return false
	if _idx < 0:
		_dump_foliage_stats()
		print("\n===== 逐项隔离测量（渲染耗时，ms/帧）=====")
		_begin_step()
		return false

	_step_t += delta
	if _sub == 0:
		if _step_t >= SETTLE:
			_sub = 1
			_step_t = 0.0
			_acc = 0.0
			_frames = 0
			_gpu = 0.0
			_cpu = 0.0
			_proc = 0.0
			_dc = 0
			_prim = 0
		return false

	_acc += delta
	_frames += 1
	_gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	_cpu += RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid())
	_proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	_dc += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_prim += int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))

	if _step_t >= WINDOW:
		var n: float = maxf(float(_frames), 1.0)
		_results.append({
			"name": _steps[_idx]["name"],
			"fps": n / maxf(_acc, 0.0001),
			"gpu": _gpu / n,
			"cpu": _cpu / n,
			"proc": _proc / n,
			"dc": float(_dc) / n,
			"prim": float(_prim) / n,
		})
		var r: Dictionary = _results[-1]
		print("  %-18s %6.1f FPS | GPU %6.2f ms | 渲染CPU %6.2f ms | 脚本 %5.2f ms | DC %6.0f | 图元 %8.0f" % [
			r["name"], r["fps"], r["gpu"], r["cpu"], r["proc"], r["dc"], r["prim"]])
		_begin_step()
	return false

func _report() -> void:
	var base: Dictionary = _results[0]
	print("\n===== 归因（相对基线 A 省下的 GPU 时间）=====")
	print("  基线 GPU %.2f ms / 渲染CPU %.2f ms / 脚本 %.2f ms" % [base["gpu"], base["cpu"], base["proc"]])
	for i in range(1, _results.size()):
		var r: Dictionary = _results[i]
		print("  %-18s GPU %+7.2f ms | 渲染CPU %+6.2f ms | 脚本 %+5.2f ms | DC %+6.0f" % [
			r["name"], base["gpu"] - r["gpu"], base["cpu"] - r["cpu"],
			base["proc"] - r["proc"], base["dc"] - r["dc"]])
	print("\n敌人数量 = %d" % _mgr.alive_count())
