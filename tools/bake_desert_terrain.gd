extends SceneTree
## 用沙漠场景的沙丘高度重写 TerraBrush 的高度图。
##
## 数据流：
##   desert_merged.tscn 的地面三角形 → 重心插值栅格化到 256×256 → 写进
##   terrainBrush相关/Heightmap_0_0.res 的 R 通道（那是一个普通 Image，
##   格式 RGF，R = 世界 Y，G 空着没用）。
##
## 边缘要过渡回原来高度，否则地形在采样边界上会有一道断崖。
##
## 跑法：godot --headless --path . --script tools/bake_desert_terrain.gd
## 跑完必须重启游戏才生效（地形数据在启动时读）。

## 必须读**原始 glb**：desert_deco.tscn 里地面 mesh 已经被删了，采不到高度。
const SRC := "res://场景/沙漠/desert-scene.glb"
const GROUND_MATS := ["OchreSand", "DryRiver"]
const TARGET := "res://terrainBrush相关/Heightmap_0_0.res"
const N := 256
## 采样半径。实测 TerraBrush 的 zone 是 ZonesSize=256 米、高度图 256×256，
## 即 **1 米/像素、世界范围 [-128,128]**。
## 之前按 0.5 米/像素烘过一次，地形被放大两倍 —— 这是「新地形跑到别处」的原因。
const HALF := 128.0
## 边缘多少米内过渡回原高度。太小会在边界拉出接近垂直的墙，
## 法线水平之后 toon 光照会整片变黑 —— 实测 10 米不够，改 24。
const FEATHER := 20.0
## 新地形整体下移量。沙漠沙丘原始高度 0~19 米，而旧地形是 -14~1.6，
## 不下移的话边缘过渡要吃掉 30 米落差，坡度直接崩。
const HEIGHT_OFFSET := 0.0
## 填洞之后再做几轮 3×3 平滑。低多边形三角形很大，栅格化出来的边界会有锯齿尖峰，
## 单个像素 8 米的高差就够把法线顶翻。
## 平滑轮数。太多会把沙丘磨平成饼（物件贴合也变差），
## 太少会让高度图的 1 米格采样噪声变成地形折角。
## 2 是实测下来「沙丘形状」和「表面干净」的平衡点。
const SMOOTH_PASSES := 2

func _init():
	_run()

