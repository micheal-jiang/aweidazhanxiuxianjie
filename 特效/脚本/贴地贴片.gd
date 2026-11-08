extends MeshInstance3D
## 贴地贴花：爆炸焦痕 / 余烬 / 冲击环。把一张图**投影**到脚下真实渲染出来的地面上。
##
## 【为什么不再自己算地形高度铺网格】
## 上一版逐顶点采样 `getHeightAtPosition` 铺 16×16 网格，坡上还是有直角缺口。
## 两个原因叠在一起，且都无解：
##   1. 这个接口是按 1m 纹素取**最近邻**的（做双线性插值只能把误差压到 5cm 以内），
##      而地形渲染出来是平滑的，两者在坡上本来就差十几厘米；
##   2. 地形是 clipmap，按 LOD 渲染 —— 近处细、远处粗。自建网格再密也追不上
##      它每一帧实际画出来的那一面，远端更粗，误差直接翻倍。
## 结论：只要高度是自己算的，就永远会有地形从网格里穿出来。所以不算了，直接读深度缓冲。
##
## 【为什么不是 Decal】
## Decal 能投，但它只有标准贴图管线 —— 四层贴花靠自定义着色器做硬边 / 三段色阶 / 描边
## （见 贴地投影.gdshader），换 Decal 等于把风格化整套丢掉。
## 自己写投影就不用付这个代价。
##
## 【几何是一块盒子，不是一块四边形】
## 盒子只当"覆盖屏幕区域"的壳用，真正画那一个像素的判定全在着色器里：
## cull_front 只画背面（一条视线只命中一个背面，正好画一次，不会叠两遍透明度），
## depth_test_disabled（背面在深度上必然输给地形，开着就一个像素都画不出来）。
## 遮挡由"从深度缓冲还原世界坐标 + 出框 discard"负责，那是精确的。
##
## 【坐标系】
## 节点必须是 top_level：爆发特效根节点会被缩放到"爆炸半径"，跟着缩放的话盒子会被
## 竖直方向一起拉长。所以中心点和边长都由 play() 自己算。
##
## 所有参数都在检查器里，场景就是唯一配置来源。

## 盒子的世界高度（米）。它只需要罩住整块投影范围 ——
## 地形在焦痕范围内的起伏远小于这个数，盒子罩得住，视线就一定穿得过去。
const BOX_HEIGHT: float = 8.0

## 存活时间（秒）
@export var life: float = 1.0
## 起始 / 结束不透明度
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
var _mat: ShaderMaterial = null
var _tint: Color = Color.WHITE
var _base: float = 1.0


func _ready() -> void:
	if not top_level:
		# 会变成"盒子被拉长、投影范围跟着歪掉"，不如直接喊出来
		push_error("[贴片] %s 的 top_level 是关的，盒子会跟着爆炸半径一起被拉长" % name)
	# material_override 在场景里是 resource_local_to_scene，每个实例拿到的是自己那份，
	# 改 tint / half_ext 不会连累池子里别的爆炸
	_mat = material_override as ShaderMaterial
	if _mat == null:
		push_error("[贴片] %s 的 material_override 不是 ShaderMaterial，投影画不出来" % name)
		return
	_tint = _mat.get_shader_parameter("tint")
	_mat.set_shader_parameter("half_height", BOX_HEIGHT * 0.5)
	visible = false
	set_process(false)


## center 是爆炸点的世界坐标，base 是爆炸半径。投影用的就是真正的爆炸点 ——
## 不再自己往上/往下挪高度，贴图会落在这一列视线真正打到的那块地上。
func play(center: Vector3, base: float) -> void:
	if _mat == null:
		return
	_t = 0.0
	_base = maxf(base, 0.01)
	global_transform = Transform3D(Basis.IDENTITY, center)
	_mat.set_shader_parameter("center", center)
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
	_mat.set_shader_parameter("tint", c)

	var half: float = base_size * _base * lerpf(scale_start, scale_end, k) * 0.5
	# 方贴花：朝向固定 +X，长宽相等 —— 条带那边传的是剑气方向和一个压扁的宽度
	_mat.set_shader_parameter("dir", Vector2(1.0, 0.0))
	_mat.set_shader_parameter("half_len", half)
	_mat.set_shader_parameter("half_wid", half)
	# 盒子是 BoxMesh(size=1)：缩放就是它的实际尺寸。
	# 竖直方向固定 BOX_HEIGHT，只让水平方向跟着贴花长大。
	scale = Vector3(half * 2.0, BOX_HEIGHT, half * 2.0)
