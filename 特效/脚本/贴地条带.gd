extends MeshInstance3D
## 剑气犁地：飞剑沿途在地表留下的一道短痕迹。
##
## 【为什么不自己采样地形高度铺网格】
## 这个文件的前身（scripts/combat/terrain_scar.gd）沿路径采 28 个点、
## 用 SurfaceTool 铺一条三角带。它和爆炸焦痕踩的是同一个坑：
## `getHeightAtPosition` 是 1m 纹素最近邻，地形又是 clipmap 按 LOD 渲染的，
## 自建网格永远对不上渲染面 —— 坡上地表会从带子里穿出来，痕迹断成几截。
##
## 【做法】
## 和焦痕完全一样：一块包住"这条带子"的盒子 + 贴地投影.gdshader，
## 每个像素从深度缓冲还原真实地表位置，落在带子矩形内才画。
## 区别只是投影矩形是**任意朝向**的：朝向 = 剑气方向，半长 = 路径一半，
## 半宽 = 痕迹半宽。着色器里没有为此多写一条路径。
##
## 【为什么 24m 高】
## 40m 长的路径要翻过好几个坡，竖直范围给足才不会在半路被"出框"截断。
## 盒子只是个壳，加高不增加任何绘制量。

## 盒子竖直高度（米）
const BOX_HEIGHT: float = 24.0

## 存活时间（秒）
@export var life: float = 1.4
## 起始不透明度（线性淡到 0）。ALBEDO 已经推到 1 以上靠辉光发亮，
## 这里再给高点，否则在浅色地面上会被混成一条发白的粉线。
@export var alpha_start: float = 0.75
## 痕迹宽度（米）
@export var width: float = 0.45

var _t: float = 0.0
var _mat: ShaderMaterial = null
var _tint: Color = Color.WHITE


func _ready() -> void:
	if not top_level:
		push_error("[剑痕] %s 的 top_level 是关的，盒子会跟着父节点一起歪" % name)
	_mat = material_override as ShaderMaterial
	if _mat == null:
		push_error("[剑痕] %s 的 material_override 不是 ShaderMaterial，投影画不出来" % name)
		return
	_tint = _mat.get_shader_parameter("tint")
	_mat.set_shader_parameter("half_height", BOX_HEIGHT * 0.5)
	visible = false
	set_process(false)


## 从 from 沿 dir 犁出 length 米。from 是出剑点（胸口高度），
## 高度只用来给投影体一个竖直基准，贴地由深度还原负责。
func play(from: Vector3, dir: Vector3, length: float) -> void:
	if _mat == null:
		return
	_t = 0.0
	var flat: Vector3 = Vector3(dir.x, 0.0, dir.z).normalized()
	var mid: Vector3 = from + flat * (length * 0.5)
	var half_len: float = length * 0.5
	var half_wid: float = width * 0.5

	_mat.set_shader_parameter("center", mid)
	_mat.set_shader_parameter("dir", Vector2(flat.x, flat.z))
	_mat.set_shader_parameter("half_len", half_len)
	_mat.set_shader_parameter("half_wid", half_wid)

	# 盒子局部 Z 对准剑气方向，尺寸 = 条带实际范围
	var basis := Basis(Vector3.UP, atan2(flat.x, flat.z))
	basis = basis.scaled(Vector3(half_wid * 2.0, BOX_HEIGHT, half_len * 2.0))
	global_transform = Transform3D(basis, mid)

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
	_mat.set_shader_parameter("tint", c)
