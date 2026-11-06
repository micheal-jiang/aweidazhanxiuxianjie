extends Node
## 统一伤害入口 + 状态 / 效果驱动
##
## 【为什么所有伤害必须从这里过】
## 伤害要能暴击、要能吃状态、要能触发 on_hit / on_kill 效果。
## 一旦有人绕过这里直接调 EnemyManager.damage()，
## "这条伤害能触发效果、那条不能"就会变成查不出来的双路逻辑。
##
## 【唯一的例外：持续伤害】
## 燃烧按 tick 在 EnemyManager 内部结算，不走这里 ——
## 否则「点燃 → 伤害 → 点燃」会无限递归。燃烧致死同样不触发 on_kill。
##
## 【配置】
## 状态定义在 res://config/statuses/*.tres，效果在 res://config/effects/*.tres。
## 新增状态 / 效果 = 丢一个 .tres 进去，不改一行代码。

const STATUS_DIR: String = "res://config/statuses"
const EFFECT_DIR: String = "res://config/effects"
## 链式触发深度上限：爆裂打死人 → 再爆 → 再爆，必须有人踩刹车
const MAX_CHAIN_DEPTH: int = 3

var _mgr: Node = null
var _prog: Node = null
var _player: Node3D = null
var _popup: Node = null              # DamagePopup：伤害飘字
var _slot_of_id: Dictionary = {}     # StringName -> 槽位
var _by_trigger: Dictionary = {}     # trigger -> Array[Resource]
var _interval_effects: Array = []    # trigger=on_interval 的效果（光环类）
var _interval_timer: Array = []
var _depth: int = 0


## 必须在使用前调用一次（arena 里在刷怪之前）。
## 这里把状态注册进 EnemyManager —— 状态槽必须建在敌人刷出来之前。
func setup(mgr: Node, prog: Node, player: Node3D, popup: Node) -> void:
	if mgr == null or prog == null or player == null or popup == null:
		push_error("[Damage] setup() 必须同时传 EnemyManager / Progression / Player / DamagePopup")
		return
	_mgr = mgr
	_prog = prog
	_player = player
	_popup = popup
	_slot_of_id.clear()
	_by_trigger.clear()
	_interval_effects.clear()
	_interval_timer.clear()

	for d in _load_dir(STATUS_DIR):
		var sid := StringName(d.id)
		if sid == &"":
			push_error("[Damage] 状态配置缺 id: %s" % d.resource_path)
			continue
		_slot_of_id[sid] = _mgr.register_status(d)

	for e in _load_dir(EFFECT_DIR):
		var key: String = String(e.trigger)
		if not _by_trigger.has(key):
			_by_trigger[key] = []
		_by_trigger[key].append(e)
		if key == "on_interval":
			_interval_effects.append(e)
			# 计时器从完整间隔开始，避免进游戏第一帧就炸一圈
			_interval_timer.append(float(e.interval))

	print("[Damage] 状态 %d 种，效果 %d 条（其中周期型 %d 条）" % [
		_slot_of_id.size(), _count_effects(), _interval_effects.size()])


## 周期型效果（光环）：以玩家为中心，按 interval 触发
func _process(delta: float) -> void:
	if _interval_effects.is_empty():
		return
	for k in range(_interval_effects.size()):
		_interval_timer[k] -= delta
		if float(_interval_timer[k]) > 0.0:
			continue
		var e: Resource = _interval_effects[k]
		_interval_timer[k] = maxf(0.05, float(e.interval))
		_fire_interval(e)


func _fire_interval(e: Resource) -> void:
	var stacks: int = _perk_stacks(StringName(e.scale_by_perk))
	if stacks <= 0:
		return
	if float(e.chance) < 1.0 and randf() >= float(e.chance):
		return
	var amount: float = float(_prog.damage) * float(e.damage_ratio) * float(stacks)
	if amount <= 0.0:
		return
	_aoe_at(_player.global_position, float(e.aoe_radius), amount)


func _count_effects() -> int:
	var n := 0
	for k in _by_trigger:
		n += (_by_trigger[k] as Array).size()
	return n


## 全部直接伤害的唯一入口。返回是否击杀。
func hit(i: int, amount: float) -> bool:
	# 现形期免疫的敌人既不受伤也不吃状态
	if not _mgr.is_valid(i):
		return false
	if amount <= 0.0:
		return false
	# 暴击只在这里判。百分比增伤已经在 Progression.recalc() 里算进 prog.damage，
	# 所以这里只负责"暴击"这一层，不重复乘增伤。
	var crit: bool = randf() < float(_prog.crit_rate)
	var dmg: float = amount * (float(_prog.crit_mult) if crit else 1.0)
	var pop_pos: Vector3 = _mgr.position_of(i)
	var killed: bool = _mgr.damage(i, dmg, true)
	_popup.show_damage(pop_pos, dmg, crit)
	_run("on_hit", i, dmg, &"")
	if killed:
		_run("on_kill", i, dmg, &"")
	return killed


