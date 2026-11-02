extends Node3D
## 灵石掉落与吸取
## 敌人死亡时由 EnemyManager 回drop_exp() 生成灵石；玩家进入 pickup_range 后飞向玩家
##
## 设计：灵石是轻量 MeshInstance3D（八面体 + 自发光），全部走对象池
##      生命周期：spawn -> 玩家靠近 -> 吸引飞行 -> 触碰 -> 回收 + add_exp

const MAX_PICKUPS: int = 192
const POOL_WARM: int = 64
const ATTRACT_SPEED: float = 14.0      # 吸取飞行速度
const PICK_RADIUS: float = 0.55         # 触碰判定半径
const LIFETIME: float = 30.0            # 未拾取超时回收

@export var exp_per_pickup: float = 2.0

var _items: Array = []                  # 活跃灵石：{node, x, y, z, t, attract, vy}
var _free: Array = []                   # 空闲节点池
var _mesh: Mesh
var _mat: StandardMaterial3D
var _player: Node3D = null
var _progression: Node = null


func _ready() -> void:
	_mesh = _make_mesh()
	_mat = _make_material()
	for i in range(POOL_WARM):
		_free.append(_new_item_node())


func setup(player: Node3D, prog: Node) -> void:
	_player = player
	_progression = prog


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


func _new_item_node() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	add_child(mi)
	return mi


func drop_exp(pos: Vector3, amount: float) -> void:
	if _free.is_empty():
		# 池空则复用最旧的一个（保证玩家总能拿到经验）
		if _items.is_empty():
			return
		var oldest: Dictionary = _items.pop_front()
		_free.append(oldest["node"])
	var node: MeshInstance3D = _free.pop_back()
	node.visible = true
	node.position = pos
	_items.append({
		"node": node,
		"x": pos.x,
		"y": pos.y,
		"z": pos.z,
		"t": 0.0,
		"attract": false,
		"amount": amount,
	})


func _physics_process(delta: float) -> void:
	if _player == null:
		return
	var px := _player.global_position.x
	var py := _player.global_position.y
	var pz := _player.global_position.z
	var pr := 3.5
	if _progression != null:
		pr = float(_progression.pickup_range)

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

		# 进入拾取范围 -> 开始吸引
		if d <= pr:
			it["attract"] = true

		if bool(it["attract"]):
			var sp := ATTRACT_SPEED * delta
			if d > 0.001:
				var k := mini(sp / d, 1.0)
				it["x"] += dx * k
				it["y"] += dy * k
				it["z"] += dz * k
			it["node"].position = Vector3(float(it["x"]), float(it["y"]), float(it["z"]))
		keep.append(it)
	_items = keep


func _collect(it: Dictionary) -> void:
	if _progression != null and _progression.has_method("add_exp"):
		_progression.add_exp(float(it["amount"]))
	_recycle(it)


func _recycle(it: Dictionary) -> void:
	var n: MeshInstance3D = it["node"]
	n.visible = false
	n.position = Vector3.ZERO
	_free.append(n)


func active_count() -> int:
	return _items.size()
