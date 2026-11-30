extends Node
## 地形修改接口 —— 运行时改 TerraBrush 地形的唯一入口。
##
## 【为什么不调 onUpdateTerrainSettings()】
##   那是**整块重建**：所有 LOD chunk 网格 + 高度图贴图 + 植被/物件全部重刷。
##   实测 400~470 ms，主线程同步调用，等于一帧卡死 0.42 秒，而且和改动面积无关
##   （改 197 个纹素和改 65536 个纹素一样慢）。战斗中根本用不了。
##
## 【实际走的三条通道，各管一层，缺一不可】
##   1. ZoneResource.set_heightMapImage(img)   TerraBrush 的数据层，让它和我们这份对齐
##   2. Texture2DArray.update_layer(img, 0)    视觉：clipmap 顶点着色器直接采样这张图
##                                            （vertex.y = texture(HeightmapTextures, uv).r）
##   3. HeightMapShape3D.map_data = md          物理：碰撞形状是独立数据，不会自己跟着变
##   合计约 2 ms —— 比整块重建快 180 倍，可以做到每帧改。
##
## 【为什么物理必须自己写】
##   onTerrainCollisionUpdated() 单调用无效（0.01 ms 但数据不变）：它只消费
##   onUpdateTerrainSettings() 留下的脏标记。绕开重建后没人留标记，只能自己写 map_data。
##
## 【坐标】
##   高度图 256×256、zonesSize=256 -> 1 纹素 = 1 米，地形以中心为原点。
##   map_data 与 Image 的行列**完全一致**：index = z * 256 + x，行优先，不用翻转。
##   纹素中心对应世界坐标 ix + 0.5 - zonesSize/2。
##
## 【坡度红线】
##   clipmap 的顶点位移在陡壁上撑不住：实测 ≤25° 干净、37° 斜坡侧面发黑、48° 大片纯黑。
##   平滑圆顶的最大斜率 ≈ 1.5 × 高度 / 半径，超了就 push_warning 而不是悄悄削平
##   —— 要改就改参数，不能让它偷偷变形。

## 着色器里高度图纹理数组的参数名（见 clipmap_shader_include.gdshaderinc）
const HEIGHT_TEX_PARAM := "HeightmapTextures"

## 坡度上限（tan 值，0.40 ≈ 22°）
const MAX_SLOPE_TAN: float = 0.40

var _terrain: Node = null
var _zone: Resource = null
## 当前高度图。**这是 TerraBrush 持有的同一个对象**，就地改。
var _img: Image = null
## 原始快照，restore() 用。⚠️ 绝不能传给 set_heightMapImage —— 它是按引用保存的，
## 传进去就被 TerraBrush 持有，之后我们改 _img 会把它一起改坏（踩过）。
var _orig: Image = null
## 碰撞形状的高度镜像，索引和 Image 一致
var _md: PackedFloat32Array = PackedFloat32Array()
var _tex: Texture2DArray = null
var _shape: HeightMapShape3D = null

var _w: int = 0
var _h: int = 0
## 1 纹素 = 多少米。当前 zonesSize=256 / 256 纹素 = 1.0
var _cell: float = 1.0
## zonesSize / 2：世界坐标 -> 纹素坐标的偏移
var _origin: float = 0.0
## 需要同步 CPU 高度场的系统（玩家 / 敌人管理器）
var _watchers: Array = []
## 引用是否已取到。⚠️ 不能只在 setup() 里取：那时 TerraBrush 的 clipmap 子节点
## 还没建出来（arena._ready() 早于它），取到的会是 null。所以放到第一次用到时取。
var _resolved: bool = false


# ---------------- 装配 ----------------

