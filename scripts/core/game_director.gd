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
## 播报（Boss 来了 / 神龛完成），由 arena 转给 HUD
signal announced(text: String)

## Boss 节拍：按本关进度 r 到点刷一只超大精英。
## 为什么不做"Boss 房间"：我们的地形是固定图，塞房间就等于重做关卡制；
## 而"到点来一只大家伙"已经足够把一局切成三段。
const BOSS_TABLE: Array = [
	{"r": 0.30, "mult": 14.0, "text": "妖将来袭"},
	{"r": 0.62, "mult": 24.0, "text": "凶兽压境"},
	{"r": 1.00, "mult": 45.0, "text": "关底妖王现身"},
]
var _boss_i: int = 0

## 精英潮：在 Boss 之间插几波"一起来一群精英"。
## WAVE_TABLE 是平滑上升的密度曲线，只有它是"一条斜线"——
## 一局里没有起伏，玩家感受不到"越来越紧张"这个东西。
## 涌潮是离散的尖峰，和 Boss 交错（0.16 / 0.30 / 0.46 / 0.62 / 0.78 / 1.00）。
const SURGE_TABLE: Array = [
	{"r": 0.16, "count": 3, "hp": 6.0, "text": "精英涌来"},
	{"r": 0.46, "count": 5, "hp": 8.0, "text": "妖潮涌动"},
	{"r": 0.78, "count": 7, "hp": 10.0, "text": "群妖围山"},
]
var _surge_i: int = 0

# ---------------- 三档局长（秒）----------------
const DURATION_SHORT: float = 300.0      # 引气局 5min
const DURATION_NORMAL: float = 900.0     # 金丹局 15min
const DURATION_LONG: float = 1800.0      # 元婴局 30min

@export var match_duration: float = DURATION_NORMAL

## 关掉整个关卡流程（计时、波次下发、过门）。
## 展示场景用它：只要地形和角色，不要敌人和关卡进度。
## 默认 true，正常游戏行为不变。
@export var enabled: bool = true

## 进一关，敌人基线乘一次这个数。乘性、无上限 —— 迟早打不过，这是有意的。
const STAGE_HP_MULT: float = 1.5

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
var portal: Node = null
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


## 传送门由 arena 单独注入：它不进 setup()，因为 setup 的五个参数是「战斗骨架」，
## 传送门是关卡层的东西，混在一起以后加第二个关卡物件又要改签名。
func bind_portal(p: Node) -> void:
	portal = p


## 走进传送门。瞬间完成，不暂停、不弹窗、不要二次确认 ——
## 门槛为零是这条规则的全部意义，加了确认就等于给玩家一个反悔机会，
## 「多留一会儿还是现在走」这个决策就没了。
func enter_portal() -> void:
	if state != State.PLAYING:
		return
	if portal == null:
		push_error("[Director] 传送门没绑定 -> 无法进门")
		return
	progression.enter_stage()
	enemies.clear_all()
	director.reset_waves()
	portal.place_near_player()
	_boss_i = 0
	_surge_i = 0
	announced.emit("第 %d 关" % int(progression.stage))


func _set_state(s: int) -> void:
	state = s
	get_tree().paused = (s == State.UPGRADING or s == State.DEAD)
	state_changed.emit(s)


func _process(_delta: float) -> void:
	if not enabled:
		return
	if state != State.PLAYING or progression == null:
		return
	var r: float = progression.stage_time / maxf(match_duration, 1.0)
	_apply_wave(r)
	_check_surge(r)
	_check_boss(r)
	if progression.hp <= 0.0 and state == State.PLAYING:
		_set_state(State.DEAD)


## 到点放一波精英。和 Boss 共用"围一圈刷在玩家 20 米外"的投放方式。
func _check_surge(r: float) -> void:
	if _surge_i >= SURGE_TABLE.size():
		return
	var row: Dictionary = SURGE_TABLE[_surge_i]
	if r < float(row["r"]):
		return
	_surge_i += 1
	if director == null or player == null or enemies == null:
		return
	var base_hp: float = float(director.enemy_hp) * float(director.hp_mult)
	var n: int = int(row["count"])
	var p: Vector3 = player.global_position
	# 均匀撒在直径 22 米的圈上，不要挤在一起
	for k in range(n):
		var a: float = TAU * float(k) / float(n) + randf() * 0.4
		var pos := Vector3(p.x + cos(a) * 22.0, 0.0, p.z + sin(a) * 22.0)
		enemies.spawn_elite(pos, base_hp * float(row["hp"]))
	announced.emit(String(row["text"]))


## 到点刷 Boss。每关重置（enter_stage 里把 _boss_i 归零）。
func _check_boss(r: float) -> void:
	if _boss_i >= BOSS_TABLE.size():
		return
	var row: Dictionary = BOSS_TABLE[_boss_i]
	if r < float(row["r"]):
		return
	_boss_i += 1
	if director == null or player == null or enemies == null:
		return
	var base_hp: float = float(director.enemy_hp) * float(director.hp_mult)
	var hp: float = base_hp * float(row["mult"])
	var p: Vector3 = player.global_position
	var a: float = randf() * TAU
	var pos := Vector3(p.x + cos(a) * 20.0, 0.0, p.z + sin(a) * 20.0)
	enemies.spawn_elite(pos, hp)
	announced.emit(String(row["text"]))


## 按归一化进度套用波次参数（驱动刷怪器）
## 注意：节流由 SpawnDirector 执行（它读自己的 total_cap 并查询 mgr.alive_count()），
## 所以这里只需把参数下发给 director，不必给 EnemyManager 加无关属性。
func _apply_wave(r: float) -> void:
	if not enabled:
		return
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
		# 跨关乘性基线：同一时刻的第 k 关怪，血量是第 0 关的 1.5^k 倍。
		# 乘在 r 曲线上而不是替换它 —— 关内依旧先弱后强，只是整条线被抬起。
		director.hp_mult = enemy_hp_mult(r) * pow(STAGE_HP_MULT, float(progression.stage))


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


## 待处理的升级次数。
## **必须排队**：一次吃下大量经验（大怪掉的经验珠）会连升好几级，
## 每次升级都会发一次 leveled_up。如果直接开第二个弹窗，第一个弹窗的选项
## 会被覆盖掉，玩家两级只拿到一张牌。
var _pending_levelups: int = 0


func _on_level_up(_lv: int) -> void:
	_pending_levelups += 1
	_offer_next_upgrade()


## 开下一个升级弹窗。正在选牌时不递归，等 confirm 里再调一次。
func _offer_next_upgrade() -> void:
	if _pending_levelups <= 0:
		return
	if state == State.UPGRADING:
		return
	var n: int = 3 + int(progression.stat(&"extra_option"))
	var choices: Array = progression.roll_choices(n)
	if choices.is_empty():
		# 卡池空了就不能进升级态：弹窗里没有任何按钮，状态停在 UPGRADING，游戏直接卡死。
		# 全部牌满级且没有可升级武器时必走这条。
		_pending_levelups = 0
		return
	_pending_levelups -= 1
	_set_state(State.UPGRADING)
	upgrade_offered.emit(choices)


func confirm_upgrade(idx: int, choices: Array) -> void:
	if idx < 0 or idx >= choices.size():
		return
	progression.take_card(choices[idx])
	_set_state(State.PLAYING)
	_offer_next_upgrade()


func _on_died(stats: Dictionary) -> void:
	# 转发给 UI 层（ResultUI 监听本信号展示结算面板）
	died.emit(stats)
	_set_state(State.DEAD)
