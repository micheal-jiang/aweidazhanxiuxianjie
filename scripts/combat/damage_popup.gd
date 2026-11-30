extends CanvasLayer
## 伤害飘字：命中时在敌人头顶弹出数字。
##
## 【为什么用 2D Label + unproject_position，而不是 Label3D】
## 2D 方案的字号就是屏幕像素，多远都同样显眼，也不吃 glow / tonemap 后处理
## （Label3D 走 3D 管线，自发光参数调起来要反复试，而且远处会缩成一小点）。
##
## 【为什么不挂在敌人节点下】
## 敌人是 SoA（PackedFloat32Array），不是节点，没有可以挂的父节点。
## 所以飘字自己记世界坐标，每帧 unproject 到屏幕。
##
## 【池化】固定 POOL 个 Label 反复复用。池满时抢占剩余寿命最短的那个，
## 而不是新建 —— 密集命中时新建 Label 会在同帧生成上百个节点。

const POOL: int = 64
const LIFE: float = 0.70
const RISE: float = 1.5              # 世界空间上升速度 m/s
const POP_HEIGHT: float = 0.95       # 从敌人身体中心再往上抬到头顶
const FONT_SIZE: int = 38
const FONT_SIZE_CRIT: int = 56
const BOX_W: float = 220.0
const BOX_H: float = 72.0

const COLOR_NORMAL: Color = Color(1.0, 0.96, 0.86, 1.0)
const COLOR_CRIT: Color = Color(1.0, 0.70, 0.16, 1.0)
## 击杀：比暴击更亮，让"这一下打死了"在一堆数字里跳出来
const COLOR_KILL: Color = Color(1.0, 0.28, 0.20, 1.0)

var _cam: Camera3D = null
var _labels: Array[Label] = []
var _pos: Array[Vector3] = []
var _life: Array[float] = []


func setup(cam: Camera3D) -> void:
	if cam == null:
		push_error("[DamagePopup] setup() 必须传相机")
		return
	_cam = cam
	_build()


func _build() -> void:
	for i in range(POOL):
		var l := Label.new()
		l.visible = false
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size = Vector2(BOX_W, BOX_H)
		l.add_theme_font_size_override("font_size", FONT_SIZE)
		l.add_theme_constant_override("outline_size", 9)
		l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
		add_child(l)
		_labels.append(l)
		_pos.append(Vector3.ZERO)
		_life.append(0.0)


## 在世界坐标 pos 处弹一个数字。crit / killed 只影响字号和颜色，不影响数值。
func show_damage(pos: Vector3, amount: float, crit: bool, killed: bool = false) -> void:
	if _cam == null:
		return
	var idx: int = _pick()
	var l: Label = _labels[idx]
	l.text = str(int(round(amount)))
	l.add_theme_font_size_override("font_size", FONT_SIZE_CRIT if crit else FONT_SIZE)
	l.add_theme_color_override("font_color", COLOR_KILL if killed else (COLOR_CRIT if crit else COLOR_NORMAL))
	l.modulate.a = 1.0
	l.visible = true
	# 水平随机散开：AoE 一次打中一片时，数字完全重合会叠成一根看不见的柱子
	var jitter := Vector3(randf_range(-0.35, 0.35), POP_HEIGHT, randf_range(-0.35, 0.35))
	_pos[idx] = pos + jitter
	_life[idx] = LIFE
	l.position = _cam.unproject_position(_pos[idx]) - Vector2(BOX_W, BOX_H) * 0.5


func _process(delta: float) -> void:
	if _cam == null:
		return
	for i in range(POOL):
		var life: float = _life[i]
		if life <= 0.0:
			continue
		life -= delta
		if life <= 0.0:
			_life[i] = 0.0
			_labels[i].visible = false
			continue
		_life[i] = life
		var p: Vector3 = _pos[i]
		p.y += RISE * delta
		_pos[i] = p
		var l: Label = _labels[i]
		l.position = _cam.unproject_position(p) - Vector2(BOX_W, BOX_H) * 0.5
		# 前 55% 保持不透明，后 45% 线性淡出
		l.modulate.a = minf(1.0, life / (LIFE * 0.45))


## 取一个空槽；没有空槽就抢占剩余寿命最短的（最接近消失的那个，视觉损失最小）
func _pick() -> int:
	var worst: int = 0
	var worst_life: float = 1e9
	for i in range(POOL):
		var life: float = _life[i]
		if life <= 0.0:
			return i
		if life < worst_life:
			worst_life = life
			worst = i
	return worst