## 注入地形。必须在任何修改方法之前调用。
func setup(terrain: Node) -> void:
	_terrain = terrain
	var zones_size: float = float(terrain.get_zonesSize())
	_origin = zones_size * 0.5

	var zones: Resource = terrain.get_terrainZones()
	if zones == null:
		push_error("[地形修改] get_terrainZones() 返回 null -> 无法改地形")
		return
	var list: Array = zones.get_zones()
	if list.is_empty():
		push_error("[地形修改] 地形没有 zone -> 无法改地形")
		return
	_zone = list[0]

	_img = _zone.get_heightMapImage()
	if _img == null:
		push_error("[地形修改] get_heightMapImage() 返回 null -> 无法改地形")
		return
	_w = _img.get_width()
	_h = _img.get_height()
	_cell = zones_size / float(_w)
	_orig = _img.duplicate()


## 注册"改完地形要跟着同步高度场"的系统。
## 目标必须实现 patch_ground(img, ix0, iz0, ix1, iz1)。
func watch(node: Node) -> void:
	if not node.has_method("patch_ground"):
		push_error("[地形修改] %s 没有 patch_ground() -> 改完地形它会站在旧高度上" % node.name)
		return
	_watchers.append(node)


## 从地形子树里取 HeightmapTextures 和 HeightMapShape3D。
## 正常情况下第一次改地形时会自动调，不需要手动调。
## ⚠️ TerraBrush 一旦重建（onUpdateTerrainSettings / 切 LOD / 加 zone），
##    这两个引用会失效，那种情况下把 _resolved 置回 false 让它重取。
func resolve_refs() -> void:
	_tex = null
	_shape = null

	_find_texture(_terrain)
	if _tex == null:
		push_error("[地形修改] 找不到 %s 纹理数组 -> 视觉不会更新" % HEIGHT_TEX_PARAM)

	var body: Node = _terrain.getTerrainCollider()
	if body == null:
		push_error("[地形修改] getTerrainCollider() 返回 null -> 碰撞不会更新")
	else:
		for c in body.get_children():
			if c is CollisionShape3D:
				var sh: Shape3D = (c as CollisionShape3D).shape
				if sh is HeightMapShape3D:
					_shape = sh as HeightMapShape3D
					break
	if _shape == null:
		push_error("[地形修改] 找不到 HeightMapShape3D -> 碰撞不会更新")
		return
	_md = _shape.map_data
	_resolved = true


# ---------------- 修改 ----------------

## 圆形起伏：center 周围 radius 米内按平滑圆顶抬升 delta 米。
## delta 为负就是压下去。半径按米给（1 纹素 = 1 米）。
func shift_circle(center: Vector3, radius: float, delta: float) -> void:
	if not _ok(radius):
		return
	_warn_slope(absf(delta), radius)

	var r2: float = radius * radius
	var ix0: int = clampi(_texel(center.x - radius), 0, _w - 1)
	var ix1: int = clampi(_texel(center.x + radius), 0, _w - 1)
	var iz0: int = clampi(_texel(center.z - radius), 0, _h - 1)
	var iz1: int = clampi(_texel(center.z + radius), 0, _h - 1)

	for iz in range(iz0, iz1 + 1):
		var dz: float = _world_z(iz) - center.z
		for ix in range(ix0, ix1 + 1):
			var dx: float = _world_x(ix) - center.x
			var d2: float = dx * dx + dz * dz
			if d2 > r2:
				continue
			var f: float = 1.0 - smoothstep(0.0, radius, sqrt(d2))
			_add_at(ix, iz, delta * f)
	_push(ix0, iz0, ix1, iz1)


