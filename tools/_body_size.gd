extends SceneTree
## 量「裸体」mesh 各高度的真实横截面，用来定碰撞体
func _init():
	var a: Node = load("res://scenes/levels/沙漠展示.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a.select_ui._on_pick("sir_oofie")
	for i in range(40): await process_frame

	var body: MeshInstance3D = null
	for c in a.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi != null and String(mi.name) == "裸体":
			body = mi; break
	if body == null:
		push_error("找不到裸体 mesh"); quit(); return

	var xf: Transform3D = body.global_transform
	var verts: PackedVector3Array = body.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var sk: Skeleton3D = a.find_child("Skeleton3D", true, false)

	# 骨骼世界位置（用于对照）
	var bones := {}
	for bn in ["head.x", "neck.x", "spine_03.x", "spine_02.x", "spine_01.x", "root.x"]:
		var idx: int = sk.find_bone(bn)
		if idx >= 0:
			bones[bn] = (sk.global_transform * sk.get_bone_global_pose(idx)).origin

	print("骨骼世界坐标：")
	for bn in bones:
		print("  %-12s %s" % [bn, bones[bn]])

	# 按 5cm 分层，量每层的半径（到层中心 95 分位）
	var bins := {}
	for v in verts:
		var w: Vector3 = xf * v
		var key: int = int(floor(w.y / 0.05))
		if not bins.has(key): bins[key] = []
		(bins[key] as Array).append(w)
	var keys := bins.keys(); keys.sort()
	print("高度分层（只打躯干范围）：")
	for k in keys:
		var arr: Array = bins[k]
		if arr.size() < 12: continue
		var y: float = (float(k) + 0.5) * 0.05
		if y < 6.10 or y > 6.50: continue
		var cx := 0.0; var cz := 0.0
		for p in arr:
			cx += p.x; cz += p.z
		cx /= arr.size(); cz /= arr.size()
		var ds: Array = []
		for p in arr:
			ds.append(Vector2(p.x - cx, p.z - cz).length())
		ds.sort()
		var r95: float = ds[int(ds.size() * 0.95)]
		print("  y=%.2f  顶点%4d  中心(%.3f, %.3f)  半径95%%=%.3f  最大=%.3f" % [
			y, arr.size(), cx, cz, r95, ds[ds.size() - 1]])
	quit()
