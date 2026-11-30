class_name Telegraph
extends Node3D
## 地面红色预警圈。
##
## 用法：
##   var t := Telegraph.new()
##   parent.add_child(t)
##   t.play(global_pos, radius, 2.0)     # 2 秒后 on_fire
##   t.on_fire.connect(func(): 造成伤害)
##
## 视觉：贴地圆环 + 半透明填充，从 30% 长到 100%，边缘闪烁。
## 不用 Decal —— Decal 在 TerraBrush 的 clipmap 上会跟 LOD 打架，
## 而且 gl_compatibility 下 Decal 的 alpha 混合有 bug。用 QuadMesh 贴地更稳。

signal on_fire()

## 预警总时长（秒）。技能配置里和这个对齐
var _duration: float = 2.0
var _radius: float = 6.0
var _elapsed: float = 0.0

## 圆环 + 填充
var _ring: MeshInstance3D = null
var _fill: MeshInstance3D = null
var _ring_mat: StandardMaterial3D = null
var _fill_mat: StandardMaterial3D = null

## 贴地高度（米）。太高会浮空，太低会 z-fighting
const GROUND_PAD: float = 0.06
## 圆盘分段数。48 段在 8 米半径下肉眼看不出棱角
const SEGMENTS: int = 48


func _ready() -> void:
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = Color(1.0, 0.18, 0.12, 0.9)
	_ring_mat.no_depth_test = false
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# 贴地圆盘必须排在透明之后，否则会被地形挡住
	_ring_mat.render_priority = 1

	_fill_mat = StandardMaterial3D.new()
	_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mat.albedo_color = Color(1.0, 0.15, 0.10, 0.22)
	_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fill_mat.render_priority = 1

	_fill = MeshInstance3D.new()
	_fill.name = "Fill"
	_fill.mesh = _disc_mesh(1.0)
	_fill.material_override = _fill_mat
	_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_fill)

	_ring = MeshInstance3D.new()
	_ring.name = "Ring"
	_ring.mesh = _ring_mesh(1.0, 1.0, 0.06)
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)

	visible = false


## 开始在 pos 处预警。duration 秒后发 on_fire
func play(pos: Vector3, radius: float, duration: float) -> void:
	_duration = maxf(0.1, duration)
	_radius = maxf(0.5, radius)
	_elapsed = 0.0
	global_position = Vector3(pos.x, pos.y + GROUND_PAD, pos.z)
	visible = true
	_apply_scale(0.3)
	_ring_mat.albedo_color.a = 0.9
	_fill_mat.albedo_color.a = 0.22


func _process(delta: float) -> void:
	if not visible:
		return
	_elapsed += delta
	var t: float = clampf(_elapsed / _duration, 0.0, 1.0)

	# 从 30% 长到 100% —— 玩家能看出"要炸多大"
	_apply_scale(lerpf(0.3, 1.0, t))

	# 越接近炸越亮、闪得越快：0.9 → 1.5 的 alpha 波动
	var pulse: float = sin(_elapsed * lerpf(8.0, 26.0, t)) * 0.5 + 0.5
	_ring_mat.albedo_color.a = lerpf(0.55, 1.0, t * 0.6 + pulse * 0.4)
	_fill_mat.albedo_color.a = lerpf(0.12, 0.32, t) * (0.7 + pulse * 0.3)

	if _elapsed >= _duration:
		visible = false
		on_fire.emit()


func _apply_scale(k: float) -> void:
	var s: float = _radius * k
	_ring.scale = Vector3(s, 1.0, s)
	_fill.scale = Vector3(s, 1.0, s)


## 水平圆盘（填充用）。y=0 平面，法线朝上
func _disc_mesh(r: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SEGMENTS:
		var a0: float = TAU * float(i) / float(SEGMENTS)
		var a1: float = TAU * float(i + 1) / float(SEGMENTS)
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3.ZERO)
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(cos(a0) * r, 0.0, sin(a0) * r))
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(cos(a1) * r, 0.0, sin(a1) * r))
	return st.commit()


## 圆环。inner/outer 都是半径，width 是环宽占半径的比例
func _ring_mesh(r: float, _unused: float, _w: float) -> ArrayMesh:
	var inner: float = r * 0.92
	var outer: float = r
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SEGMENTS:
		var a0: float = TAU * float(i) / float(SEGMENTS)
		var a1: float = TAU * float(i + 1) / float(SEGMENTS)
		var p_in0 := Vector3(cos(a0) * inner, 0.0, sin(a0) * inner)
		var p_out0 := Vector3(cos(a0) * outer, 0.0, sin(a0) * outer)
		var p_in1 := Vector3(cos(a1) * inner, 0.0, sin(a1) * inner)
		var p_out1 := Vector3(cos(a1) * outer, 0.0, sin(a1) * outer)
		for v in [p_in0, p_out0, p_out1, p_in0, p_out1, p_in1]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	return st.commit()
