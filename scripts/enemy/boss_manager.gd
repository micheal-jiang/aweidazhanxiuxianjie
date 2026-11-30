class_name BossManager
extends Node3D
## 大妖怪的生成与生命周期。
##
## 和 EnemyManager 完全独立：那个管 240 只逻辑槽位小妖，
## 这个只管 1~3 只带物理体的 Boss。互不影响。

## 每关最多几只
const MAX_ALIVE: int = 2
## 从第几关开始出 Boss。progression.stage 开局是 0，所以这里必须是 0
const FIRST_STAGE: int = 0
## 每隔多少秒尝试补一只
const SPAWN_INTERVAL: float = 45.0
## 出生失败重试间隔
const RETRY: float = 5.0

var _bosses: Array = []
var _player: Node3D = null
var _prog: Node = null
var _vfx: Node3D = null
var _sfx: Sfx = null
var _timer: float = 0.0
var _stage: int = -1


func setup(player: Node3D, prog: Node, vfx: Node3D, sfx: Sfx) -> void:
	_player = player
	_prog = prog
	_vfx = vfx
	_sfx = sfx


func _process(delta: float) -> void:
	if _player == null or _prog == null:
		return

	# 换关清场（Boss 不跨关）
	var stage: int = int(_prog.stage)
	if stage != _stage:
		_stage = stage
		_clear()
		_timer = 8.0          # 开新关 8 秒后出第一只，别一进门就怼脸

	# 清理已死的引用
	_bosses = _bosses.filter(func(b): return is_instance_valid(b))

	if stage < FIRST_STAGE:
		return
	if _bosses.size() >= MAX_ALIVE:
		return

	_timer -= delta
	if _timer > 0.0:
		return
	_timer = RETRY
	_try_spawn()


func _try_spawn() -> void:
	if not _player.has_method("ground_height_at"):
		return
	# 在玩家周围 28~40 米处随机，不要太近
	var ang: float = randf() * TAU
	var r: float = randf_range(28.0, 40.0)
	var x: float = _player.global_position.x + cos(ang) * r
	var z: float = _player.global_position.z + sin(ang) * r
	# 别出场地
	if not MapBounds.inside(x, z):
		return
	var gy: float = float(_player.ground_height_at(x, z))

	var boss := BossEnemy.new()
	boss.name = "Boss%d" % _bosses.size()
	boss.setup(_player, _prog, _vfx, _sfx)
	boss.position = Vector3(x, gy, z)
	add_child(boss)
	boss.died.connect(_on_died)
	_bosses.append(boss)
	_timer = SPAWN_INTERVAL
	print("[Boss] 出现在 (%.0f, %.0f)" % [x, z])


func _on_died(pos: Vector3) -> void:
	# Boss 死掉给一波经验，别指望经验球（那个已经改成直接加了）
	if _prog != null and _prog.has_method("add_exp"):
		_prog.add_exp(260.0)
	if _vfx != null and _vfx.has_method("burst_impact"):
		_vfx.burst_impact(0, pos, 6.0)   # 0 = Element.FIRE
	if _sfx != null:
		_sfx.play(&"explode", 0.0)
	print("[Boss] 被击杀")


## 所有活着的 Boss（给武器系统查命中用）
func alive() -> Array:
	return _bosses.filter(func(b): return is_instance_valid(b) and not b.get("_dying"))


func _clear() -> void:
	for b in _bosses:
		if is_instance_valid(b):
			b.queue_free()
	_bosses.clear()
