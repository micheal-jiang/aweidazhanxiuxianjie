extends Decal
## 剑气犁地：飞剑沿途在地表留下的一道短痕迹。
##
## 【为什么是 Decal】
## 和爆炸的焦痕同一个理由：Decal 有 cull_mask，能指定"只投到地形那一层"，
## 站在痕迹上的敌人不会被染上一条金线。不用再靠深度缓冲反推"这个像素是不是地面"
## （那条路远处敌人的腿只占几个像素，永远猜不干净）。
##
## 【代价】
## Decal 是固定渲染管线，硬边 / 三段色阶做不了。所以痕迹用的贴图是**烘过的**
## （剑痕_硬边.png，由 tools/gen_tex_flat.gd 把软边 alpha 量化成三档），
## 风格化在贴图里，不在运行时。
##
## 【朝向】
## Decal 的贴图 U 轴对应节点局部 +X、V 轴对应局部 +Z，投影方向是局部 -Y。
## 剑痕.png 是 256×32 的横条（U 长 V 短），所以**局部 +X 必须对准剑气方向**，
## size 给 (长度, 盒高, 宽度)。
##
## 【高度】
## Decal 不像投影着色器那样"读深度自己找地面"，它得知道盒子该罩在哪一段高度上。
## 所以沿路径每 4m 采一次地形高度，取 min/max 把盒子套上去 ——
## 条带可能几十米长、跨过起伏，只采中点是罩不住的。

## 沿路径采地形的步长（米）。4m 一次足够，一炮顶多个位数的采样。
const SAMPLE_STEP: float = 4.0
## 盒子在测得的地形起伏之外，上下各多留的余量（米）
const BOX_PAD: float = 1.0

## 存活时间（秒）
@export var life: float = 1.4
## 起始不透明度，线性淡到 0
@export var alpha_start: float = 0.75
## 痕迹宽度（米）
@export var width: float = 0.45

var _t: float = 0.0
## 场景里配的颜色。alpha 由本脚本接管，别在场景里改 alpha。
var _tint: Color = Color.WHITE
## 地形（TerraBrush）。痕迹要知道地面在哪一高度，必须在第一次 play 之前注入。
var _terrain: Node = null


func _ready() -> void:
	if not top_level:
		# 池子的父节点一动，命中位置就跟着飘
		push_error("[剑痕] %s 的 top_level 是关的，痕迹会跟着父节点一起飘" % name)
	# 盒子的上下边缘默认会淡出。条带可能跨过几米起伏，一淡痕迹两头就没了。
	upper_fade = 0.0
	lower_fade = 0.0
	_tint = modulate
	visible = false
	set_process(false)


## 由 特效总管.set_terrain() 注入。没注入就 play 会直接报错，不静默兜底。
func set_terrain(t: Node) -> void:
	_terrain = t


## 从 from 沿 dir 犁出 length 米。from 是出剑点（胸口高度），
## 只有 xz 有用 —— 高度一律重新采样地形。
func play(from: Vector3, dir: Vector3, length: float) -> void:
	if _terrain == null:
		push_error("[剑痕] %s 没有注入地形 —— 不知道该把痕迹压到哪一层地面上" % name)
		return
	_t = 0.0
	var flat: Vector3 = Vector3(dir.x, 0.0, dir.z).normalized()
	var mid: Vector3 = from + flat * (length * 0.5)

	# 沿路径采地形，取起伏范围把盒子套上去
	var lo: float = INF
	var hi: float = -INF
	var steps: int = maxi(2, int(ceil(length / SAMPLE_STEP)))
	for i in range(steps + 1):
		var p: Vector3 = from + flat * (length * float(i) / float(steps))
		var gy: float = float(_terrain.getHeightAtPosition(p.x, p.z, true))
		lo = minf(lo, gy)
		hi = maxf(hi, gy)

	size = Vector3(length, (hi - lo) + BOX_PAD * 2.0, width)
	# 局部 +X 对准剑气方向：绕 Y 转 θ 会把 (1,0,0) 送到 (cosθ, 0, -sinθ)
	var theta: float = atan2(-flat.z, flat.x)
	global_transform = Transform3D(Basis(Vector3.UP, theta), Vector3(mid.x, (lo + hi) * 0.5, mid.z))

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


## 一条痕迹不缩放、不闪烁，只是线性淡掉
func _apply(k: float) -> void:
	var c: Color = _tint
	c.a = lerpf(alpha_start, 0.0, k)
	modulate = c
