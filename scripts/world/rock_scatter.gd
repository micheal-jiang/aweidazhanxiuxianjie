class_name RockScatter
extends RefCounted
## 程序化撒石头。读 TerraBrush 的 Object 分布图，生成独立石头实例。
##
## 为什么不走 TerraBrush 的 Object 系统：新增的 Object 层运行时不生效
## （只生成了原有的第 0 层树），而且刷子操作必须在编辑器里手动做。
## 这里直接读图，代码控制密度和分布，改图就能改外观。
##
## 大石头带碰撞（能站上去、能挡人），小碎石用 MultiMesh（纯视觉，一次 draw call）。

## 分布图：256×256 像素，1 像素 = 1 米，中心在 (128,128)
const BIG_IMG: String = "res://terrainBrush相关/Object_0_0_1.res"
const SMALL_IMG: String = "res://terrainBrush相关/Object_0_0_2.res"

## 目标数量。图里的有效格远多于此 —— 打乱后取前 N 个，等于随机降采样
const BIG_COUNT: int = 350
const SMALL_COUNT: int = 2000

const BIG_MODELS: Array = [
	"res://模型资源/环境包1/Rock_Medium_1_col.tscn",
	"res://模型资源/环境包1/Rock_Medium_2_col.tscn",
	"res://模型资源/环境包1/Rock_Medium_3_col.tscn",
]

## 小碎石用 MultiMesh，模型种类不宜太多（每种一个 draw call）
const SMALL_MODELS: Array = [
	"res://模型资源/环境包1/Pebble_Round_1.gltf",
	"res://模型资源/环境包1/Pebble_Round_3.gltf",
	"res://模型资源/环境包1/Pebble_Square_1.gltf",
]

## 出生点周围不撒（米）—— 玩家一开局不能卡在石头里
const CENTER_CLEAR: float = 20.0


## ground: func(x: float, z: float) -> float，返回该点地形高度
static func build(parent: Node3D, ground: Callable,
		big_count: int = BIG_COUNT, small_count: int = SMALL_COUNT,
		seed_value: int = 0) -> void:
	var t0 := Time.get_ticks_msec()
	var big_pts: Array = _sample(BIG_IMG, big_count, seed_value)
	var small_pts: Array = _sample(SMALL_IMG, small_count, seed_value + 1)
	if big_pts.is_empty() and small_pts.is_empty():
		push_warning("[石头] 分布图为空，没生成任何石头")
		return

	var big_root := Node3D.new()
	big_root.name = "BigRocks"
	parent.add_child(big_root)

	var big_models: Array = []
	for p in BIG_MODELS:
		var ps: PackedScene = load(p)
		if ps == null:
			push_error("[石头] 模型加载失败: %s" % p)
			continue
		big_models.append(ps)
	print("[石头] big_pts=%d  models=%d" % [big_pts.size(), big_models.size()])

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261127 + seed_value
	for pt in big_pts:
		var scn: PackedScene = big_models[rng.randi() % big_models.size()]
		var inst: Node3D = scn.instantiate()
		var s: float = rng.randf_range(0.8, 1.5)
		inst.scale = Vector3(s, s, s)
		inst.rotation.y = rng.randf() * TAU
		# ⚠️ pt 是 Vector2，**没有 .z**。Vector2 的 y 分量才对应世界坐标的 z
		var gy: float = float(ground.call(pt.x, pt.y))
		inst.position = Vector3(pt.x, gy, pt.y)
		big_root.add_child(inst)
		# 注册到 DecorProbe，让宝箱/神龛/罐子撒点时避开
		# 石头原始 3.2m 宽，缩放 s 后半径约 1.6*s，稍微留点余量
		DecorProbe.add_obstacle(pt.x, pt.y, gy + 2.3 * s, 1.7 * s)

	_build_multimesh(parent, SMALL_MODELS, small_pts, ground, rng)

	print("[石头] 大石头 %d 个（带碰撞）+ 小碎石 %d 个（MultiMesh），耗时 %d ms" % [
		big_pts.size(), small_pts.size(), Time.get_ticks_msec() - t0])


## 从分布图里随机取 n 个有效格，返回 Vector3 数组（y 先填 0）
static func _sample(path: String, n: int, seed_value: int = 0) -> Array:
	if not ResourceLoader.exists(path):
		push_warning("[石头] 缺少分布图: %s" % path)
		return []
	var img: Image = load(path)
	if img == null:
		push_warning("[石头] 分布图加载失败: %s" % path)
		return []

	var pts: Array = []
	print("[石头] %s  %dx%d  格式=%d" % [path.get_file(), img.get_width(), img.get_height(), img.get_format()])
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).r > 0.5:
				pts.append(Vector2(float(x) - 128.0, float(y) - 128.0))

	print("[石头]   %s 有效格 %d" % [path.get_file(), pts.size()])
	# 去掉出生点附近
	var kept: Array = []
	for p in pts:
		if p.length() >= CENTER_CLEAR:
			kept.append(p)
	if kept.is_empty():
		return []

	# 打乱后截取 —— 等价于在有效格里均匀随机抽
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(path) + seed_value
	kept.shuffle()
	var take: int = mini(n, kept.size())
	var out: Array = []
	for i in take:
		out.append(kept[i])
	print("[石头]   %s 去掉出生区后 %d，取 %d" % [path.get_file(), kept.size(), out.size()])
	return out


## 小碎石：每种模型一个 MultiMeshInstance3D
static func _build_multimesh(parent: Node3D, models: Array, pts: Array,
		ground: Callable, rng: RandomNumberGenerator) -> void:
	if pts.is_empty():
		return
	# 把点平均分给几种模型
	var buckets: Array = []
	for i in models.size():
		buckets.append([])
	for i in pts.size():
		(buckets[i % models.size()] as Array).append(pts[i])

	for i in models.size():
		var bucket: Array = buckets[i]
		if bucket.is_empty():
			continue
		var ps: PackedScene = load(models[i])
		if ps == null:
			continue
		var mesh: Mesh = _first_mesh(ps)
		if mesh == null:
			continue

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = bucket.size()

		for k in bucket.size():
			var p: Vector2 = bucket[k]
			var y: float = float(ground.call(p.x, p.y))
			var s: float = rng.randf_range(0.7, 1.4)
			var b := Basis.from_euler(Vector3(0.0, rng.randf() * TAU, 0.0)).scaled(Vector3(s, s, s))
			mm.set_instance_transform(k, Transform3D(b, Vector3(p.x, y, p.y)))

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Pebbles_%d" % i
		mmi.multimesh = mm
		# 继承 mesh 自带的材质
		if mesh.get_surface_count() > 0:
			mmi.material_override = mesh.surface_get_material(0)
		parent.add_child(mmi)


## 从 PackedScene 里取第一个 Mesh。**必须在 free 之前把引用拿出来** ——
## free() 之后 MeshInstance3D 失效，再读 .mesh 会崩。
static func _first_mesh(ps: PackedScene) -> Mesh:
	var inst := ps.instantiate()
	var m: Mesh = null
	for c in inst.find_children("*", "MeshInstance3D", true, false):
		m = (c as MeshInstance3D).mesh
		break
	inst.free()
	return m