## 线状起伏：从 from 沿 dir 走 length 米，两侧 half_width 米内平滑抬起 delta 米。
## delta 为负就是沟壑。两端是圆头，整体是个胶囊形。
func shift_strip(from: Vector3, dir: Vector3, length: float, half_width: float, delta: float) -> void:
	if not _ok(half_width):
		return
	var d: Vector3 = Vector3(dir.x, 0.0, dir.z)
	if d.length() < 0.001:
		push_error("[地形修改] shift_strip 的方向是竖直的 -> 地面上没有走向")
		return
	d = d.normalized()
	_warn_slope(absf(delta), half_width)

	var ax: float = from.x
	var az: float = from.z
	var bx: float = ax + d.x * length
	var bz: float = az + d.z * length
	var hw2: float = half_width * half_width

	var ix0: int = clampi(_texel(minf(ax, bx) - half_width), 0, _w - 1)
	var ix1: int = clampi(_texel(maxf(ax, bx) + half_width), 0, _w - 1)
	var iz0: int = clampi(_texel(minf(az, bz) - half_width), 0, _h - 1)
	var iz1: int = clampi(_texel(maxf(az, bz) + half_width), 0, _h - 1)

	for iz in range(iz0, iz1 + 1):
		var pz: float = _world_z(iz)
		for ix in range(ix0, ix1 + 1):
			var px: float = _world_x(ix)
			var d2: float = _seg_dist2(px, pz, ax, az, bx, bz)
			if d2 > hw2:
				continue
			var f: float = 1.0 - smoothstep(0.0, half_width, sqrt(d2))
			_add_at(ix, iz, delta * f)
	_push(ix0, iz0, ix1, iz1)


## 削平：把 center 周围 radius 米内压向中心当前的高度。
## 内圈 70% 完全压平，外圈 30% 做过渡带 —— 不给过渡带就是一圈垂直陡壁。
func flatten_circle(center: Vector3, radius: float) -> void:
	if not _ok(radius):
		return
	var tx: int = clampi(_texel(center.x), 0, _w - 1)
	var tz: int = clampi(_texel(center.z), 0, _h - 1)
	var target: float = _md[tz * _w + tx]

	var r2: float = radius * radius
	var inner: float = radius * 0.7
	var ix0: int = clampi(_texel(center.x - radius), 0, _w - 1)
	var ix1: int = clampi(_texel(center.x + radius), 0, _w - 1)
	var iz0: int = clampi(_texel(center.z - radius), 0, _h - 1)
	var iz1: int = clampi(_texel(center.z + radius), 0, _h - 1)

	var worst: float = 0.0
	for iz in range(iz0, iz1 + 1):
		var dz: float = _world_z(iz) - center.z
		for ix in range(ix0, ix1 + 1):
			var dx: float = _world_x(ix) - center.x
			var d2: float = dx * dx + dz * dz
			if d2 > r2:
				continue
			var f: float = 1.0 - smoothstep(inner, radius, sqrt(d2))
			var i: int = iz * _w + ix
			var old: float = _md[i]
			worst = maxf(worst, absf(target - old) * (1.0 if f > 0.0 else 0.0))
			_set_at(ix, iz, lerpf(old, target, f))
	_push(ix0, iz0, ix1, iz1)

	if worst > 0.0:
		_warn_slope(worst, maxf(radius - inner, 1.0))


## 复原成进入游戏时的高度。用于测试，正式玩法里不该暴露。
func restore() -> void:
	if not _ok(1.0):
		return
	_img.copy_from(_orig)
	var raw: PackedByteArray = _orig.get_data()
	for i in range(_w * _h):
		_md[i] = raw.decode_float(i * 8)
	_push(0, 0, _w - 1, _h - 1)


# ---------------- 查询 ----------------

## 当前地形在 (x, z) 的高度（米）。双线性插值，和渲染出来的那一面一致。
## 没就绪时返回 NAN 并报错 —— 不给默认值，免得调用方拿着假数据继续算。
func height_at(x: float, z: float) -> float:
	if not _ensure():
		return NAN
	var fx: float = (x + _origin) / _cell - 0.5
	var fz: float = (z + _origin) / _cell - 0.5
	var ix: int = int(floor(fx))
	var iz: int = int(floor(fz))
	var rx: float = fx - float(ix)
	var rz: float = fz - float(iz)
	var x1: int = mini(ix + 1, _w - 1)
	var z1: int = mini(iz + 1, _h - 1)
	ix = clampi(ix, 0, _w - 1)
	iz = clampi(iz, 0, _h - 1)
	var r0: int = iz * _w
	var r1: int = z1 * _w
	return lerpf(
		lerpf(_md[r0 + ix], _md[r0 + x1], rx),
		lerpf(_md[r1 + ix], _md[r1 + x1], rx), rz)


