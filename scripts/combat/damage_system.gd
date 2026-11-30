extends Node
class_name DamageSystem
## 全游戏**唯一**的伤害结算入口。
##
## 【为什么必须只有一个】
## 伤害要能吃暴击、吃护甲、触发吸血、发事件给道具。
## 一旦有人绕过这里直接调 EnemyManager.damage()，
## 「这条伤害能触发道具、那条不能」就会变成查不出来的双路逻辑。
##
## 【这里负责什么】
##   暴击 / Overcrit / 秒杀判定 / 吸血 / 发事件
## 【这里不负责什么】
##   百分比增伤（在 StatSheet 里已经算进 damage_mult）
##   持续伤害（在 EnemyManager 内部按 tick 结算，不走这里 —— 否则点燃会自己触发自己）
##   道具效果（ItemSystem 订阅事件，自己的事自己干）
##
## 链式深度上限：一件道具的命中触发打死人 → 再触发 → 再触发，必须有人踩刹车。

## 链式触发深度上限
const MAX_CHAIN_DEPTH: int = 4
## 秒杀对精英/Boss 无效，只削这个比例的当前血量
const EXECUTE_BOSS_RATIO: float = 0.02

var _mgr: Node = null
var _prog: Node = null
var _player: Node3D = null
var _popup: Node = null
var _stats: StatSheet = null
var _events: CombatEvents = null
var _depth: int = 0
var _slot_of_id: Dictionary = {}     # StringName -> 状态槽位


func setup(mgr: Node, prog: Node, player: Node3D, popup: Node, ev: CombatEvents) -> void:
	if mgr == null or prog == null or player == null or popup == null or ev == null:
		push_error("[Damage] setup() 必须同时传 EnemyManager / Progression / Player / DamagePopup / CombatEvents")
		return
	_mgr = mgr
	_prog = prog
	_player = player
	_popup = popup
	_events = ev
	_stats = prog.stats
	_slot_of_id.clear()
	_register_statuses()


## 状态槽必须建在敌人刷出来之前 —— 所以这一步在 setup 里，不在第一次使用时
func _register_statuses() -> void:
	var dir := DirAccess.open("res://config/statuses")
	if dir == null:
		push_error("[Damage] 状态目录不存在")
		return
	var names: Array = []
	for f in dir.get_files():
		if f.ends_with(".tres") or f.ends_with(".res"):
			names.append(f)
	names.sort()
	for f in names:
		var d: Resource = load("res://config/statuses/" + f)
		if d == null:
			push_error("[Damage] 状态加载失败: %s" % f)
			continue
		_slot_of_id[StringName(d.id)] = _mgr.register_status(d)
	print("[Damage] 状态 %d 种" % _slot_of_id.size())


# ================================================================
#  命中
# ================================================================

## 一次直接伤害。返回是否击杀。
##
## source_id  谁打的（武器 id / 道具 id），道具按它区分「只给自己触发的效果」
## aoe        是否范围伤害命中
## crit_bonus 武器自带暴击加成，叠到角色暴击率上
func hit(target: int, amount: float, source_id: StringName = &"",
		aoe: bool = false, crit_bonus: float = 0.0) -> bool:
	if not _mgr.is_valid(target):
		return false
	if amount <= 0.0:
		return false
	if _depth >= MAX_CHAIN_DEPTH:
		return false

	var ev := HitEvent.new(target, 0.0)
	ev.source_id = source_id
	ev.aoe = aoe
	ev.pos = _mgr.position_of(target)
	ev.elite = _mgr.is_elite(target)
	ev.hp_ratio_before = _mgr.hp_ratio(target)

	var dmg: float = _roll_crit(amount * _conditional(target), crit_bonus, ev)
	ev.damage = dmg

	# 秒杀：只对普通敌人，精英扣固定比例
	var killed: bool = false
	if _try_execute(target, ev):
		ev.killed = true
		killed = true
	else:
		_depth += 1
		killed = _mgr.damage(target, dmg, true)
		_depth -= 1
		ev.killed = killed

	_popup.show_damage(ev.pos, dmg, ev.crit, ev.killed)
	_shake_hit(ev)

	# 吸血：按本次实际伤害回血
	var ls: float = _stats.value(&"lifesteal")
	if ls > 0.0:
		_prog.heal(dmg * ls)

	if _events != null:
		_events.hit_landed.emit(ev)
		if ev.crit:
			_events.crit_landed.emit(ev)
		if killed:
			_events.kill_happened.emit(ev)
	return killed


