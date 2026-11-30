extends Node3D
class_name JarManager
## 罐子。走上去就碎，掉金币和一点经验。
##
## 为什么是"走上去碎"而不是"打碎"：
## 我们的武器是自动索敌的，玩家没有准星可以瞄一个罐子 ——
## 硬做成"打碎"的结果是罐子只能靠 AOE 蹭到，等于随机。
## 走上去碎是对这套操作的正确适配：它变成一种沿路收割的节奏，
## 玩家会因为"那边有罐子"而改变走位，这就够了。

const BASE_COUNT: int = 120
const BREAK_R: float = 1.9
const RESPAWN: float = 22.0
const GOLD_MIN: int = 2
const GOLD_MAX: int = 5
const EXP_PER_JAR: float = 4.0

var _prog: Progression = null
var _player: Node3D = null
var _jars: Array = []          # [{node, taken, timer}]
var _stage: int = -1


func setup(prog: Progression, player: Node3D) -> void:
	_prog = prog
	_player = player


func _process(delta: float) -> void:
	if _player == null or _prog == null:
		return
	if _stage != int(_prog.stage):
		_stage = int(_prog.stage)
		_place_stage()

	var me: Vector3 = _player.global_position
	for j in _jars:
		# 碎了就是碎了，不再补刷（用户要求：第一次生成后不补）
		if bool(j["taken"]):
			continue
		var d: float = (j["node"] as Node3D).global_position.distance_to(me)
		if d <= BREAK_R:
			_break(j)


## 每关重铺一遍。数量 = 基数 + 道具加成（南瓜灯）。
func _place_stage() -> void:
	var want: int = BASE_COUNT + int(_prog.stat(&"jar_count"))
	while _jars.size() < want:
		_jars.append(_make_jar())
	for i in range(_jars.size()):
		_respawn_one(_jars[i])
		# 每关重铺时错开重开计时，避免它们同时冒出来
		_jars[i]["timer"] = randf() * 2.0


const JAR_MODEL := preload("res://模型资源/地图元素-传送门之类/钱袋子.glb")
## 原始模型 1.0 x 0.89 x 0.88 米，缩到 0.5 高
const JAR_SCALE: float = 0.56


func _make_jar() -> Dictionary:
	var mi: Node3D = JAR_MODEL.instantiate()
	mi.scale = Vector3.ONE * JAR_SCALE
	add_child(mi)
	return {"node": mi, "taken": false, "timer": 0.0}


func _respawn_one(j: Dictionary) -> void:
	var p: Vector3 = _player.global_position
	var node: Node3D = j["node"]
	var x := 0.0
	var z := 0.0
	var gy := 0.0
	# 最多试 12 次躲开石头。石头是合并 mesh、没有碰撞体，只能查 DecorProbe 的高度表。
	var ok := false
	for _attempt in range(12):
		var a: float = randf() * TAU
		var r: float = randf_range(20.0, 230.0)
		x = p.x + cos(a) * r
		z = p.z + sin(a) * r
		var flat := Vector2(x, z)
		var rel: Vector2 = flat - MapBounds.CENTER
		if rel.length() > MapBounds.RADIUS:
			rel = rel.limit_length(MapBounds.RADIUS)
			flat = rel + MapBounds.CENTER
			x = flat.x
			z = flat.y
		gy = float(_player.ground_height_at(x, z))
		if not DecorProbe.blocked(x, z, gy):
			ok = true
			break
	if not ok:
		push_warning("[罐子] 12 次都没找到空地，这一颗落在石头上")
	# 钱袋子模型原点就在底部（实测 AABB 底部 y=0），只能用 2cm 防 z-fighting
	node.global_position = Vector3(x, gy + 0.02, z)
	node.visible = true
	j["taken"] = false
	j["timer"] = 0.0


func _break(j: Dictionary) -> void:
	var node: Node3D = j["node"]
	node.visible = false
	j["taken"] = true
	j["timer"] = RESPAWN
	_prog.add_gold(float(randi_range(GOLD_MIN, GOLD_MAX)))
	_prog.add_exp(EXP_PER_JAR)
	_prog.jars_broken += 1
