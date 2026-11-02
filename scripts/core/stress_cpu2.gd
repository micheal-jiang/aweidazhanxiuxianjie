extends Node3D
## CPU 分层压测：220 敌人（直线追击 AI + 均匀网格邻域分离 + 接触判定）
##            + 24 把飞剑（线段 vs 球）+ 96 伤害飘字
## 敌人不入物理，全自研；结果写入 res://stress_cpu_result.txt

@export var cpu_enemies: int = 220
@export var cpu_projectiles: int = 24
@export var cpu_texts: int = 96
@export var warmup_sec: float = 3.0
@export var measure_sec: float = 8.0
@export var chunk_size: float = 32.0
@export var chunk_capacity: int = 64
@export var spawn_radius: float = 40.0
@export var test_gpu_particles: bool = false

const SEP_RADIUS: float = 0.55
const HIT_RADIUS: float = 0.35
const ENEMY_SPEED: float = 4.5
const GRID_CELL: float = 4.0
const CONTACT_D2: float = 0.81
const SEP_STRENGTH: float = 5.0
const CHUNK_EXTENT: int = 3

var _n: int = 0
var _ex := PackedFloat32Array()
var _ey := PackedFloat32Array()
var _ez := PackedFloat32Array()
var _ebob := PackedFloat32Array()
var _eflash := PackedFloat32Array()
var _qx := PackedFloat32Array()
var _qy := PackedFloat32Array()
var _qz := PackedFloat32Array()
var _qvx := PackedFloat32Array()
var _qvy := PackedFloat32Array()
var _qvz := PackedFloat32Array()
var _tx := PackedFloat32Array()
var _ty := PackedFloat32Array()
var _tz := PackedFloat32Array()
var _tl := PackedFloat32Array()

var _grid: Dictionary = {}
var _nbr: Array = []
var _chunks: Dictionary = {}
var _text_mm: MultiMesh = null
var _target := Vector3.ZERO
var _ang: float = 0.0

var _phase: String = "warmup"
var _t: float = 0.0
var _pp: int = 0
var _prc: int = 0
var _hb: float = 0.0
var _done: bool = false
var _s_ai := Array([], TYPE_FLOAT, "", null)
var _s_sep := Array([], TYPE_FLOAT, "", null)
var _s_proj := Array([], TYPE_FLOAT, "", null)
var _s_text := Array([], TYPE_FLOAT, "", null)
var _s_render := Array([], TYPE_FLOAT, "", null)
var _s_total := Array([], TYPE_FLOAT, "", null)
var _s_fps := Array([], TYPE_FLOAT, "", null)


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_build_world()
	_n = cpu_enemies
	_alloc()
	_build_chunks()
	if test_gpu_particles:
		_build_particles()
	set_process(true)
	set_physics_process(true)
	print("[STRESS] ready n=%d proj=%d texts=%d" % [_n, cpu_projectiles, cpu_texts])


func _build_world() -> void:
	var cam := Camera3D.new()
	cam.fov = 75.0
	cam.position = Vector3(0.0, 26.0, 52.0)
	add_child(cam)
	cam.look_at(Vector3.ZERO, Vector3.UP)
	cam.current = true
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(140.0, 140.0)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.14, 0.13, 0.16, 1.0)
	ground.material_override = gm
	add_child(ground)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, 30.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)


func _make_mesh() -> Mesh:
	var m := SphereMesh.new()
	m.radius = 0.42
	m.height = 1.05
	m.radial_segments = 14
	m.rings = 10
	return m


func _make_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode cull_back;\nuniform vec3 u_color : source_color = vec3(0.42, 0.85, 1.0);\nuniform float u_emission : hint_range(0.0, 8.0) = 1.6;\nvarying float v_flash;\nvoid vertex() {\n\tv_flash = clamp(INSTANCE_CUSTOM.x, 0.0, 1.0);\n}\nvoid fragment() {\n\tvec3 c = mix(u_color, vec3(1.0), v_flash);\n\tALBEDO = c;\n\tEMISSION = c * u_emission * (1.0 + v_flash * 4.0);\n}\n"
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat


