extends RefCounted
## 地形高度场：把 TerraBrush 的高度图拷到 CPU，之后纯查表 + 双线性插值。
##
## 【为什么不用 terrain.getHeightAtPosition()】
##   1. 它是 **1 m 最近邻** —— 实测同一米内数值完全不变，跨过一米突然跳 0.575 m。
##      地形最大坡度 41°，敌人走在坡上身体每米跳半个身位，看起来就是一顿一顿地卡住。
##      而地形渲染出来的面是 GPU 线性过滤插值的平滑面 —— 算的和看到的不是同一个东西。
##   2. 每帧 240 只 × 2 次 = 480 次跨语言调用（约 0.29 ms），和纯内存查表**一样快**，
##      所以插值这层等于白送。
##   3. 地图变大不影响每帧代价：查表是 O(1)，只涨内存（512 m 图 = 1 MB）。
##
## 【数据格式（实测）】
##   res://terrainBrush相关/Heightmap_0_0.res
##   class = Image   格式 = **RGF**（两通道 float32）  256×256  文件 524678 字节。
##   R 通道的值**直接就是米**，不需要乘任何系数；G 是洞穴 mask。
##   地形以中心为原点：纹素坐标 = (世界坐标 + zonesSize/2) / cellSize - 0.5
##
## 【⚠️ 只用一条路径】
##   build() 失败就 push_error 并不再计算；height_at() 不做第二套兜底。
##   地形是本项目的硬依赖（见 memory：出生点必须在碰撞面之上，地形必须每帧采样）。

## 高度图文件名格式：Heightmap_<zoneX>_<zoneY>.res
const HEIGHT_FILE_FMT := "Heightmap_%d_%d.res"

var _h: PackedFloat32Array = PackedFloat32Array()
var _nx: int = 0
var _nz: int = 0
## 1 纹素 = 多少米。
## ⚠️ **不是 zonesSize/zonesSize** —— TerraBrush 的 shader 里用的是
## fixedZonesSize = ZonesSize - 1（255），256 个纹素摊到 255 米上。
var _cell: float = 1.0
## 表的最左/最上纹素对应的世界坐标（纹素**中心**）
var _world_min_x: float = 0.0
var _world_min_z: float = 0.0


func build(terrain: Node) -> void:
	var dir: String = String(terrain.get_dataPath())
	var zones_size: int = int(terrain.get_zonesSize())

	# ---- 找出所有 zone 的坐标范围 ----
	var zones_res = terrain.get("terrainZones")
	if zones_res == null:
		push_error("[地形高度场] terrainZones 为空")
		return
	var zones: Array = zones_res.get("zones")
	if zones.is_empty():
		push_error("[地形高度场] 没有任何 zone")
		return

	var min_zx := 9999
	var max_zx := -9999
	var min_zy := 9999
	var max_zy := -9999
	for z in zones:
		var p: Vector2i = z.get("zonePosition")
		min_zx = mini(min_zx, p.x); max_zx = maxi(max_zx, p.x)
		min_zy = mini(min_zy, p.y); max_zy = maxi(max_zy, p.y)
	var cnt_x := max_zx - min_zx + 1
	var cnt_z := max_zy - min_zy + 1

	# ---- 先读一张拿到单 zone 分辨率 ----
	var first_path: String = dir.path_join(HEIGHT_FILE_FMT % [min_zx, min_zy])
	var first_img: Image = load(first_path)
	if first_img == null:
		push_error("[地形高度场] 读不到 %s" % first_path)
		return
	if first_img.get_format() != Image.FORMAT_RGF:
		push_error("[地形高度场] %s 格式是 %d，预期 RGF（两通道 float32）" % [
			first_path, first_img.get_format()])
		return

	var zone_w: int = first_img.get_width()
	var zone_h: int = first_img.get_height()
	_nx = zone_w * cnt_x
	_nz = zone_h * cnt_z

	# 每 zone 的实际世界跨度：TerraBrush 用 zonesSize - 1（纹素中心和边缘的差）
	var zone_span: float = float(zones_size - 1)
	_cell = zone_span / float(zone_w)
	_world_min_x = -zone_span * 0.5 + float(min_zx) * zone_span
	_world_min_z = -zone_span * 0.5 + float(min_zy) * zone_span

	_h.resize(_nx * _nz)

	# ---- 逐 zone 把高度填进大表 ----
	var filled := 0
	for z in zones:
		var zp: Vector2i = z.get("zonePosition")
		var path: String = dir.path_join(HEIGHT_FILE_FMT % [zp.x, zp.y])
		var img: Image = load(path)
		if img == null:
			push_error("[地形高度场] zone(%d,%d) 读不到 %s" % [zp.x, zp.y, path])
			continue
		if img.get_width() != zone_w or img.get_height() != zone_h:
			push_error("[地形高度场] zone(%d,%d) 尺寸不一致：%dx%d vs %dx%d" % [
				zp.x, zp.y, img.get_width(), img.get_height(), zone_w, zone_h])
			continue
		# RGF = 每像素 2 通道 × float32 = 8 字节，R（高度）在偏移 0
		var raw: PackedByteArray = img.get_data()
		var ox: int = (zp.x - min_zx) * zone_w
		var oz: int = (zp.y - min_zy) * zone_h
		for y in zone_h:
			var src_row: int = y * zone_w
			var dst_row: int = (oz + y) * _nx + ox
			for x in zone_w:
				_h[dst_row + x] = raw.decode_float((src_row + x) * 8)
		filled += 1

	print("[地形高度场] %d 个 zone 拼成 %d×%d 表，每纹素 %.4f 米，原点 (%.1f, %.1f)" % [
		filled, _nx, _nz, _cell, _world_min_x, _world_min_z])


