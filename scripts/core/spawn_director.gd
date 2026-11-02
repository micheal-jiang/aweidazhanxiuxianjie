extends Node
## 刷怪器
## 规则（玩法案 v0.3 定案）：
##   前方 ±100 度扇区、距离 22~35 m
##   站定 >1.5 s（水平速度 <0.5 m/s）-> 背后生成概率 33%
##   视野内数 >= 视野上限 -> 优先往背后扇区投放（保可读性 + 积累转身惩罚）
##   两套节流：总数上限 + 视野内上限

const SPAWN_MIN_DIST: float = 22.0
const SPAWN_MAX_DIST: float = 35.0
const FRONT_HALF_DEG: float = 100.0
const IDLE_TIME: float = 1.5
const IDLE_SPEED: float = 0.5
const BEHIND_PROB: float = 0.33
const SPAWNS_PER_FRAME: int = 7
const ELITE_HP_MULT: float = 2.5

@export var total_cap: int = 90
@export var visible_cap: int = 40
@export var elite_cap: int = 0
@export var hp_mult: float = 1.0
@export var wave_interval: float = 6.0
@export var wave_min: int = 8
@export var wave_max: int = 12
@export var arena_radius: float = 50.0
@export var enemy_hp: float = 20.0

var _player: Node3D = null
var _mgr: Node3D = null
var _idle: float = 0.0
var _wave_t: float = 2.0
var _pending: int = 0
var _vis_t: float = 0.0
var _visible: int = 0


func setup(player: Node3D, mgr: Node3D) -> void:
	_player = player
	_mgr = mgr


func visible_now() -> int:
	return _visible


func _physics_process(delta: float) -> void:
	if _player == null or _mgr == null:
		return

	var hv := Vector2(_player.velocity.x, _player.velocity.z).length()
	if hv < IDLE_SPEED:
		_idle += delta
	else:
		_idle = 0.0

	_vis_t += delta
	if _vis_t >= 0.1:
		_vis_t = 0.0
		var cam: Camera3D = _player.camera
		if cam != null:
			var fwd := -cam.global_basis.z
			var half := cos(deg_to_rad(cam.fov * 0.5))
			_visible = _mgr.count_visible(cam.global_position, fwd, half, 60.0)

	_wave_t -= delta
	if _wave_t <= 0.0:
		_wave_t = wave_interval
		_pending += randi_range(wave_min, wave_max)

	var budget := SPAWNS_PER_FRAME
	while _pending > 0 and budget > 0:
		if _mgr.alive_count() >= total_cap:
			break
		_spawn_one()
		_pending -= 1
		budget -= 1


func _spawn_one() -> void:
	var behind := false
	if _visible >= visible_cap:
		behind = true
	elif _idle > IDLE_TIME:
		behind = randf() < BEHIND_PROB

	var yaw: float
	if behind:
		yaw = deg_to_rad(randf_range(FRONT_HALF_DEG, 360.0 - FRONT_HALF_DEG))
	else:
		yaw = deg_to_rad(randf_range(-FRONT_HALF_DEG, FRONT_HALF_DEG))

	var fwd := -_player.global_basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var dir := fwd.rotated(Vector3.UP, yaw)

	var lim := arena_radius - 2.0
	var pos := Vector3.ZERO
	var d_max := SPAWN_MAX_DIST
	var ok := false
	for _attempt in range(4):
		var d := randf_range(SPAWN_MIN_DIST, d_max)
		pos = _player.global_position + dir * d
		if Vector2(pos.x, pos.z).length() <= lim:
			ok = true
			break
		d_max = maxf(SPAWN_MIN_DIST, d * 0.7)
	if not ok:
		var v := Vector2(pos.x, pos.z).limit_length(lim)
		pos.x = v.x
		pos.z = v.y

	var hp := enemy_hp * hp_mult
	if randf() < _elite_ratio():
		hp *= ELITE_HP_MULT
	_mgr.spawn(Vector3(pos.x, 0.55, pos.z), hp)


## 精英出现概率：由 GameDirector 下发的 elite_cap / total_cap 推导。
## 这样无需追踪逐只敌人生死即可近似自限：满员时期望精英数 ≈ elite_cap。
func _elite_ratio() -> float:
	if elite_cap <= 0 or total_cap <= 0:
		return 0.0
	return clampf(float(elite_cap) / float(total_cap), 0.0, 1.0)