func _run() -> void:
	var orig: Image = load(TARGET)
	if orig == null:
		push_error("[烘焙] 读不到 %s" % TARGET)
		quit(); return
	if orig.get_width() != N or orig.get_height() != N:
		push_error("[烘焙] 尺寸不是 %dx%d，实际 %dx%d" % [N, N, orig.get_width(), orig.get_height()])
		quit(); return

	# 1) 采样
	var cell: float = (HALF * 2.0) / float(N)
	var sum := PackedFloat32Array(); sum.resize(N * N)
	var cnt := PackedInt32Array(); cnt.resize(N * N)

	var ps: PackedScene = load(SRC)
	if ps == null:
		push_error("[烘焙] 加载失败: %s" % SRC)
		quit()
		return
	var root_node: Node3D = ps.instantiate()
	root.add_child(root_node)
	await process_frame

	var t0 := Time.get_ticks_msec()
	var tris := 0
	for c in root_node.get_children():
		var mi := c as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		# ⚠️ 材质必须在 **surface 层级**取。glb 导入的材质挂在 mesh 的 surface 上，
		#    `material_override` 是 null —— 按 override 判断会一个地面都找不到（实测 0 个三角形）。
		for s in range(mi.mesh.get_surface_count()):
			var mat: Material = mi.get_active_material(s)
			if mat == null: continue
			var mname := String(mat.resource_name)
			var is_ground := false
			for g in GROUND_MATS:
				if mname.begins_with(g): is_ground = true
			if not is_ground: continue
			var arr := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = arr[ArrayMesh.ARRAY_VERTEX]
			tris += v.size() / 3
			for i in range(0, v.size() - 2, 3):
				_raster(v[i], v[i+1], v[i+2], sum, cnt, cell)

	# 2) 填洞
	var hmap := PackedFloat32Array(); hmap.resize(N * N)
	var known := PackedByteArray(); known.resize(N * N)
	for k in range(N * N):
		if cnt[k] > 0:
			hmap[k] = sum[k] / float(cnt[k])
			known[k] = 1
	for pass_i in range(80):
		var changed := 0
		for y in range(N):
			for x in range(N):
				var k: int = y * N + x
				if known[k] == 1: continue
				var acc := 0.0
				var n := 0
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						var nx: int = x + int(dx)
						var ny: int = y + int(dy)
						if nx < 0 or nx >= N or ny < 0 or ny >= N: continue
						if known[ny * N + nx] == 1:
							acc += hmap[ny * N + nx]
							n += 1
				if n > 0:
					sum[k] = acc / float(n)
		for y in range(N):
			for x in range(N):
				var k2: int = y * N + x
				if known[k2] == 0 and sum[k2] != 0.0:
					hmap[k2] = sum[k2]
					known[k2] = 1
					changed += 1
		if changed == 0: break

	# 3) 平滑（只对已知格子做，避免把空洞又搅乱）
	for pass_i in range(SMOOTH_PASSES):
		var tmp := hmap.duplicate()
		for y in range(1, N - 1):
			for x in range(1, N - 1):
				var k: int = y * N + x
				if known[k] == 0: continue
				var acc := 0.0
				var n := 0
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						var kk: int = (y + int(dy)) * N + (x + int(dx))
						if known[kk] == 1:
							acc += hmap[kk]
							n += 1
				if n > 0: tmp[k] = acc / float(n)
		hmap = tmp

	# 4) 写入 + 边缘羽化
	var out: Image = orig.duplicate()
	var mn := 1e9; var mx := -1e9
	var feather_cells: float = FEATHER / cell
	for y in range(N):
		for x in range(N):
			var k: int = y * N + x
			if known[k] == 0: continue
			var wx: float = (float(x) + 0.5) * cell - HALF
			var wz: float = (float(y) + 0.5) * cell - HALF
			# 到边缘的距离（格数）
			var edge: float = minf(minf(float(x), float(N - 1 - x)), minf(float(y), float(N - 1 - y)))
			var t: float = clampf(edge / maxf(feather_cells, 1.0), 0.0, 1.0)
			var old_h: float = orig.get_pixel(x, y).r
			var h: float = lerpf(old_h, hmap[k] + HEIGHT_OFFSET, t)
			out.set_pixel(x, y, Color(h, orig.get_pixel(x, y).g, 0.0, 1.0))
			mn = minf(mn, h); mx = maxf(mx, h)

	if tris == 0:
		push_error("[烘焙] 一个地面三角形都没采到，拒绝写入（会把地形写成垃圾值）")
		quit()
		return

	var err := ResourceSaver.save(out, TARGET)
	if err != OK:
		push_error("[烘焙] 保存失败: %d" % err)
	else:
		print("[烘焙] 完成：地面三角形 %d，耗时 %d ms，新高度 %.2f .. %.2f" % [
			tris, Time.get_ticks_msec() - t0, mn, mx])
		print("[烘焙] 已写入 %s —— **重启游戏生效**" % TARGET)
	quit()

func _raster(a: Vector3, b: Vector3, c: Vector3, sum: PackedFloat32Array, cnt: PackedInt32Array, cell: float) -> void:
	if maxf(a.x, maxf(b.x, c.x)) < -HALF or minf(a.x, minf(b.x, c.x)) > HALF: return
	if maxf(a.z, maxf(b.z, c.z)) < -HALF or minf(a.z, minf(b.z, c.z)) > HALF: return
	var x0: int = clampi(int((minf(a.x, minf(b.x, c.x)) + HALF) / cell), 0, N - 1)
	var x1: int = clampi(int((maxf(a.x, maxf(b.x, c.x)) + HALF) / cell), 0, N - 1)
	var y0: int = clampi(int((minf(a.z, minf(b.z, c.z)) + HALF) / cell), 0, N - 1)
	var y1: int = clampi(int((maxf(a.z, maxf(b.z, c.z)) + HALF) / cell), 0, N - 1)
	if (x1 - x0) > 120 or (y1 - y0) > 120: return
	var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
	if absf(d) < 1e-9: return
	var inv := 1.0 / d
	for y in range(y0, y1 + 1):
		var pz: float = (float(y) + 0.5) * cell - HALF
		for x in range(x0, x1 + 1):
			var px: float = (float(x) + 0.5) * cell - HALF
			var l1: float = ((b.z - c.z) * (px - c.x) + (c.x - b.x) * (pz - c.z)) * inv
			var l2: float = ((c.z - a.z) * (px - c.x) + (a.x - c.x) * (pz - c.z)) * inv
			var l3: float = 1.0 - l1 - l2
			if l1 < -0.001 or l2 < -0.001 or l3 < -0.001: continue
			var k: int = y * N + x
			sum[k] += a.y * l1 + b.y * l2 + c.y * l3
			cnt[k] += 1
