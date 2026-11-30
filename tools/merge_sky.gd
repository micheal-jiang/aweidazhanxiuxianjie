extends SceneTree
## 把沙漠 glb 按材质合并成少数几个 MeshInstance3D。
##
## 为什么要合并：原始 glb 有 828 个 mesh，直接摆进场景后 draw call 从
## 几百涨到 3709，帧率掉到 29。远景是静态的，没有任何理由保留 828 个节点 ——
## 按材质合并之后，draw call = 材质种类数。
##
## 做法：遍历所有 MeshInstance3D -> 把每个 surface 的三角形烘焙到世界空间 ->
## 按材质分组 -> 每组一个 ArrayMesh。
##
## 跑法：godot --headless --path . --script tools/merge_desert.gd

const SRC := "res://场景/天宫/天宫.glb"
const OUT_SCENE := "res://场景/天宫/天宫_merged.tscn"
const OUT_MESH := "res://场景/天宫/sky_mesh_%02d.res"

## 按**语义名字**分组，不是按材质 —— 材质分组出来的节点叫 Part_00..22，
## 看不出是什么，也没法单独控制某类东西。
## 语义分组之后「隐藏所有碎石」「挪牌楼」都是一行操作。
## 极少数分组内部有多种材质，会拆成 `语义_1` `语义_2`。
const GROUP_BY_NAME := true
## 整体缩放倍率。原始 glb 是 1 米量级的微缩模型。
const SCALE := 300.0

## 不要的材质。**云和实体太阳都删**：
## 云是低多边形薄片，从下往上看就是几块白板，很出戏；
## 太阳由天空着色器自带的光晕负责，再放一个实体球会和光源方向对不上。
const SKIP_MATERIAL: Array = []

## 贴地对齐。原始 glb 的物件是坐在 TerracedSandAndRiver 那个 mesh 上的，
## 但那块 mesh 已经被删了、换成 TerraBrush 高度图。
## 高度图经过采样+平滑，和原 mesh 有 1~4 米偏差，物件就会悬空或埋地。
## 合并前逐个 mesh 按高度图重设 y，视觉上才踩得住。
const SNAP_TO_TERRAIN := false
const HEIGHTMAP := "res://terrainBrush相关/Heightmap_0_0.res"
## 高度图覆盖的世界范围（±128 米，1 米/像素）
const HMAP_HALF := 128.0
## 超过这个高度的物件不贴地（台地、山体本来就跨好几米落差）
const SNAP_MAX_SIZE := 25.0
## 偏移超过这个值就认为不是"贴地问题"，不动它
const SNAP_MAX_DY := 20.0

var _hmap: Image = null


func _terrain_h(x: float, z: float) -> float:
	if _hmap == null:
		return 0.0
	var px: int = clampi(int(x + HMAP_HALF), 0, _hmap.get_width() - 1)
	var pz: int = clampi(int(z + HMAP_HALF), 0, _hmap.get_height() - 1)
	return _hmap.get_pixel(px, pz).r


func _init() -> void:
	_run()


