extends RefCounted
## 均匀网格（XZ 平面）：用于敌人分离、锥形查询、命中查询的邻域加速
## 用法：var g = load("res://scripts/core/spatial_grid.gd").new(4.0)

var cell: float = 4.0
var _buckets: Dictionary = {}


func _init(cell_size: float = 4.0) -> void:
	cell = maxf(cell_size, 0.5)


func clear() -> void:
	_buckets.clear()


func insert(idx: int, x: float, z: float) -> void:
	var k := Vector2i(int(floor(x / cell)), int(floor(z / cell)))
	# 注意：Dictionary.get() 键缺失时返回 Nil，不能直接赋给静态类型 Array 的变量
	# （会报 Trying to assign value of type 'Nil' to a variable of type 'Array'）。
	# 先存一个空数组，再取出来用，类型才是确定的。
	if not _buckets.has(k):
		_buckets[k] = []
	var arr: Array = _buckets[k]
	arr.append(idx)


## 收集 3x3 邻格内的所有索引到 out（out 会被清空）
func query(x: float, z: float, out: Array) -> void:
	out.clear()
	var cx := int(floor(x / cell))
	var cz := int(floor(z / cell))
	for ox in range(-1, 2):
		for oz in range(-1, 2):
			var ck := Vector2i(cx + ox, cz + oz)
			if not _buckets.has(ck):
				continue
			var arr: Array = _buckets[ck]
			out.append_array(arr)