## 命中反馈分级：震动 + 顿帧。
##
## 普通命中**什么反馈都不给** —— 一秒十几下的时候，每下都抖每下都顿，
## 玩十分钟就晕，而且真正重要的"击杀"会被稀释掉。
## 三档的量级差 2~3 倍，"打死了"和"砍了一刀"必须一眼能分出来。
func _shake_hit(ev: HitEvent) -> void:
	if _player == null or not _player.has_method("shake"):
		return
	if ev.killed:
		if ev.elite:
			_player.shake(0.18)
			_player.hitstop(0.085, 0.03)
		else:
			_player.shake(0.085)
			_player.hitstop(0.050, 0.06)
	elif ev.crit:
		_player.shake(0.05)
		_player.hitstop(0.030, 0.20)


## 条件增伤。**只在这里算一次**，别处不许再乘。
##
## 拆成五个独立属性而不是一个大倍率，是为了能回答
## 「这一下为什么这么高」——每个条件各自可查、可单独关掉。
func _conditional(target: int) -> float:
	var m: float = 1.0
	if _mgr.is_elite(target):
		m += _stats.value(&"dmg_vs_elite")

	var hp: float = _mgr.hp_ratio(target)
	if hp > 0.9:
		m += _stats.value(&"dmg_vs_full")

	var d: float = _mgr.position_of(target).distance_to(_player.global_position)
	if d < 4.0:
		m += _stats.value(&"dmg_close")

	# 残血狂战：血越少越狠
	m += (1.0 - hp) * _stats.value(&"dmg_missing_scale")

	# 厚土环：生命上限换伤害
	m += _stats.value(&"max_hp") / 100.0 * _stats.value(&"dmg_per_100hp")

	# 飘带：滞空时加伤。判据就是"脚离地"，不做额外的空中状态机。
	if not _player.is_on_floor():
		m += _stats.value(&"dmg_airborne")
	return m


## 暴击 / Overcrit。写的是 ev.crit，返回最终伤害。
##
## Overcrit 照 Megabonk：超出 100% 的暴击率变成「再暴击一次」的概率，
## 多出来的那一层把 crit_damage 再乘一遍（所以 2 倍暴击 + 一层 = 4 倍）。
func _roll_crit(amount: float, crit_bonus: float, ev: HitEvent) -> float:
	var chance: float = _stats.crit_chance() + crit_bonus
	var mult: float = _stats.value(&"crit_damage")
	var dmg: float = amount

	if chance >= 1.0 or randf() < chance:
		ev.crit = true
		dmg *= mult

	# 溢出层：每满一层必定多暴一次
	var layers: int = _stats.overcrit_layers()
	for i in range(layers):
		dmg *= mult

	# 不满一层的部分按概率
	if randf() < _stats.overcrit_chance():
		dmg *= mult

	return dmg


## 秒杀判定。返回 true 表示已经处理完（目标死了或已被扣血），外面不要再结算一次。
func _try_execute(target: int, ev: HitEvent) -> bool:
	var chance: float = _stats.value(&"execute_chance")
	if chance <= 0.0:
		return false
	if randf() >= chance:
		return false
	if ev.elite:
		# 精英不秒杀，改成扣固定比例最大生命
		var max_hp: float = float(_mgr.hp_max_of(target))
		_depth += 1
		var k: bool = _mgr.damage(target, max_hp * EXECUTE_BOSS_RATIO, true)
		_depth -= 1
		ev.killed = k
		return true
	_depth += 1
	var killed: bool = _mgr.damage(target, 999999.0, true)
	_depth -= 1
	ev.killed = killed
	return true


# ================================================================
#  状态（敌人身上的东西，和道具不同层）
# ================================================================

## 施加状态。**返回值不是"成功"，是"这一次刚好叠到满层"** ——
## 满层判定由 EnemyManager 做（它才知道 max_stacks），这里只转发。
## 判断有没有上上去，请读 status_stacks()。
func apply_status(target: int, status_id: StringName, stacks: int) -> bool:
	var slot: int = int(_slot_of_id.get(status_id, -1))
	if slot < 0:
		push_error("[Damage] 未注册的状态: %s" % status_id)
		return false
	return _mgr.apply_status(target, slot, stacks)


func clear_status(target: int, status_id: StringName) -> void:
	var slot: int = int(_slot_of_id.get(status_id, -1))
	if slot < 0:
		return
	_mgr.clear_status(target, slot)


func status_stacks(target: int, status_id: StringName) -> int:
	var slot: int = int(_slot_of_id.get(status_id, -1))
	if slot < 0:
		return 0
	return _mgr.status_stacks(target, slot)


func consume_status(target: int, status_id: StringName) -> int:
	var slot: int = int(_slot_of_id.get(status_id, -1))
	if slot < 0:
		return 0
	return _mgr.consume_status(target, slot)


