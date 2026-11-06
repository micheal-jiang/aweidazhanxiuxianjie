extends Node3D
## CPU 侧压测：180 个敌人跑完整 AI（直线追击 + 均匀网格分离）+ MultiMesh 渲染
## 结果写入 res://stress_cpu_result.txt 并打印 [STRESS_CPU] 行
##
## ⚠️ 本脚本不创建任何节点。
## 场景内容（Camera3D / Ground / Sun / Target / EnemyManager）都在
## res://scenes/levels/stress_cpu.tscn 里，编辑器里能直接看到和改参数。
## 这里只负责：注入 Target -> 生成敌人 -> 采样统计 -> 输出报告。

const N: int = 180
const WARMUP: float = 3.0
const MEASURE: float = 8.0

@onready var _mgr: Node3D = $EnemyManager
@onready var _target: Node3D = $Target
@onready var _terrain: Node = $TerraBrush

var _samples: Array[float] = []
var _phase: String = "warmup"
var _t: float = 0.0
var _done: bool = false
var _hb: float = 0.0


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_mgr.set_player(_target)
	_mgr.set_terrain(_terrain)
	_spawn_all()
	_t = 0.0
	print("[STRESS_CPU] ready n=%d" % N)


func _spawn_all() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	for i in range(N):
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 40.0
		_mgr.spawn(Vector3(cos(a) * r, 0.55, sin(a) * r), 20.0)
	print("[STRESS_CPU] spawned=%d" % _mgr.alive_count())


func _process(delta: float) -> void:
	_t += delta
	_hb += delta
	if _hb >= 1.0:
		_hb = 0.0
		print("[STRESS_CPU] hb phase=%s t=%.2f samples=%d" % [_phase, _t, _samples.size()])
	if _phase == "warmup":
		if _t >= WARMUP:
			_phase = "measure"
			_t = 0.0
			_samples.clear()
		return
	if delta > 0.0:
		_samples.append(1.0 / delta)
	if _t >= MEASURE and not _done:
		_done = true
		_report()


func _report() -> void:
	_samples.sort()
	var n := _samples.size()
	var sum := 0.0
	for s in _samples:
		sum += s
	var avg := sum / float(maxi(n, 1))
	var p1 := _samples[int(float(n) * 0.01)]
	var lowest := _samples[0]
	var draws := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var line := "n=%d avg=%.1f p1low=%.1f min=%.1f samples=%d draws=%d" % [N, avg, p1, lowest, n, draws]
	print("[STRESS_CPU] " + line)
	var f := FileAccess.open("res://stress_cpu_result.txt", FileAccess.WRITE)
	if f:
		f.store_string(line + "\n")
		f.close()
	get_tree().quit()
