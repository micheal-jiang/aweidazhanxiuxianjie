extends Node
class_name Sfx
## 音效播放器。**只订阅事件，不认识任何游戏对象**。
##
## 和道具系统一样，它是 CombatEvents 的一个普通监听者 ——
## 这样加音效不用去 DamageSystem / WeaponSystem 里插代码。
##
## 两条硬规则：
##   1. 同一种音效有最短间隔（hit 一秒能触发十几次，不限流就是机关枪）
##   2. 每次播放随机微调音高（±8%），否则重复播放会听出"电子味"

const POOL: int = 14
## 同一音效的最短触发间隔（秒）
const MIN_GAP: Dictionary = {
	&"hit": 0.045,
	&"kill": 0.05,
	&"explode": 0.09,
	&"pickup": 0.05,
	&"fire": 0.05,
	&"levelup": 0.5,
}
## 基准音量（分贝）。命中是背景音，爆炸是前景，两者差 10 dB 才分得开。
const VOLUME: Dictionary = {
	&"hit": -17.0,
	&"kill": -9.0,
	&"explode": -5.0,
	&"pickup": -15.0,
	&"levelup": -8.0,
	# 开火是持续背景音，比命中还低 —— 否则连射时盖掉所有反馈
	&"fire": -19.0,
}

var _players: Array[AudioStreamPlayer] = []
var _next: int = 0
var _last: Dictionary = {}       # StringName -> 剩余冷却
var _warned: Dictionary = {}     # 缺素材提示只打一次


func _ready() -> void:
	for i in range(POOL):
		var p := AudioStreamPlayer.new()
		p.bus = &"Master"
		add_child(p)
		_players.append(p)
	set_process(true)


## 由 arena 在 _wire 里调用，一次性接上全部战斗事件。
func bind(events: CombatEvents) -> void:
	# 只有这 6 个音效有素材。crit / hurt / equip / stage 用户判定不重要，不订阅 ——
	# 订阅了只会每次触发都 push_warning 刷屏。
	# 暴击也走 hit —— crit 音效被判定"不重要"删掉了，
	# 保留 if ev.crit 判断的话暴击会完全没声音
	events.hit_landed.connect(func(_ev: HitEvent) -> void:
		play(&"hit"))
	events.kill_happened.connect(func(ev: HitEvent) -> void:
		play(&"kill", 1.6 if ev.elite else 0.0))
	events.explosion.connect(func(_pos: Vector3, _radius: float) -> void:
		play(&"explode"))
	events.level_up.connect(func(_lv: int) -> void:
		play(&"levelup"))
	# 开火：所有武器共用一条音，等素材扩充再按 weapon_id 分开
	events.weapon_fired.connect(func(_id: StringName, _pos: Vector3, _dir: Vector3) -> void:
		play(&"fire"))
	events.pickup_taken.connect(func(_kind: StringName, _amount: float) -> void:
		play(&"pickup"))


func _process(delta: float) -> void:
	if _last.is_empty():
		return
	for k in _last.keys():
		var v: float = float(_last[k]) - delta
		if v <= 0.0:
			_last.erase(k)
		else:
			_last[k] = v


## vol_bonus 是额外的分贝加成（精英击杀 +1.6 dB 这种）。
func play(id: StringName, vol_bonus: float = 0.0, pitch: float = 1.0) -> void:
	if _last.has(id):
		return
	var gap: float = float(MIN_GAP.get(id, 0.0))
	if gap > 0.0:
		_last[id] = gap

	# 素材还没到位时静音跳过。只警告一次，不刷屏
	# （命中一秒能触发十几次，每次 push_error 会淹掉控制台）
	var stream: AudioStream = load("res://特效/音效/%s.wav" % id)
	if stream == null:
		if not _warned.has(id):
			_warned[id] = true
			push_warning("[Sfx] 缺素材 res://特效/音效/%s.wav，该音效静音" % id)
		return
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	p.volume_db = float(VOLUME.get(id, -12.0)) + vol_bonus
	p.pitch_scale = pitch * randf_range(0.92, 1.08)
	p.play()
