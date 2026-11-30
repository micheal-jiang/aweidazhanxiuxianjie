extends Node3D
## 灵石掉落与拾取
## 敌人死亡时由 EnemyManager 回调 drop_exp() 生成灵石；
## 灵石生成后**立刻锁定玩家并飞过去**，碰到就自动进经验 —— 玩家不需要走过去捡。
##
## 设计：灵石是轻量 MeshInstance3D（八面体 + 自发光），全部走对象池
##      生命周期：spawn -> 直线飘向玩家 -> 触碰 -> 回收 + add_exp
##
## ⚠️ 没有"拾取范围"这个概念：灵石生成即起飞，玩家不需要走过去。
##    Progression 里的 pickup_range 属性和词条「感应」已一并删除，不要加回来。

const MAX_PICKUPS: int = 192
const POOL_WARM: int = 64
const ATTRACT_SPEED: float = 14.0      # 吸取飞行速度
const PICK_RADIUS: float = 0.55         # 触碰判定半径
const LIFETIME: float = 30.0            # 未拾取超时回收

@export var exp_per_pickup: float = 2.0

var _items: Array = []                  # 活跃掉落：{node, x, y, z, t, amount, kind}
var _free: Array = []                   # 空闲节点池
var _mesh: Mesh
var _mat: StandardMaterial3D
var _mat_chest: StandardMaterial3D
var _player: Node3D = null
var _progression: Node = null
## 宝箱被捡起时回调：func(rarity: String)。由 arena 注入（给一件随机道具）。
var _chest_handler: Callable = Callable()


func _ready() -> void:
	_mesh = _make_mesh()
	_mat = _make_material()
	_mat_chest = _make_chest_material()
	for i in range(POOL_WARM):
		_free.append(_new_item_node())


func setup(player: Node3D, prog: Node) -> void:
	_player = player
	_progression = prog


func set_chest_handler(cb: Callable) -> void:
	_chest_handler = cb


func _make_mesh() -> Mesh:
	# 八面体：菱形灵石
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.0, 0.22, 0.0)
	var bot := Vector3(0.0, -0.22, 0.0)
	var ring := [
		Vector3(0.14, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.14),
		Vector3(-0.14, 0.0, 0.0),
		Vector3(0.0, 0.0, -0.14),
	]
	for i in range(4):
		var a: Vector3 = ring[i]
		var b: Vector3 = ring[(i + 1) % 4]
		st.add_vertex(top); st.add_vertex(a); st.add_vertex(b)
		st.add_vertex(bot); st.add_vertex(b); st.add_vertex(a)
	st.generate_normals()
	return st.commit()


func _make_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.35, 0.85, 1.0)
	m.emission_enabled = true
	m.emission = Color(0.35, 0.85, 1.0)
	m.emission_energy_multiplier = 2.2
	return m


## 宝箱：金红色、更大、更亮，一眼能和灵石分开
func _make_chest_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.72, 0.18)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.55, 0.10)
	m.emission_energy_multiplier = 3.6
	return m


func _new_item_node() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi


func drop_exp(pos: Vector3, amount: float) -> void:
	_spawn(pos, amount, "exp")


## 精英死亡掉一个宝箱。捡起来给一件随机品质的道具。
func drop_chest(pos: Vector3) -> void:
	_spawn(pos, 0.0, "chest")


## 掉金币。和灵石同样会被吸走，只是收集时进的是钱包不是经验。
func drop_gold(pos: Vector3, amount: float) -> void:
	_spawn(pos, amount, "gold")


func _spawn(pos: Vector3, amount: float, kind: String) -> void:
	if _free.is_empty():
		# 池空则复用最旧的一个（保证玩家总能拿到东西）
		if _items.is_empty():
			return
		var oldest: Dictionary = _items.pop_front()
		_free.append(oldest["node"])
	var node: MeshInstance3D = _free.pop_back()
	node.visible = true
	node.position = pos
	match kind:
		"chest":
			node.material_override = _mat_chest
			node.scale = Vector3.ONE * 2.2
		"gold":
			node.material_override = _mat_chest
			node.scale = Vector3.ONE * 0.55
		_:
			node.material_override = _mat
			node.scale = Vector3.ONE
	_items.append({
		"node": node,
		"x": pos.x,
		"y": pos.y,
		"z": pos.z,
		"t": 0.0,
		"amount": amount,
		"kind": kind,
	})


func _physics_process(delta: float) -> void:
	if _player == null:
		return
	var px := _player.global_position.x
	var py := _player.global_position.y
	var pz := _player.global_position.z

	var keep: Array = []
	for it in _items:
		it["t"] += delta
		if it["t"] > LIFETIME:
			_recycle(it)
			continue

		var dx: float = px - float(it["x"])
		var dy: float = py - float(it["y"])
		var dz: float = pz - float(it["z"])
		var d := sqrt(dx * dx + dy * dy + dz * dz)

		if d <= PICK_RADIUS:
			_collect(it)
			continue

		# 生成即起飞，没有"先等玩家靠近"这一步
		# ⚠️ 这里必须是 minf 不能是 mini：mini 走整数运算，
		#    sp/d = 0.0117 会被截成 0，灵石一动不动（旧版就是这个 bug，所以从来没吸过来过）
		var sp := ATTRACT_SPEED * delta
		var k := minf(sp / d, 1.0)
		it["x"] += dx * k
		it["y"] += dy * k
		it["z"] += dz * k
		it["node"].position = Vector3(float(it["x"]), float(it["y"]), float(it["z"]))
		keep.append(it)
	_items = keep


func _collect(it: Dictionary) -> void:
	match String(it.get("kind", "exp")):
		"chest":
			if _chest_handler.is_valid():
				_chest_handler.call(float(_progression.stat(&"luck")) if _progression != null else 0.0)
		"gold":
			_progression.add_gold(float(it["amount"]))
		_:
			_progression.add_exp(float(it["amount"]))
	_recycle(it)


func _recycle(it: Dictionary) -> void:
	var n: MeshInstance3D = it["node"]
	n.visible = false
	n.position = Vector3.ZERO
	n.scale = Vector3.ONE
	_free.append(n)


func active_count() -> int:
	return _items.size()
