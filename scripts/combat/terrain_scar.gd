extends Node3D
## 剑气犁地：飞剑沿途在地表留下一道短暂的痕迹（需求 6：飞剑沿途触发地形变化）
##
## 【为什么不是真的改 TerraBrush 高度图】
## 改高度图要重建地形分块 + 重建 HeightMapShape3D 碰撞，一次是毫秒级；
## 而且 2 发/秒 × 40m 会把地形越挖越烂、物理体穿模。
## 这里做的是"贴地贴花"：沿射线逐点采样地形高度，y = 地形高度 + LIFT，
## 视觉上就是剑气贴着起伏的地面犁过去，成本只有一次 SurfaceTool 构建。
##
## 如果以后真要改高度图，改的是 mark_path() 内部实现，调用方不用动。

const SAMPLES: int = 28          # 沿途采样点数，越多越贴地形（28 点 / 40m ≈ 1.4m 一段）
const WIDTH: float = 0.45        # 痕迹宽度（米）
const LIFE: float = 1.4          # 存活时间（秒）
const POOL_SIZE: int = 8         # 同时存在的最大痕迹数（5 剑/2 发每秒足够）
const LIFT: float = 0.03         # 抬离地面，防止和地形 z-fighting

var _terrain: Node = null
var _pool: Array = []            # {node: MeshInstance3D, mat: StandardMaterial3D, life: float}


func set_terrain(t: Node) -> void:
	_terrain = t


func _ready() -> void:
	for i in range(POOL_SIZE):
		var mi := MeshInstance3D.new()
		mi.name = "Scar_%d" % i
		# 贴地痕迹不投影：它本身就是贴在地面上的光，投影只会变成一条黑边
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.disable_receive_shadows = true
		mat.albedo_color = Color(1.0, 0.72, 0.30, 0.55)
		mi.material_override = mat
		mi.visible = false
		add_child(mi)
		_pool.append({"node": mi, "mat": mat, "life": 0.0})


## 从 from 沿 dir 犁出 length 米。由 weapon_system 每次出剑后调用一次。
func mark_path(from: Vector3, dir: Vector3, length: float) -> void:
	if _terrain == null:
		push_error("[Scar] 没有注入地形，无法贴地生成痕迹")
		return
	var slot: Dictionary = _acquire()
	var mi: MeshInstance3D = slot["node"]
	mi.mesh = _build(from, dir, clampf(length, 0.5, 60.0))
	mi.visible = true
	slot["life"] = LIFE


func _acquire() -> Dictionary:
	# 全在用时抢占剩余寿命最短的那条（本来也快消失了）
	var best: Dictionary = _pool[0]
	for p in _pool:
		if float(p["life"]) <= 0.0:
			return p
		if float(p["life"]) < float(best["life"]):
			best = p
	return best


func _build(from: Vector3, dir: Vector3, length: float) -> ArrayMesh:
	var right: Vector3 = dir.cross(Vector3.UP)
	if right.length_squared() < 0.000001:
		right = Vector3.RIGHT
	right = right.normalized()

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var half: float = WIDTH * 0.5
	for k in range(SAMPLES + 1):
		var t: float = length * float(k) / float(SAMPLES)
		var p: Vector3 = from + dir * t
		p.y = float(_terrain.getHeightAtPosition(p.x, p.z, true)) + LIFT
		var u: float = float(k) / float(SAMPLES)
		st.set_uv(Vector2(u, 0.0))
		st.add_vertex(p - right * half)
		st.set_uv(Vector2(u, 1.0))
		st.add_vertex(p + right * half)
	return st.commit()


func _process(delta: float) -> void:
	for p in _pool:
		var l: float = p["life"]
		if l <= 0.0:
			continue
		l -= delta
		p["life"] = l
		var mi: MeshInstance3D = p["node"]
		if l <= 0.0:
			mi.visible = false
			mi.mesh = null
			continue
		var mat: StandardMaterial3D = p["mat"]
		var c: Color = mat.albedo_color
		c.a = 0.55 * (l / LIFE)
		mat.albedo_color = c
