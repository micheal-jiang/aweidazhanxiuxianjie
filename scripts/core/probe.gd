extends Node3D
## 最小探针：验证 _process / _physics_process 是否被调用，以及 print 是否可达

var _t: float = 0.0
var _hb: float = 0.0
var _pp: int = 0
var _pr: int = 0


func _ready() -> void:
	set_process(true)
	set_physics_process(true)
	print("[PROBE] ready")


func _process(delta: float) -> void:
	_pr += 1
	_t += delta
	_hb += delta
	if _hb >= 1.0:
		_hb = 0.0
		print("[PROBE] proc t=%.2f proc=%d phys=%d" % [_t, _pr, _pp])
	if _t >= 5.0:
		set_process(false)
		set_physics_process(false)
		var f := FileAccess.open("res://probe_result.txt", FileAccess.WRITE)
		if f:
			f.store_string("process_calls=%d physics_calls=%d\n" % [_pr, _pp])
			f.close()
		print("[PROBE] done")
		get_tree().quit()


func _physics_process(delta: float) -> void:
	_pp += 1
