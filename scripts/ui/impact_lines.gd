extends CanvasLayer
class_name ImpactLines
## 漫画式集中线 / 冲击帧。屏幕上"唰"一下的那层。
##
## 只在一件事上触发：**精英或 Boss 被打死**。
## 不给普通击杀、也不给暴击 —— 一秒十几次的闪白会让人看不清战场，
## 而且会把这个效果本身贬值。
##
## 用 canvas_item shader 画，不占 CPU；intensity 为 0 时它是空层。

const SHADER := preload("res://风格化处理/集中线.gdshader")
## 淡出时长（秒）。手绘集中线是一闪而过，拖长了就变成"屏幕脏了"。
const FADE: float = 0.32

var _rect: ColorRect = null
var _mat: ShaderMaterial = null
var _t: float = 0.0
var _dur: float = FADE
var _peak: float = 0.0


func _ready() -> void:
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS

	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("intensity", 0.0)
	_rect.material = _mat
	add_child(_rect)
	set_process(false)


## strength 0~1，duration 省略时用默认 FADE
func flash(strength: float = 1.0, duration: float = FADE) -> void:
	_peak = clampf(strength, 0.0, 1.0)
	_dur = maxf(duration, 0.05)
	_t = _dur
	_mat.set_shader_parameter("intensity", _peak)
	set_process(true)


func _process(delta: float) -> void:
	if _t <= 0.0:
		set_process(false)
		return
	_t -= delta
	# 除的是**本次**的时长，不是常量 FADE —— 否则传 0.36 时 k 会从 1.125 起跳，
	# 开头那一下比 peak 还亮。
	var k: float = clampf(_t / _dur, 0.0, 1.0)
	# 平方淡出：开头一下很亮，收得干脆
	_mat.set_shader_parameter("intensity", _peak * k * k)
	if _t <= 0.0:
		_mat.set_shader_parameter("intensity", 0.0)
