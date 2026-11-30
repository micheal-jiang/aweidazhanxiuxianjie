class_name DecorProbe
extends RefCounted
## 场景装饰（石头）的高度探测。
##
## 为什么需要：沙漠的石头是**一整块合并 mesh**（RockCluster 35 万顶点），
## 没有独立实例、也没有碰撞体 —— 所以既不能按节点位置避让，也不能打射线。
## 只能直接读顶点，把「哪个格子上方有石头」记成一张高度表。
##
## 用法：arena 在 _wire 里调一次 ensure()，之后各 manager 撒点时查 blocked()。
## 建表跑一次约 50~100 ms，只在启动时付。

## 需要纳入的装饰节点名（在 Landscape 下面）
const STONE_NODES: Array = ["RockCluster", "ScatteredStone", "RiverBoulder"]

## 格子边长（米）。0.5 米够细 —— 最小的碎石也比这大
const CELL: float = 0.5
## 石头顶面比地形高出这个值才算"挡路"，避免贴地的薄片误判
const CLEARANCE: float = 0.30

## key = Vector2i(floor(x/CELL), floor(z/CELL))，value = 该格内最高的石头 y
static var _grid: Dictionary = {}
static var _built: bool = false


## 扫一遍装饰节点建表。重复调用无副作用。
static func ensure(landscape: Node) -> void:
	if _built or landscape == null:
		return
	_built = true
	var t0 := Time.get_ticks_msec()
	for node_name in STONE_NODES:
		var mi := landscape.find_child(node_name, true, false) as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xf: Transform3D = mi.global_transform
		for s in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(s)
			var verts = arr[Mesh.ARRAY_VERTEX]
			if verts == null:
				continue
			for v in (verts as PackedVector3Array):
				var w: Vector3 = xf * v
				var key := _key(w.x, w.z)
				if not _grid.has(key) or float(_grid[key]) < w.y:
					_grid[key] = w.y
	print("[装饰] 石头高度表建好：%d 格，耗时 %d ms" % [_grid.size(), Time.get_ticks_msec() - t0])


static func _key(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / CELL), floori(z / CELL))


## 该点上方石头的最高点。没石头返回 -INF
static func stone_top(x: float, z: float) -> float:
	return float(_grid.get(_key(x, z), -INF))


## 这个位置放东西会不会被石头挡住
static func blocked(x: float, z: float, ground_y: float) -> bool:
	return stone_top(x, z) > ground_y + CLEARANCE


## 运行时注册一个障碍物（代码生成的石头走这条路）。
## RockScatter 每生成一块大石头就调一次，物件撒点时就能避开它。
static func add_obstacle(x: float, z: float, top_y: float, radius: float) -> void:
	var r_cells: int = int(ceil(radius / CELL))
	var cx: int = floori(x / CELL)
	var cz: int = floori(z / CELL)
	for dy in range(-r_cells, r_cells + 1):
		for dx in range(-r_cells, r_cells + 1):
			var key := Vector2i(cx + dx, cz + dy)
			# 用实际的石头顶面高度记，圆形范围
			var wx: float = float(cx + dx) * CELL
			var wz: float = float(cz + dy) * CELL
			if Vector2(wx - x, wz - z).length() > radius:
				continue
			if not _grid.has(key) or float(_grid[key]) < top_y:
				_grid[key] = top_y
	_built = true   # 防止后面 ensure() 又把表清掉


## 清空（换关卡 / 换地形时用）
static func reset() -> void:
	_grid.clear()
	_built = false
