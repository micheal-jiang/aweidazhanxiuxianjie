class_name MapBounds
extends RefCounted
## 地图边界。所有"把东西夹回场地内"的逻辑都读这里，不要在各自文件里写死。
##
## 地图是 2×2 个 256 米的 zone，TerraBrush 的 zone 坐标从 (0,0) 往 +x/+z 排，
## 所以世界范围是 [-127.5, 382.5]，**中心不在原点**，在 (127.5, 127.5)。
##
## 换地图（改 zone 数量/排布）时只改这里。

## 地图中心（XZ 平面）
const CENTER := Vector2(127.5, 127.5)

## 活动半径。zone 总宽 510 米，半径最大 255，留 15 米余量
const RADIUS: float = 240.0

## 出生点（XZ）。y 由 snap_to_ground 修正
const SPAWN := Vector2(127.5, 127.5)


## 把一个 XZ 坐标夹回活动范围。返回夹后的 Vector2
static func clamp_xz(x: float, z: float) -> Vector2:
	var v := Vector2(x, z) - CENTER
	if v.length() > RADIUS:
		v = v.limit_length(RADIUS)
	return v + CENTER


## 这个点是否在活动范围内
static func inside(x: float, z: float) -> bool:
	return (Vector2(x, z) - CENTER).length() <= RADIUS
