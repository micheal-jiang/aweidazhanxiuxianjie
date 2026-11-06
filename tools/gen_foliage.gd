extends SceneTree
## 一次性工具：生成 TerraBrush 植被（草 + 低模针叶树）的网格与密度图。
##
## 密度图编码（由 addons/terrabrush/.../foliage_multimesh_shader_include 推出）：
##   R > 0  -> 该点有植被
##   A      -> 每株的缩放系数（useBrushScale = true 时生效，0~1）
## 坐标映射同高度图：world = texel - 127.5
##
## 布局取舍：中心 r<4m（出生点）留空；草高仅 0.34m 不挡视线，所以主战区照铺。
## 树则从 r=18m 起散布 —— 树有 3.3m 高，放中间会挡住猪群轮廓。

const DIR: String = "res://terrainBrush相关/"
const MESH_DIR: String = "res://resources/terrain/"
const N: int = 256
const HALF: float = 127.5

# 草：r 4~70 成片，70~80 淡出
const GRASS_IN: float = 4.0
const GRASS_FADE_START: float = 70.0
const GRASS_FADE_END: float = 82.0
# 树：r 18~95 稀疏散布，株距 >= 4.5m
const TREE_MIN_R: float = 18.0
const TREE_MAX_R: float = 95.0
const TREE_SPACING: float = 4.5
const TREE_COUNT: int = 150


func _init() -> void:
	_make_meshes()
	_make_density()
	quit(0)


## 把 PrimitiveMesh 按给定变换烘进一个 ArrayMesh 的新 surface。
func _append(arr_mesh: ArrayMesh, prim: PrimitiveMesh, xform: Transform3D) -> void:
	var src: Array = prim.get_mesh_arrays()
	var v: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = src[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = src[Mesh.ARRAY_INDEX]

	var nv := PackedVector3Array()
	var nn := PackedVector3Array()
	for i in range(v.size()):
		nv.append(xform * v[i])
		nn.append((xform.basis * n[i]).normalized())

	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = nv
	out[Mesh.ARRAY_NORMAL] = nn
	out[Mesh.ARRAY_TEX_UV] = uv
	out[Mesh.ARRAY_INDEX] = idx
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)


## 低模针叶树：细干 + 两层锥冠，总高约 3.3m
func _tree_mesh() -> ArrayMesh:
	var m := ArrayMesh.new()

	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.11
	trunk.bottom_radius = 0.17
	trunk.height = 1.30
	trunk.radial_segments = 6
	_append(m, trunk, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.65, 0.0)))

	var skirt := CylinderMesh.new()
	skirt.top_radius = 0.16
	skirt.bottom_radius = 1.00
	skirt.height = 1.60
	skirt.radial_segments = 7
	_append(m, skirt, Transform3D(Basis.IDENTITY, Vector3(0.0, 1.35, 0.0)))

	var crown := CylinderMesh.new()
	crown.top_radius = 0.0
	crown.bottom_radius = 0.68
	crown.height = 1.55
	crown.radial_segments = 7
	_append(m, crown, Transform3D(Basis.IDENTITY, Vector3(0.0, 2.55, 0.0)))

	return m


## 草：三片交叉的窄叶，高约 0.34m
func _grass_mesh() -> ArrayMesh:
	var m := ArrayMesh.new()
	for k in range(3):
		var q := QuadMesh.new()
		q.size = Vector2(0.30, 0.34)
		var b := Basis.IDENTITY.rotated(Vector3.UP, float(k) * PI / 3.0)
		_append(m, q, Transform3D(b, Vector3(0.0, 0.17, 0.0)))
	return m


func _make_meshes() -> void:
	var t: ArrayMesh = _tree_mesh()
	var g: ArrayMesh = _grass_mesh()
	print("tree_mesh  surfaces=", t.get_surface_count(), "  aabb=", t.get_aabb())
	print("grass_mesh surfaces=", g.get_surface_count(), "  aabb=", g.get_aabb())
	print("save tree  err=", ResourceSaver.save(t, MESH_DIR + "tree_mesh.res"))
	print("save grass err=", ResourceSaver.save(g, MESH_DIR + "grass_mesh.res"))


func _make_density() -> void:
	var grass: Image = Image.create(N, N, false, Image.FORMAT_RGBA8)
	var tree: Image = Image.create(N, N, false, Image.FORMAT_RGBA8)
	grass.fill(Color(0.0, 0.0, 0.0, 0.0))
	tree.fill(Color(0.0, 0.0, 0.0, 0.0))

	# ---- 草：成片 + 噪声斑块 ----
	var patch := FastNoiseLite.new()
	patch.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	patch.frequency = 0.06
	patch.seed = 4242
	for tz in range(N):
		var wz: float = float(tz) - HALF
		for tx in range(N):
			var wx: float = float(tx) - HALF
			var r: float = sqrt(wx * wx + wz * wz)
			if r < GRASS_IN or r > GRASS_FADE_END:
				continue
			var fade: float = 1.0 - clampf((r - GRASS_FADE_START) / (GRASS_FADE_END - GRASS_FADE_START), 0.0, 1.0)
			var n: float = patch.get_noise_2d(wx, wz)
			if n > -0.25:
				var s: float = 0.62 + 0.38 * clampf((n + 0.25) / 1.25, 0.0, 1.0)
				grass.set_pixel(tx, tz, Color(1.0, 0.0, 0.0, clampf(s * fade, 0.0, 1.0)))

	# ---- 树：泊松式稀疏散布 ----
	var placed: Array[Vector2] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var tries: int = 0
	while placed.size() < TREE_COUNT and tries < TREE_COUNT * 60:
		tries += 1
		var ang: float = rng.randf() * TAU
		var r: float = sqrt(rng.randf()) * (TREE_MAX_R - TREE_MIN_R) + TREE_MIN_R
		var p := Vector2(cos(ang) * r, sin(ang) * r)
		var ok: bool = true
		for q in placed:
			if p.distance_to(q) < TREE_SPACING:
				ok = false
				break
		if not ok:
			continue
		placed.append(p)
		var tx: int = clampi(int(round(p.x + HALF)), 0, N - 1)
		var tz: int = clampi(int(round(p.y + HALF)), 0, N - 1)
		tree.set_pixel(tx, tz, Color(1.0, 0.0, 0.0, 0.72 + rng.randf() * 0.28))

	print("树放置数 = ", placed.size(), " (尝试 ", tries, " 次)")
	print("save grass_density err=", ResourceSaver.save(grass, DIR + "Foliage_0_0_0.res"))
	print("save tree_density  err=", ResourceSaver.save(tree, DIR + "Foliage_0_0_1.res"))