func _run(trigger: String, i: int, base_dmg: float, full_id: StringName) -> void:
	if _depth >= MAX_CHAIN_DEPTH:
		return
	var list: Array = _by_trigger.get(trigger, [])
	if list.is_empty():
		return
	_depth += 1
	for e in list:
		if float(e.chance) < 1.0 and randf() >= float(e.chance):
			continue
		var req := StringName(e.require_status)
		if trigger == "on_status_full":
			# 谁满了就只跑 require_status 等于它的那条
			if req != full_id:
				continue
		elif req != &"":
			var slot: int = _slot(req)
			if slot < 0 or _mgr.status_stacks(i, slot) <= 0:
				continue
		_exec(e, i, base_dmg)
	_depth -= 1


func _exec(e: Resource, i: int, base_dmg: float) -> void:
	# 词条联动：没点这张卡就整条效果不生效
	var stacks: int = _perk_stacks(StringName(e.scale_by_perk))
	if stacks <= 0:
		return

	var extra: float = 0.0

	# ① 消费状态换伤害
	var cs := StringName(e.consume_status)
	if cs != &"":
		var slot: int = _slot(cs)
		if slot >= 0:
			var n: int = _mgr.consume_status(i, slot)
			extra += float(n) * base_dmg * float(e.consume_per_stack)

	# ② 施加状态
	var ast := StringName(e.apply_status)
	if ast != &"":
		_apply(ast, i, int(e.status_stacks), base_dmg)

	# ③ 附加伤害
	if float(e.damage_ratio) > 0.0 and base_dmg > 0.0:
		extra += base_dmg * float(e.damage_ratio)

	# ④ 治疗玩家
	# ⚠️ 必须放在下面"extra <= 0 就 return"之前：纯治疗卡（饮血）没有任何伤害，
	#    extra 恒为 0，放后面会被直接挡掉，治疗永远执行不到。
	if float(e.heal_amount) > 0.0:
		_prog.heal(float(e.heal_amount) * float(stacks))

	if extra <= 0.0:
		return
	extra *= float(stacks)
	if float(e.aoe_radius) > 0.0:
		_aoe(i, float(e.aoe_radius), extra)
	elif _mgr.is_valid(i):
		hit(i, extra)


## 以世界坐标为中心做 AoE
func _aoe_at(center: Vector3, radius: float, amount: float) -> void:
	# ⚠️ 每次新建数组：sphere_overlaps 会 clear 传入的数组，
	#    而下面 hit() 可能再次触发 AoE（爆裂连锁），复用缓冲区会把正在遍历的列表清空。
	var targets: Array = []
	_mgr.sphere_overlaps(center, radius, targets)
	for t in targets:
		hit(int(t), amount)


func _aoe(src: int, radius: float, amount: float) -> void:
	_aoe_at(_mgr.position_of(src), radius, amount)


## scale_by_perk 为空时返回 1（不做词条缩放）；否则返回该词条当前层数，0 层 = 效果不生效
func _perk_stacks(sid: StringName) -> int:
	if sid == &"":
		return 1
	return int(_prog.perk_stacks(String(sid)))


func _apply(sid: StringName, i: int, stacks: int, base_dmg: float) -> void:
	var slot: int = _slot(sid)
	if slot < 0:
		push_error("[Damage] 效果施加了未注册的状态: %s" % sid)
		return
	# 返回 true 表示"这一次刚好叠到满层"（已经满层再打不会重复触发）
	if _mgr.apply_status(i, slot, stacks):
		_run("on_status_full", i, base_dmg, sid)


func _slot(sid: StringName) -> int:
	return int(_slot_of_id.get(sid, -1))


func _load_dir(path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(path)
	if dir == null:
		push_error("[Damage] 配置目录不存在: %s" % path)
		return out
	var names: Array = []
	for f in dir.get_files():
		if f.ends_with(".tres") or f.ends_with(".res"):
			names.append(f)
	names.sort()
	for f in names:
		var r: Resource = load(path + "/" + f)
		if r == null:
			push_error("[Damage] 配置加载失败: %s/%s" % [path, f])
			continue
		out.append(r)
	return out
