extends Decal
## 贴地贴花：把一张图"印"到地面上的某一层痕迹（爆炸焦痕 / 冲击环 / 剑气犁地）。
##
## 【为什么是 Decal，而不是自己写投影着色器】
## 唯一理由：**Decal 有 cull_mask**，可以指定"只投到地形那一层"。
## 站在贴花里的敌人不会被染色 —— 这是引擎级的隔离，不用再靠法线、离地高度
## 去猜"这个像素到底是不是地面"（那条路在上面一版里改了三轮还在漏）。
##
## 【代价】
## Decal 是固定渲染管线，挂不了自定义着色器。硬边阈值 / 三段色阶 / 描边
## 全都做不了。层次只能靠两样东西：
##   · 贴图 alpha 的分级（0.55 / 0.75 / 1.0），它同时是形状和混合权重
##   · modulate 给颜色，可以超过 1，交给 Glow 发光
##
## 【尺寸】
## Decal 默认沿自己的 -Y 往下投，AABB 就是 size。
## 节点的世界位置 = AABB 中心，所以 y 要给"地面高度 + 一点"，让 AABB 上下都罩住地形。

## AABB 的竖直厚度（米）。地形在贴花半径内的起伏远小于这个数。
const BOX_HEIGHT: float = 4.0

## 存活时间（秒）
@export var life: float = 1.0
## 起始 / 结束不透明度。modulate.a 控制混合强度，是唯一的淡出通道。
@export var alpha_start: float = 1.0
@export var alpha_end: float = 0.0
## 声明式缩放：从 scale_start 长到 scale_end（叠在爆炸半径之上）
@export var scale_start: float = 1.0
@export var scale_end: float = 1.0
## 从寿命的哪个比例开始淡出。0.3 表示前 30% 保持全亮，之后线性淡到 alpha_end。
@export_range(0.0, 1.0, 0.01) var hold: float = 0.0
## scale = 1 且爆炸半径为 1 时的边长（米）
@export var base_size: float = 1.0

var _t: float = 0.0
## 场景里配的那个 modulate —— 它是纯颜色（含 HDR 亮度和发光色），alpha 由本脚本接管。
var _tint: Color = Color.WHITE
var _base: float = 1.0


func _ready() -> void:
	if not top_level:
		# Decal 会跟着父节点的爆炸半径一起缩放，AABB 变成一坨，投出来的范围全错
		push_error("[贴花] %s 的 top_level 是关的，AABB 会被爆炸半径拉歪" % name)
	_tint = modulate
	visible = false
	set_process(false)


## center 是**地面点**的世界坐标（不是弹体命中点 —— 那个在敌人头部，差一米多），
## base 是爆炸半径。两者都由 爆发特效.play() 算好传进来。
func play(center: Vector3, base: float) -> void:
	_t = 0.0
	_base = maxf(base, 0.01)
	global_position = center
	_apply(0.0)
	visible = true
	set_process(true)


func stop() -> void:
	_t = 0.0
	set_process(false)
	visible = false


func _process(delta: float) -> void:
	_t += delta
	if _t >= life:
		stop()
		return
	_apply(_t / life)


func _apply(k: float) -> void:
	var fade: float = 0.0
	if k > hold:
		fade = (k - hold) / (1.0 - hold)
	var c: Color = _tint
	c.a = lerpf(alpha_start, alpha_end, fade)
	modulate = c

	var half: float = base_size * _base * lerpf(scale_start, scale_end, k) * 0.5
	size = Vector3(half * 2.0, BOX_HEIGHT, half * 2.0)
