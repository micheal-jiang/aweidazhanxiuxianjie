extends Node3D
## 传送门：开局就在图上、全程可进、走近即走、无门槛。
##
## 它唯一的职责是「检测玩家到没到」+「把门挪走」。换关本身归 GameDirector ——
## 传送门不该知道敌人要清空、波次要重置，那是关卡层的事。
##
## 不设二次确认、不设冷却、不设 BOSS 前置。加了任何一条，
## 「多留一会儿刷钱还是现在就走」这个决策就消失了 —— 那正是整局唯一的战略选择。

## 触发半径。按水平距离算 —— 门是竖着的环，跳起来从上面过也该算进门。
const TRIGGER_RADIUS: float = 3.5
## 生成距离。场地半径 50，放 45 刚好贴边，走一趟十几秒。
const SPAWN_DISTANCE: float = 45.0
## 悬空高度（相对地面）。门是浮着的，不贴地。
const FLOAT_HEIGHT: float = 1.6
const SPIN_SPEED: float = 0.7

var _player: Node3D = null
var _director: Node = null
## 第一帧才摆位。arena._ready() 时地形高度表可能还没建好，
## 那时候采样会拿到 NAN。
var _placed: bool = false


## terrain_edit 不参与落位：物件该踩在**角色走的那个**地面上（CPU 高度表），
## 不是渲染出来的网格面。两者在坡地上能差几十厘米。
func setup(player: Node3D, director: Node) -> void:
	_player = player
	_director = director


func _process(delta: float) -> void:
	if _player == null:
		return
	if not _placed:
		place_near_player()
		_placed = true
		return

	rotate_y(SPIN_SPEED * delta)

	var dx: float = global_position.x - _player.global_position.x
	var dz: float = global_position.z - _player.global_position.z
	if dx * dx + dz * dz < TRIGGER_RADIUS * TRIGGER_RADIUS:
		_director.enter_portal()


## 挪到玩家 45 m 外的随机方向。
## 进门后必须调一次 —— 否则玩家站在门边上，下一帧又进一次，一秒钟连跳十关。
func place_near_player() -> void:
	var ang: float = randf() * TAU
	var p: Vector3 = _player.global_position + Vector3(cos(ang), 0.0, sin(ang)) * SPAWN_DISTANCE
	var flat := Vector2(p.x, p.z).limit_length(SPAWN_DISTANCE)
	global_position = Vector3(flat.x, _ground_y(flat.x, flat.y) + FLOAT_HEIGHT, flat.y)


## 门是浮空装饰，但底下的地形可能有几米高差 —— 采不到高度就报错，
## 退到玩家脚下那个高度只是为了让 transform 不变成 NaN，不是一条设计分支。
func _ground_y(x: float, z: float) -> float:
	var h: float = _player.ground_height_at(x, z)
	if is_nan(h):
		push_error("[Portal] 取不到地形高度 (%.1f, %.1f) -> 临时用玩家高度" % [x, z])
		return _player.global_position.y
	return h