# ---------------- 内部 ----------------

## 三条通道一起推。这是唯一真正生效的地方，所有修改方法最后都走这里。
func _push(ix0: int, iz0: int, ix1: int, iz1: int) -> void:
	_zone.set_heightMapImage(_img)
	_tex.update_layer(_img, 0)
	_shape.map_data = _md
	for n in _watchers:
		n.patch_ground(_img, ix0, iz0, ix1, iz1)


## 是否已装配好。第一次用到时才去取纹理/碰撞形状引用。
func _ensure() -> bool:
	if _img == null:
		push_error("[地形修改] 还没 setup() -> 无法改地形")
		return false
	if not _resolved:
		resolve_refs()
	return _tex != null and _shape != null


func _ok(radius: float) -> bool:
	if not _ensure():
		return false
	if radius <= 0.0:
		push_error("[地形修改] 半径必须 > 0（收到 %f）" % radius)
		return false
	return true


## 世界坐标 -> 纹素下标（取最近纹素中心）
func _texel(w: float) -> int:
	return int(round((w + _origin) / _cell - 0.5))


## 纹素下标 -> 世界坐标（纹素中心）
func _world_x(ix: int) -> float:
	return (float(ix) + 0.5) * _cell - _origin


func _world_z(iz: int) -> float:
	return (float(iz) + 0.5) * _cell - _origin


## 同时改镜像和高度图。两者必须一起动，只改一边就说明有人绕过了接口。
func _add_at(ix: int, iz: int, amount: float) -> void:
	var i: int = iz * _w + ix
	_set_at(ix, iz, _md[i] + amount)


func _set_at(ix: int, iz: int, value: float) -> void:
	_md[iz * _w + ix] = value
	var c: Color = _img.get_pixel(ix, iz)
	_img.set_pixel(ix, iz, Color(value, c.g, c.b, c.a))


## 点到线段的距离平方（线段端点 ax,az -> bx,bz）
func _seg_dist2(px: float, pz: float, ax: float, az: float, bx: float, bz: float) -> float:
	var vx: float = bx - ax
	var vz: float = bz - az
	var len2: float = vx * vx + vz * vz
	var t: float = 0.0
	if len2 > 0.000001:
		t = clampf(((px - ax) * vx + (pz - az) * vz) / len2, 0.0, 1.0)
	var dx: float = px - (ax + vx * t)
	var dz: float = pz - (az + vz * t)
	return dx * dx + dz * dz


func _find_texture(n: Node) -> void:
	if _tex != null:
		return
	for c in n.get_children():
		if c is MeshInstance3D:
			var mi: MeshInstance3D = c as MeshInstance3D
			var m: Material = mi.material_override
			if m == null:
				m = mi.get_surface_override_material(0)
			if m == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
				m = mi.mesh.surface_get_material(0)
			if m is ShaderMaterial:
				var v: Variant = (m as ShaderMaterial).get_shader_parameter(HEIGHT_TEX_PARAM)
				if v is Texture2DArray:
					_tex = v as Texture2DArray
					return
		_find_texture(c)


## 坡度超红线只警告不修正 —— 参数该由调用方负责，接口不替它偷偷改形状。
func _warn_slope(delta: float, run: float) -> void:
	if run <= 0.0:
		return
	var tan_v: float = 1.5 * delta / run
	if tan_v > MAX_SLOPE_TAN:
		push_warning("[地形修改] 坡度 %.0f° 超过 %.0f° 红线 -> 陡壁会出黑面（高度 %.2f / 过渡 %.2f）" % [
			rad_to_deg(atan(tan_v)), rad_to_deg(atan(MAX_SLOPE_TAN)), delta, run])
