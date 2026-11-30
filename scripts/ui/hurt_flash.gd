extends CanvasLayer
class_name HurtFlash
## 受伤红边。挨打时屏幕四周压一圈红，越疼越重，0.5 秒收掉。
##
## 这一层解决的是"我不知道自己掉血了"：HUD 的血条在左下角，
## 打起来根本不会去看。红边是视野范围内的反馈，不用移开视线。
##
## 只读事件，不改任何状态。

const SHADER := preload("res://风格化处理/受伤红边.gdshader")
const FADE: float = 0.5
## 伤害占最大生命的比例乘这个系数再截断 —— 小怪挠一下也要看得见
const GAIN: float = 3.0

var _rect: ColorRect = null
var _mat: ShaderMaterial = null
var _t: float = 0.0
var _peak: float = 0.0


func _ready() -> void:
	layer = 7
	process_mode = Node.PROCESS_MODE_ALWAYS

	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("amount", 0.0)
	_rect.material = _mat
	add_child(_rect)
	set_process(false)


## 由 arena 接到 CombatEvents.player_hurt 上。
## dmg 是扣完护甲后的伤害，max_hp 用来归一化。
func on_hurt(dmg: float, max_hp: float) -> void:
	if dmg <= 0.0 or max_hp <= 0.0:
		return
	_peak = clampf(dmg / max_hp * GAIN, 0.22, 1.0)
	_t = FADE
	_mat.set_shader_parameter("amount", _peak)
	set_process(true)


func _process(delta: float) -> void:
	if _t <= 0.0:
		set_process(false)
		return
	_t -= delta
	var k: float = clampf(_t / FADE, 0.0, 1.0)
	_mat.set_shader_parameter("amount", _peak * k)
	if _t <= 0.0:
		_mat.set_shader_parameter("amount", 0.0)
