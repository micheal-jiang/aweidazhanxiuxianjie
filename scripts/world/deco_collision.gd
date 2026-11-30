class_name DecoCollision
extends RefCounted
## 给场景里所有静态装饰自动补碰撞体。
##
## 为什么不在 tscn 里一个个手加：加一个新模型就得记着手动加一次，
## 漏一个就是玩家能穿过去。这里在启动时扫一遍，谁没有就补谁，
## 以后再往 desert_deco 里加模型不用管碰撞的事。
##
## 形状选择按顶点数：
##   < 1500   凸包（便宜，够用）
##   >= 1500  trimesh（凹形复杂，凸包会堵住中间的空隙）
##
## 跳跃高度 2.4 米以内的东西玩家能站上去，所以碰撞体是立体的，不是只挡侧面。

## 超过这个顶点数改用 trimesh
const TRIMESH_THRESHOLD: int = 1500
## 单块装饰超过这个顶点数就跳过 —— 再多就是地形级别的体量，不该当装饰
const SKIP_ABOVE: int = 200000


## landscape: 装着所有装饰的节点（通常是 Landscape）
static func build(landscape: Node3D) -> int:
	if landscape == null:
		push_warning("[装饰碰撞] landscape 为空")
		return 0

	var added := 0
	var t0 := Time.get_ticks_msec()
	for c in landscape.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		# 已经有碰撞体的跳过（tscn 里手加的那 6 个）
		if mi.find_child("*_Col", false, false) != null:
			continue
		if mi.mesh == null:
			continue

		var verts: int = _vert_count(mi.mesh)
		if verts <= 0 or verts > SKIP_ABOVE:
			continue

		var shape: Shape3D
		var kind := ""
		if verts < TRIMESH_THRESHOLD:
			shape = mi.mesh.create_convex_shape()
			kind = "convex"
		else:
			shape = mi.mesh.create_trimesh_shape()
			kind = "trimesh"
		if shape == null:
			push_warning("[装饰碰撞] %s 生成形状失败（%d 顶点）" % [mi.name, verts])
			continue

		var body := StaticBody3D.new()
		body.name = mi.name + "_AutoCol"
		mi.add_child(body)

		var cs := CollisionShape3D.new()
		cs.name = "Shape"
		cs.shape = shape
		body.add_child(cs)
		added += 1

	print("[装饰碰撞] 补了 %d 个（耗时 %d ms）" % [added, Time.get_ticks_msec() - t0])
	return added


static func _vert_count(mesh: Mesh) -> int:
	var n := 0
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		var v = arr[Mesh.ARRAY_VERTEX]
		if v != null:
			n += (v as PackedVector3Array).size()
	return n
