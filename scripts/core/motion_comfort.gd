extends Node
## 防眩晕总开关（自动加载单例 MotionComfort）
## 所有相机效果统一读这里的强度系数，禁止在各处散写 if-else

signal changed

const PRESET_FOVS: Array[float] = [70.0, 75.0, 82.0, 88.0]
const DEFAULT_FOV: float = 75.0
const FOV_HARD_CAP: float = 88.0
const FOV_MAX_RATE: float = 25.0

var reduced: bool = false
var base_fov: float = DEFAULT_FOV
var dynamic_fov_enabled: bool = true
var shake_scale: float = 1.0
var bob_scale: float = 0.0
var roll_enabled: bool = false
var hitstop_scale: float = 1.0
var flash_scale: float = 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func set_reduced(v: bool) -> void:
	reduced = v
	if reduced:
		base_fov = DEFAULT_FOV
		dynamic_fov_enabled = false
		shake_scale = 0.0
		bob_scale = 0.0
		hitstop_scale = 0.0
		flash_scale = 0.0
		roll_enabled = false
	else:
		dynamic_fov_enabled = true
		shake_scale = 1.0
		bob_scale = 0.0
		hitstop_scale = 1.0
		flash_scale = 1.0
		roll_enabled = false
	changed.emit()


func set_shake_scale(v: float) -> void:
	shake_scale = 0.0 if reduced else clampf(v, 0.0, 1.5)
	changed.emit()


func set_bob_scale(v: float) -> void:
	bob_scale = 0.0 if reduced else clampf(v, 0.0, 1.0)
	changed.emit()


func clamp_fov(v: float) -> float:
	return minf(v, FOV_HARD_CAP)