## 世界坐标 -> 地面高度（米）。双线性插值，边界 clamp 到边缘纹素。
## 这就是地形实际渲染出来的那一面 —— GPU 线性过滤做的是一模一样的事。
func height_at(x: float, z: float) -> float:
	if _nx == 0:
		return 0.0
	# 纹素坐标：纹素中心在整数位置上，所以减 0.5
	var fx: float = (x - _world_min_x) / _cell - 0.5
	var fz: float = (z - _world_min_z) / _cell - 0.5
	var ix: int = int(floor(fx))
	var iz: int = int(floor(fz))
	var tx: float = fx - float(ix)
	var tz: float = fz - float(iz)
	var x1: int = mini(ix + 1, _nx - 1)
	var z1: int = mini(iz + 1, _nz - 1)
	ix = clampi(ix, 0, _nx - 1)
	iz = clampi(iz, 0, _nz - 1)
	var r0: int = iz * _nx
	var r1: int = z1 * _nx
	var h00: float = _h[r0 + ix]
	var h10: float = _h[r0 + x1]
	var h01: float = _h[r1 + ix]
	var h11: float = _h[r1 + x1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


## 地形被**局部**改动后，把一块纹素矩形重新读一遍。
## img 传 TerraBrush 里那张已经改好的高度图；区域用纹素下标给（含两端）。
##
## 【为什么不整表重建】
##   build() 是 65536 次 decode_float，改一次地形就重来一遍太重。
##   而一次改地形通常只碰几百个纹素，读这几百个就够。
##
## 【改完地形一定要调这个】
##   本表是 CPU 快照，不会自己跟着 TerraBrush 的高度图变。不调的话，
##   地形已经抬起来了，敌人和相机还按旧高度算 —— 表现为敌人悬空、相机穿地。
func patch_rect(img: Image, ix0: int, iz0: int, ix1: int, iz1: int) -> void:
	if _nx == 0:
		push_error("[地形高度场] 还没 build() -> 无法打补丁")
		return
	if img.get_width() != _nx or img.get_height() != _nz:
		push_error("[地形高度场] 补丁图 %s 和本表 %dx%d 尺寸不一致" % [
			img.get_size(), _nx, _nz])
		return
	var raw: PackedByteArray = img.get_data()
	var x0: int = clampi(ix0, 0, _nx - 1)
	var x1: int = clampi(ix1, 0, _nx - 1)
	var z0: int = clampi(iz0, 0, _nz - 1)
	var z1: int = clampi(iz1, 0, _nz - 1)
	for iz in range(z0, z1 + 1):
		var row: int = iz * _nx
		for ix in range(x0, x1 + 1):
			_h[row + ix] = raw.decode_float((row + ix) * 8)
