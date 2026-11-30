extends Node3D
class_name ChestManager
## 局内付费宝箱。**开一个涨一次价**，价格与品质无关（品质只由幸运决定）。
##
## 行为照 Megabonk：走近 -> 按 E -> 扣金币 -> 给一件道具 -> 箱子里换个地方重开。
## 为什么要涨价：不涨价的话后期的钱没处花，玩家就不会在「现在开还是留着」之间犹豫，
## 而那个犹豫正是这层设计存在的意义。
##
## 视觉是拼出来的（箱体 + 箱盖 + 光），没有外部美术资源。

const COUNT: int = 25
const INTERACT_R: float = 3.2
const BASE_PRICE: float = 30.0
## 每开一次乘这个数（Megabonk 实测段内 +14%~15%）
const PRICE_STEP: float = 1.14
const SPAWN_MIN_R: float = 30.0
const SPAWN_MAX_R: float = 230.0
const RESPAWN_DELAY: float = 5.0

var _prog: Progression = null
var _items: ItemSystem = null
var _player: Node3D = null
var _chests: Array = []          # [{node, label, price, opened, timer}]
## 全局开箱次数（只用于显示/统计）
var _opened: int = 0
## 本关开箱次数。价格按它算 —— Megabonk 是每关重置基数，
## 不重置的话到第 3 关一个箱子要几万金，经济直接死掉。
var _opened_stage: int = 0
var _stage: int = -1


func setup(prog: Progression, items: ItemSystem, player: Node3D) -> void:
	_prog = prog
	_items = items
	_player = player
	for i in range(COUNT):
		_chests.append(_make_chest())


const CHEST_MODEL := preload("res://模型资源/地图元素-传送门之类/宝箱.glb")
## 原始模型 1.0 x 0.89 x 1.0 米，缩到 0.45 高
const CHEST_SCALE: float = 0.51


func _make_chest() -> Dictionary:
	var root := Node3D.new()
	add_child(root)

	var model: Node3D = CHEST_MODEL.instantiate()
	model.scale = Vector3.ONE * CHEST_SCALE
	root.add_child(model)

	var label := Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 48
	label.pixel_size = 0.006
	label.modulate = Color(1.0, 0.92, 0.6)
	label.outline_size = 12
	label.position.y = 0.95
	root.add_child(label)

	return {"node": root, "label": label, "price": 0, "opened": false,
		"timer": 0.0, "flash_t": 0.0}


func _ready() -> void:
	set_process(true)


func _process(delta: float) -> void:
	if _player == null:
		return
	if _stage != int(_prog.stage):
		_stage = int(_prog.stage)
		_opened_stage = 0
		# 过门后整批重铺：旧位置的箱子留在上一关的地形上没意义，
		# 顺便把价格一起重置（否则会同时存在 200 金的旧箱和 30 金的新箱）。
		place_all()
	var me: Vector3 = _player.global_position
	var nearest: Dictionary = {}
	var nearest_d: float = INTERACT_R

	for c in _chests:
		# 开完就没了，不再补刷（用户要求：第一次生成后不补）
		if bool(c["opened"]):
			continue
		var d: float = (c["node"] as Node3D).global_position.distance_to(me)
		if d < nearest_d:
			nearest_d = d
			nearest = c

	for c in _chests:
		if bool(c["opened"]):
			continue
		# 提示文字要压住一帧以上才看得见，否则同一帧就被下一轮覆盖
		if float(c["flash_t"]) > 0.0:
			c["flash_t"] = float(c["flash_t"]) - delta
			continue
		var lbl: Label3D = c["label"]
		lbl.text = "%d 金\n[E]" % int(c["price"])
		lbl.modulate = Color(1.0, 0.92, 0.6) if c == nearest else Color(1.0, 0.85, 0.55, 0.55)

	if nearest.is_empty():
		return
	if Input.is_action_just_pressed("interact"):
		_open(nearest)


func _open(c: Dictionary) -> void:
	var price: int = int(c["price"])
	if not _prog.spend_gold(price):
		_announce(c, "金币不够")
		return
	_opened += 1
	_opened_stage += 1
	c["opened"] = true
	c["timer"] = RESPAWN_DELAY
	(c["node"] as Node3D).visible = false

	var got: ItemDef = _items.grant_from_chest(_prog.stat(&"luck"))
	if got != null:
		_prog.recalc()
		print("[宝箱] 花 %d 金 -> %s（%s）" % [price, got.display_name, got.rarity])


## 按本关已开次数重设所有未开箱子的价格。过门时调一次。
func _repricing() -> void:
	for c in _chests:
		if bool(c["opened"]):
			continue
		c["price"] = float(round(BASE_PRICE * pow(PRICE_STEP, float(_opened_stage))))


## 换个地方重开。价格按已开次数涨，位置按地形高度落。
func _respawn(c: Dictionary) -> void:
	var node: Node3D = c["node"]
	var p: Vector3 = _player.global_position
	var x := 0.0
	var z := 0.0
	var gy := 0.0
	# 最多试 12 次躲开石头（石头是合并 mesh，没碰撞体，只能查高度表）
	var ok := false
	for _attempt in range(12):
		var a: float = randf() * TAU
		var r: float = randf_range(SPAWN_MIN_R, SPAWN_MAX_R)
		x = p.x + cos(a) * r
		z = p.z + sin(a) * r
		var flat := Vector2(x, z)
		var rel: Vector2 = flat - MapBounds.CENTER
		if rel.length() > MapBounds.RADIUS:
			rel = rel.limit_length(MapBounds.RADIUS)
			flat = rel + MapBounds.CENTER
			x = flat.x
			z = flat.y
		gy = _ground(x, z)
		if not DecorProbe.blocked(x, z, gy):
			ok = true
			break
	if not ok:
		push_warning("[宝箱] 12 次都没找到空地，这个箱子落在石头上")
	# 宝箱模型原点在底部（实测 AABB 底部 y=0）
	node.global_position = Vector3(x, gy + 0.02, z)
	node.visible = true
	c["opened"] = false
	c["timer"] = 0.0
	# 基数按本关重置，涨的是"这一关已经开过几个"
	c["price"] = float(round(BASE_PRICE * pow(PRICE_STEP, float(_opened_stage))))


func _ground(x: float, z: float) -> float:
	# 地形高度从玩家那儿借 —— 全场只有它持有 CPU 高度表
	return float(_player.ground_height_at(x, z))


func _announce(c: Dictionary, text: String) -> void:
	(c["label"] as Label3D).text = text
	c["flash_t"] = 1.0


## 开局把所有箱子撒出去
func place_all() -> void:
	for c in _chests:
		_respawn(c)