func _run() -> void:
	var ps: PackedScene = load(SRC)
	if ps == null:
		push_error("[合并] 加载失败: %s" % SRC)
		quit()
		return
	var root_node: Node3D = ps.instantiate()
	root.add_child(root_node)
	await process_frame
	# 天宫原始尺寸只有 0.91×0.245×1.0 米（微缩模型），放大 300 倍到 ~273×74×300 米
	root_node.scale = Vector3.ONE * SCALE
	await process_frame

	# 把「广场铺装」的中心挪到世界原点，否则玩家出生点会落在广场外面。
	# 广场在原始模型里偏左偏前，实测中心 (-72.7, 30.45)（已含 300 倍缩放）。
	var paving_center := Vector3.ZERO
	var paving_found := false
	for c in _walk(root_node):
		var mi := c as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		if String(mi.name).begins_with("Courtyard_paving"):
			var b: AABB = mi.global_transform * mi.get_aabb()
			paving_center = b.get_center()
			paving_found = true
			break
	if not paving_found:
		push_error("[合并] 找不到 Courtyard_paving，无法居中")
	else:
		root_node.global_position -= Vector3(paving_center.x, 0.0, paving_center.z)
		print("[合并] 广场中心 %s -> 原点" % paving_center)
		await process_frame

	if SNAP_TO_TERRAIN:
		_hmap = load(HEIGHTMAP)
		if _hmap == null:
			push_error("[合并] 读不到高度图，贴地对齐会全部按 0 处理")

	# 1) 收集：材质 -> [ [mesh, surface, transform] ]
	var groups: Dictionary = {}
	var meshes: Array = _walk(root_node)
	var total_tris: int = 0
	var skipped: int = 0
	var snapped: int = 0
	for n in meshes:
		if not (n is MeshInstance3D):
			continue
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			skipped += 1
			continue
		var xf: Transform3D = mi.global_transform

		# ---- 贴地：把物件底部对齐到高度图 ----
		if SNAP_TO_TERRAIN and _hmap != null:
			var nm0: String = mi.name
			var skip := nm0.begins_with("DesertTerrain") or nm0.begins_with("TerracedSand")
			if not skip and mi.mesh != null:
				var wbox: AABB = xf * mi.get_aabb()
				if wbox.size.y < SNAP_MAX_SIZE:
					var h: float = _terrain_h(wbox.get_center().x, wbox.get_center().z)
					var dy: float = h - wbox.position.y
					if absf(dy) > 0.05 and absf(dy) < SNAP_MAX_DY:
						xf = Transform3D(Basis(), Vector3(0.0, dy, 0.0)) * xf
						snapped += 1
		for s in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_active_material(s)
			if mat == null:
				mat = mi.mesh.surface_get_material(s)
			# 没有材质的表面直接丢掉：合并后无法给它指定材质，留着只是个白块
			if mat == null:
				skipped += 1
				continue
			var skip := false
			for bad in SKIP_MATERIAL:
				if String(mat.resource_name).begins_with(bad):
					skip = true
					break
			if skip:
				continue
			# 语义前缀：去掉尾部的 _001 这类编号
			var nm: String = mi.name
			var cut: int = nm.length() - 1
			while cut > 0 and (nm[cut] == "_" or (nm[cut] >= "0" and nm[cut] <= "9")):
				cut -= 1
			var sem: String = nm.substr(0, cut + 1) if GROUP_BY_NAME else "Part"

			var key: String = sem
			if key == "":
				key = "%s#%d" % [mat.get_class(), mat.get_instance_id()]
			if not groups.has(key):
				groups[key] = {"mat": mat, "parts": []}
			(groups[key]["parts"] as Array).append([mi.mesh, s, xf])
			total_tris += mi.mesh.surface_get_array_len(s) / 3

	print("[合并] 源 mesh %d 个，材质 %d 种，跳过 %d，三角形约 %d，贴地 %d 个" % [
		meshes.size(), groups.size(), skipped, total_tris, snapped])

	# 2) 合并
	var out_root := Node3D.new()
	out_root.name = "DesertMerged"
	var idx: int = 0
	for key in groups:
		var g: Dictionary = groups[key]
		var parts: Array = g["parts"]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p in parts:
			var m: Mesh = p[0]
			var s: int = p[1]
			var xf: Transform3D = p[2]
			st.append_from(m, s, xf)
		var arr: ArrayMesh = st.commit()
		if arr == null or arr.get_surface_count() == 0:
			continue
		# 存成二进制 .res 再引用：直接塞进 .tscn 会让场景文件变成 70MB 的文本
		var mpath: String = OUT_MESH % idx
		var serr: int = ResourceSaver.save(arr, mpath)
		if serr != OK:
			push_error("[合并] mesh 保存失败 %s: %d" % [mpath, serr])
			continue
		var mi := MeshInstance3D.new()
		# 节点名直接用语义，方便在检查器里认
		mi.name = String(key).replace(" ", "_")
		if mi.name == "":
			mi.name = "Part_%02d" % idx
		mi.mesh = load(mpath)
		mi.material_override = g["mat"]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out_root.add_child(mi)
		# ⚠️ 必须设 owner，否则 PackedScene.pack 只打包根节点，子节点全丢 ——
		# 表现是保存出来的 .tscn 只有几十个字节。
		mi.owner = out_root
		idx += 1
		print("  %-28s 合并 %4d 段" % [mi.name, parts.size()])

	print("[合并] 输出 %d 个 MeshInstance3D（每个都是一个能单独隐藏/移动的语义组）" % idx)

	# 3) 存成场景
	var packed := PackedScene.new()
	packed.pack(out_root)
	var err: int = ResourceSaver.save(packed, OUT_SCENE)
	if err != OK:
		push_error("[合并] 保存失败: %d" % err)
	else:
		print("[合并] 已保存 %s" % OUT_SCENE)
	quit()


func _walk(n: Node) -> Array:
	var out: Array = [n]
	for c in n.get_children():
		out.append_array(_walk(c))
	return out