func _alloc() -> void:
	_ex.resize(_n); _ey.resize(_n); _ez.resize(_n)
	_ebob.resize(_n); _eflash.resize(_n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in range(_n):
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * spawn_radius
		_ex[i] = cos(a) * r
		_ey[i] = 0.55
		_ez[i] = sin(a) * r
		_ebob[i] = rng.randf() * TAU
		_eflash[i] = 0.0
	_qx.resize(cpu_projectiles); _qy.resize(cpu_projectiles); _qz.resize(cpu_projectiles)
	_qvx.resize(cpu_projectiles); _qvy.resize(cpu_projectiles); _qvz.resize(cpu_projectiles)
	for i in range(cpu_projectiles):
		var a := float(i) / float(cpu_projectiles) * TAU
		_qx[i] = 0.0; _qy[i] = 1.0; _qz[i] = 0.0
		_qvx[i] = cos(a) * 18.0; _qvy[i] = 0.0; _qvz[i] = sin(a) * 18.0
	_tx.resize(cpu_texts); _ty.resize(cpu_texts); _tz.resize(cpu_texts); _tl.resize(cpu_texts)
	for i in range(cpu_texts):
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * spawn_radius
		_tx[i] = cos(a) * r
		_ty[i] = 1.2
		_tz[i] = sin(a) * r
		_tl[i] = rng.randf() * 0.8
	_text_mm = MultiMesh.new()
	_text_mm.transform_format = MultiMesh.TRANSFORM_3D
	_text_mm.use_colors = true
	_text_mm.mesh = QuadMesh.new()
	_text_mm.instance_count = cpu_texts
	var tmi := MultiMeshInstance3D.new()
	tmi.multimesh = _text_mm
	tmi.material_override = _make_material()
	tmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(tmi)


func _build_chunks() -> void:
	var mesh := _make_mesh()
	var mat := _make_material()
	for cx in range(-CHUNK_EXTENT, CHUNK_EXTENT + 1):
		for cz in range(-CHUNK_EXTENT, CHUNK_EXTENT + 1):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = mesh
			mm.instance_count = chunk_capacity
			mm.visible_instance_count = 0
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visible = false
			add_child(mi)
			_chunks[Vector2i(cx, cz)] = {"mm": mm, "node": mi, "used": 0}


func _build_particles() -> void:
	var p := GPUParticles3D.new()
	p.name = "GpuParticlesProbe"
	p.amount = 64
	p.lifetime = 1.0
	p.position = Vector3(0.0, 2.0, 0.0)
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0.0, -1.0, 0.0)
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 5.0
	p.process_material = pm
	var qm := QuadMesh.new()
	qm.size = Vector2(0.15, 0.15)
	p.draw_pass_1 = qm
	add_child(p)
	p.emitting = true


func _physics_process(delta: float) -> void:
	pass
	_pp += 1
	if _pp % 30 == 1:
		var hf := FileAccess.open("res://hb.txt", FileAccess.WRITE)
		if hf:
			hf.store_string("phys=%d proc=%d\n" % [_pp, _prc])
			hf.close()
	var t0 := Time.get_ticks_usec()
	_ang += delta * 0.35
	_target = Vector3(cos(_ang) * 12.0, 0.0, sin(_ang) * 12.0)
	var contacts := 0
	for i in range(_n):
		var dx := _target.x - _ex[i]
		var dz := _target.z - _ez[i]
		var d := sqrt(dx * dx + dz * dz)
		if d > 0.001:
			_ex[i] += (dx / d) * ENEMY_SPEED * delta
			_ez[i] += (dz / d) * ENEMY_SPEED * delta
		_ebob[i] += delta * 6.0
		_ey[i] = 0.55 + sin(_ebob[i]) * 0.05
		var cdx := _ex[i] - _target.x
		var cdz := _ez[i] - _target.z
		if cdx * cdx + cdz * cdz < CONTACT_D2:
			contacts += 1
	var t1 := Time.get_ticks_usec()

	_grid.clear()
	for i in range(_n):
		var k := Vector2i(int(floor(_ex[i] / GRID_CELL)), int(floor(_ez[i] / GRID_CELL)))
		if not _grid.has(k):
			_grid[k] = []
		var arr: Array = _grid[k]
		arr.append(i)
	var sr := SEP_RADIUS * 2.0
	for i in range(_n):
		var cx := int(floor(_ex[i] / GRID_CELL))
		var cz := int(floor(_ez[i] / GRID_CELL))
		var b0 := -1
		var b1 := -1
		var b2 := -1
		var d0 := 1e9
		var d1 := 1e9
		var d2 := 1e9
		for ox in range(-1, 2):
			for oz in range(-1, 2):
				var ck := Vector2i(cx + ox, cz + oz)
				if not _grid.has(ck):
					continue
				var arr2: Array = _grid[ck]
				for j in arr2:
					if j == i:
						continue
					var dx := _ex[i] - _ex[j]
					var dz := _ez[i] - _ez[j]
					var dd := dx * dx + dz * dz
					if dd > sr * sr or dd < 1e-8:
						continue
					if dd < d0:
						d2 = d1; b2 = b1; d1 = d0; b1 = b0; d0 = dd; b0 = j
					elif dd < d1:
						d2 = d1; b2 = b1; d1 = dd; b1 = j
					elif dd < d2:
						d2 = dd; b2 = j
		var push_x := 0.0
		var push_z := 0.0
		for b in [b0, b1, b2]:
			if b < 0:
				continue
			var dx := _ex[i] - _ex[b]
			var dz := _ez[i] - _ez[b]
			var d := sqrt(dx * dx + dz * dz)
			if d < 1e-5:
				continue
			var w := minf((sr - d) * 0.5 * 0.35, 0.25)
			push_x += (dx / d) * w
			push_z += (dz / d) * w
		_ex[i] += push_x * SEP_STRENGTH * delta
		_ez[i] += push_z * SEP_STRENGTH * delta
	var t2 := Time.get_ticks_usec()

	var hits := 0
	var r2 := HIT_RADIUS * HIT_RADIUS
	for p in range(cpu_projectiles):
		var ax := _qx[p]
		var ay := _qy[p]
		var az := _qz[p]
		var bx := ax + _qvx[p] * delta
		var by := ay + _qvy[p] * delta
		var bz := az + _qvz[p] * delta
		_qx[p] = bx; _qy[p] = by; _qz[p] = bz
		if bx * bx + bz * bz > 1600.0:
			_qx[p] = 0.0; _qy[p] = 1.0; _qz[p] = 0.0
		var abx := bx - ax
		var aby := by - ay
		var abz := bz - az
		var ab2 := abx * abx + aby * aby + abz * abz
		for i in range(_n):
			var tt := 0.0
			if ab2 > 1e-9:
				tt = ((_ex[i] - ax) * abx + (_ey[i] - ay) * aby + (_ez[i] - az) * abz) / ab2
				tt = clampf(tt, 0.0, 1.0)
			var qx2 := ax + abx * tt - _ex[i]
			var qy2 := ay + aby * tt - _ey[i]
			var qz2 := az + abz * tt - _ez[i]
			if qx2 * qx2 + qy2 * qy2 + qz2 * qz2 <= r2:
				hits += 1
	var t3 := Time.get_ticks_usec()

	for i in range(cpu_texts):
		_tl[i] -= delta
		_ty[i] += delta * 0.8
		if _tl[i] <= 0.0:
			_tl[i] = 0.8
			_ty[i] = 1.2
		_text_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(_tx[i], _ty[i], _tz[i])))
	var t4 := Time.get_ticks_usec()

	for k in _chunks:
		_chunks[k]["used"] = 0
	for i in range(_n):
		var key := Vector2i(int(floor(_ex[i] / chunk_size)), int(floor(_ez[i] / chunk_size)))
		if not _chunks.has(key):
			continue
		var ch: Dictionary = _chunks[key]
		var used: int = ch["used"]
		if used >= chunk_capacity:
			continue
		var mm: MultiMesh = ch["mm"]
		mm.set_instance_transform(used, Transform3D(Basis.IDENTITY, Vector3(_ex[i], _ey[i], _ez[i])))
		mm.set_instance_custom_data(used, Color(_eflash[i], _ebob[i], 0.0, 0.0))
		ch["used"] = used + 1
	for k in _chunks:
		var nn: int = _chunks[k]["used"]
		_chunks[k]["mm"].visible_instance_count = nn
		_chunks[k]["node"].visible = (nn > 0)
	var t5 := Time.get_ticks_usec()

	if _phase == "measure":
		_push(_s_ai, float(t1 - t0) / 1000.0)
		_push(_s_sep, float(t2 - t1) / 1000.0)
		_push(_s_proj, float(t3 - t2) / 1000.0)
		_push(_s_text, float(t4 - t3) / 1000.0)
		_push(_s_render, float(t5 - t4) / 1000.0)
		_push(_s_total, float(t5 - t0) / 1000.0)


