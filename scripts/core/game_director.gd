extends Node
## 游戏总控：状态机 + 波次时间轴
##
## 状态：READY -> PLAYING <-> UPGRADING -> DEAD
##
## 职责边界（重要）：
##   - 时间累加与境界判定归 Progression（唯一时间源，避免双重累加）
##   - 本类只做：状态流转 + 按进度套用波次参数 + 转发升级/死亡事件
##
## MVP 默认跑 15 分钟档；切 5/30 分钟档只需改 match_duration。

enum State { READY, PLAYING, UPGRADING, DEAD }

signal state_changed(new_state: int)
signal upgrade_offered(choices: Array)
signal died(stats: Dictionary)

# ---------------- 三档局长（秒）----------------
const DURATION_SHORT: float = 300.0      # 引气局 5min
const DURATION_NORMAL: float = 900.0     # 金丹局 15min
const DURATION_LONG: float = 1800.0      # 元婴局 30min

@export var match_duration: float = DURATION_NORMAL

# 波次表（按归一化进度 r = t/T）：
#   [r上限, 同屏总数, 视野内, 精英, 每波min, 每波max, 间隔]
const WAVE_TABLE: Array[Array] = [
	[0.133,  25,  12, 0,  8, 12, 8.0],
	[0.267,  45,  22, 1, 14, 20, 7.0],
	[0.433,  75,  38, 2, 22, 30, 6.0],
	[0.533, 100,  50, 3, 26, 36, 6.0],
	[0.733, 140,  64, 5, 38, 50, 5.0],
	[0.900, 180,  72, 7, 55, 70, 4.5],
	[1.000, 220,  80, 8, 70, 90, 4.0],
]

var state: int = State.READY
var progression: Node = null
var pickups: Node3D = null
var enemies: Node3D = null
var player: Node3D = null
var director: Node = null
var kill_count: int = 0


func setup(p: Node3D, e: Node3D, pk: Node3D, d: Node, prog: Node) -> void:
	player = p
	enemies = e
	pickups = pk
	director = d
	progression = prog
	if progression != null:
		if not progression.leveled_up.is_connected(_on_level_up):
			progression.leveled_up.connect(_on_level_up)
		if not progression.died.is_connected(_on_died):
			progression.died.connect(_on_died)
	if enemies != null and enemies.has_method("set_on_kill"):
		enemies.set_on_kill(_on_enemy_killed)


func start_match() -> void:
	_set_state(State.PLAYING)


func _set_state(s: int) -> void:
	state = s
	get_tree().paused = (s == State.UPGRADING or s == State.DEAD)
	state_changed.emit(s)


func _process(_delta: float) -> void:
	if state != State.PLAYING or progression == null:
		return
	var r: float = progression.elapsed / maxf(match_duration, 1.0)
	_apply_wave(r)
	if progression.hp <= 0.0 and state == State.PLAYING:
		_set_state(State.DEAD)


## 按归一化进度套用波次参数（驱动刷怪器）
## 注意：节流由 SpawnDirector 执行（它读自己的 total_cap 并查询 mgr.alive_count()），
## 所以这里只需把参数下发给 director，不必给 EnemyManager 加无关属性。
func _apply_wave(r: float) -> void:
	var row: Array = WAVE_TABLE[WAVE_TABLE.size() - 1]
	for w in WAVE_TABLE:
		if r <= float(w[0]):
			row = w
			break
	if director != null:
		director.visible_cap = int(row[2])
		director.total_cap = int(row[1])
		director.elite_cap = int(row[3])
		director.wave_min = int(row[4])
		director.wave_max = int(row[5])
		director.wave_interval = float(row[6])
		director.hp_mult = enemy_hp_mult(r)


## 血量倍率：HP_mult = (1 + A*r)^B
func enemy_hp_mult(r: float) -> float:
	var a := 1.275
	var b := 1.35
	if match_duration <= DURATION_SHORT + 1.0:
		a = 1.10
		b = 1.30
	elif match_duration >= DURATION_LONG - 1.0:
		a = 1.60
		b = 1.40
	return pow(1.0 + a * clampf(r, 0.0, 1.0), b)


func _on_enemy_killed(_pos: Vector3, _exp_amount: float) -> void:
	# 掉落已由 EnemyManager.enemy_killed -> PickupManager.drop_exp 直连处理，
	# 这里只做击杀统计，避免与掉落链路耦合。
	kill_count += 1


func _on_level_up(_lv: int) -> void:
	# 卡池空了就不能进升级态：弹窗里没有任何按钮，状态停在 UPGRADING，游戏直接卡死。
	# 调试期只留「火球」一张卡，点满 5 层后必走这条。
	var choices: Array = progression.roll_choices(3)
	if choices.is_empty():
		return
	_set_state(State.UPGRADING)
	upgrade_offered.emit(choices)


func confirm_upgrade(idx: int, choices: Array) -> void:
	if idx < 0 or idx >= choices.size():
		return
	progression.take_perk(String(choices[idx]["id"]))
	_set_state(State.PLAYING)


func _on_died(stats: Dictionary) -> void:
	# 转发给 UI 层（ResultUI 监听本信号展示结算面板）
	died.emit(stats)
	_set_state(State.DEAD)