func _push(a: Array, v: float) -> void:
	if a.size() >= 600:
		a.remove_at(0)
	a.append(v)


func _process(delta: float) -> void:
	_t += delta
	_prc += 1
	_hb += delta
	if _hb >= 1.0:
		_hb = 0.0
		print("[STRESS] hb phase=%s t=%.1f n=%d" % [_phase, _t, _s_total.size()])
	if _phase == "warmup":
		if _t >= warmup_sec:
			_phase = "measure"
			_t = 0.0
		for a in [_s_ai, _s_sep, _s_proj, _s_text, _s_render, _s_total, _s_fps]:
			a.clear()
		return
	if delta > 0.0:
		_push(_s_fps, 1.0 / delta)
	if _t >= measure_sec and not _done:
		_done = true
		_report()


func _stat(a: Array) -> String:
	if a.is_empty():
		return "n/a"
	var c := a.duplicate()
	c.sort()
	var sum := 0.0
	for v in c:
		sum += v
	var avg := sum / float(c.size())
	var idx := mini(c.size() - 1, int(float(c.size()) * 0.99))
	return "avg=%.3f p99=%.3f" % [avg, c[idx]]


func _report() -> void:
	var draws := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var line := "n=%d proj=%d texts=%d draws=%d | AI[%s] SEP[%s] PROJ[%s] TEXT[%s] RENDER[%s] TOTAL[%s] FPS[%s]" % [
		_n, cpu_projectiles, cpu_texts, draws,
		_stat(_s_ai), _stat(_s_sep), _stat(_s_proj), _stat(_s_text), _stat(_s_render), _stat(_s_total), _stat(_s_fps)
	]
	print("[STRESS] " + line)
	var f := FileAccess.open("res://stress_cpu_result.txt", FileAccess.WRITE)
	if f:
		f.store_string(line + "\n")
		f.close()
	get_tree().quit()
