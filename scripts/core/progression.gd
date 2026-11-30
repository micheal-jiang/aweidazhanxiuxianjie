extends Node
class_name Progression
## 局内成长中枢：经验 / 等级 / 境界 / 血量 / 护盾 / 升级选择。
##
## 【唯一属性出口】
##    config/cards/*.tres  →  StatSheet  →  全世界读 stats.value(key)
##
## ⚠️ 不要再在这里写「BASE × (1 + 0.12 × 层数)」这种逐条公式。
##    一条加成只允许有一个来源（牌），一个出口（StatSheet）。
##
## 牌分三类（见 CardDef.kind）：
##    stat        23 条宝典，写 add/mul
##    weapon_new  装新武器
##    weapon_up   已有武器升级
## 三类共用同一个抽取池 —— 玩家看到的就是「三个选项」，不管它们本质是什么。

signal leveled_up(new_level: int)
signal realm_changed(realm_name: String, realm_index: int)
signal card_taken(card_id: String, level: int)
signal died(stats: Dictionary)

# ---------------- 经验与境界 ----------------
const EXP_BASE: float = 15.0
const EXP_COEF: float = 6.0
const EXP_POW: float = 1.35
const MAX_LEVEL: int = 60
## 经验倍率的全局硬上限（照 Megabonk：10 倍封顶）
const XP_GAIN_CAP: float = 10.0

const REALMS: Array[Dictionary] = [
	{"name": "练气", "level": 1,  "time": 0.0},
	{"name": "筑基", "level": 5,  "time": 80.0},
	{"name": "金丹", "level": 11, "time": 225.0},
	{"name": "元婴", "level": 18, "time": 420.0},
	{"name": "化神", "level": 24, "time": 615.0},
	{"name": "炼虚", "level": 29, "time": 765.0},
	{"name": "大乘", "level": 32, "time": 855.0},
]

# ---------------- 牌 ----------------
const CARD_DIR: String = "res://config/cards"
const WEAPON_DIR: String = "res://config/weapons"
## 测试模式：只出当前武器的词条牌，书卷 / 新武器 / 物品全部关闭。
## 由 arena 在选角时按「测试武器下拉是否非空」设置。
var test_mode: bool = false

## 书卷槽上限。对标 Megabonk：默认 2，解锁后最多 4。
## 我们还没有 meta 解锁系统，先用最终值 4。
## 规则：升级已拥有的书卷**不占新槽**，只有新书卷才占。
const MAX_TOMES: int = 4

## 稀有度抽牌权重
const RARITY_WEIGHT: Dictionary = {
	"common": 10.0, "rare": 5.0, "epic": 2.0, "legendary": 1.0,
}

# ---------------- 护盾 ----------------
## 停止受伤多久后开始回盾
const SHIELD_DELAY: float = 5.0
## 回盾速度：盾上限 / 这个秒数（回满用时）
const SHIELD_REFILL_TIME: float = 1.2

# ---------------- 冲刺 ----------------
const SPRINT_RATIO: float = 1.5

# ---------------- 状态 ----------------
var level: int = 1
var exp_current: float = 0.0
var exp_to_next: float = 0.0
var realm_index: int = 0
var realm_name: String = "练气"

var elapsed: float = 0.0
var stage: int = 0
var stage_time: float = 0.0
var kill_count: int = 0
## 本局打碎的罐子数。以后做成就/解锁要用，现在只统计。
var jars_broken: int = 0
var is_dead: bool = false

## 属性表。全部加成都落在这里，别处只读不算。
var stats: StatSheet = StatSheet.new()

# ---------------- 生命 ----------------
var hp: float = 0.0
var shield: float = 0.0
var _shield_wait: float = 0.0

## 局内货币。进门继承，死亡清零（新开一局重新从 0 开始）。
var gold: int = 0

## 神龛拿到的永久加成。**不进卡池**，recalc 每次重放一遍。
var shrine_bonus: Array = []   # [{key, op, value, label}]

# ---------------- 武器 / 道具 / 角色 ----------------
var weapons: WeaponSystem = null
var items: ItemSystem = null
var character: CharacterDef = null
var events: CombatEvents = null

# ---------------- 牌 ----------------
var _cards: Array[CardDef] = []      # 全部可选（.tres + 运行时生成的武器卡）
var _by_id: Dictionary = {}          # StringName -> CardDef
var _owned: Dictionary = {}          # StringName -> level


func _ready() -> void:
	_load_cards()
	exp_to_next = exp_for_level(level)
	recalc()
	hp = stats.value(&"max_hp")
	shield = stats.value(&"shield")


## 注入武器系统、道具系统与事件总线。必须在第一次升级之前。
func bind_combat(ws: WeaponSystem, ev: CombatEvents, it: ItemSystem) -> void:
	weapons = ws
	events = ev
	items = it


## 选角色。必须在第一次 recalc 之前调，否则开局属性里没有被动。
func set_character(c: CharacterDef) -> void:
	character = c
	recalc()


func _process(delta: float) -> void:
	if is_dead:
		return
	elapsed += delta
	stage_time += delta
	_tick_regen(delta)
	_tick_shield(delta)
	_check_realm_by_time()


func _tick_regen(delta: float) -> void:
	var per_min: float = stats.value(&"hp_regen")
	if per_min <= 0.0:
		return
	hp = minf(hp + per_min / 60.0 * delta, stats.value(&"max_hp"))


func _tick_shield(delta: float) -> void:
	var cap: float = stats.value(&"shield")
	if cap <= 0.0:
		return
	if _shield_wait > 0.0:
		_shield_wait -= delta
		return
	shield = minf(shield + cap / SHIELD_REFILL_TIME * delta, cap)


# ================================================================
#  关卡
# ================================================================

## 进门。只动「关」这一层的状态：关数 +1、本关计时归零、生命回满。
## 牌 / 等级 / 经验 / 武器 全部继承 —— 那是整局的东西。
func enter_stage() -> void:
	stage += 1
	stage_time = 0.0
	hp = stats.value(&"max_hp")
	shield = stats.value(&"shield")
	if events != null:
		events.stage_enter.emit(stage)


# ================================================================
#  牌
# ================================================================

func _load_cards() -> void:
	_cards.clear()
	_by_id.clear()
	_load_card_dir()
	_build_weapon_cards()


func _load_card_dir() -> void:
	var dir := DirAccess.open(CARD_DIR)
	if dir == null:
		push_error("[Progression] 牌目录不存在: %s" % CARD_DIR)
		return
	var names: Array = []
	for f in dir.get_files():
		if f.ends_with(".tres") or f.ends_with(".res"):
			names.append(f)
	names.sort()
	for f in names:
		var c: CardDef = load(CARD_DIR + "/" + f)
		if c == null:
			push_error("[Progression] 牌加载失败: %s" % f)
			continue
		_register(c, f)


## 武器卡在运行时生成：每把武器生成「装备」+「升级」两张。
## 不落 .tres 是因为它们完全由 WeaponDef 推导出来，写死了反而要维护两份。
func _build_weapon_cards() -> void:
	var dir := DirAccess.open(WEAPON_DIR)
	if dir == null:
		push_error("[Progression] 武器目录不存在: %s" % WEAPON_DIR)
		return
	var names: Array = []
	for f in dir.get_files():
		if f.ends_with(".tres") or f.ends_with(".res"):
			names.append(f)
	names.sort()
	for f in names:
		var d: WeaponDef = load(WEAPON_DIR + "/" + f)
		if d == null or d.id == &"":
			push_error("[Progression] 武器加载失败: %s" % f)
			continue

		var new_card := CardDef.new()
		new_card.id = StringName("w_new_" + String(d.id))
		new_card.title = d.display_name
		new_card.desc = d.desc
		new_card.rarity = "rare"
		new_card.kind = "weapon_new"
		new_card.weapon_id = d.id
		new_card.max_level = 1
		_register(new_card, f + ":new")

		# 词条不再静态建卡 —— 升级时掷骰动态生成，见 _roll_weapon_card()


func _register(c: CardDef, src: String) -> void:
	if c.id == &"":
		push_error("[Progression] 牌缺 id: %s" % src)
		return
	if not c.enabled:
		return
	if _by_id.has(c.id):
		push_error("[Progression] 牌 id 重复: %s (%s)" % [c.id, src])
		return
	_cards.append(c)
	_by_id[c.id] = c


## 抽 n 张。返回的是 CardDef 数组，可能不足 n 张（池子空）。
##
## 三类牌的出场条件：
##   stat        永远可选，直到 max_level
##   weapon_new  槽位没满 且 没装过这把
##   weapon_up   装了这把 且 没满级
func roll_choices(n: int) -> Array:
	var out: Array = []

	# 测试模式：全部位置都用同一把武器的掷骰牌（每张独立掷一次，数值不同，玩家挑一张）
	if test_mode:
		if weapons != null:
			var test_pool: Array = []
			for w in weapons.slots():
				if w.level < w.def.max_level:
					test_pool.append(w)
			if not test_pool.is_empty():
				var tw = test_pool[randi() % test_pool.size()]
				for i in range(n):
					var c := _roll_weapon_card(tw)
					c.id = StringName("%s_%d" % [c.id, i])
					out.append(c)
		return out

	# 武器牌固定占 1 个位置（多把武器时随机挑一把掷骰）。
	# 不这么做的话，1 张武器牌会被 50+ 张静态卡淹掉，实测 10 轮只出 1 次。
	if weapons != null:
		var avail: Array = []
		for w in weapons.slots():
			if w.level < w.def.max_level:
				avail.append(w)
		if not avail.is_empty():
			out.append(_roll_weapon_card(avail[randi() % avail.size()]))

	# 剩余位置从静态池抽（书卷 / 新武器 / 新书卷）
	var pool: Array[CardDef] = []
	for c in _cards:
		if not _eligible(c):
			continue
		pool.append(c)

	while out.size() < n and not pool.is_empty():
		var pick: int = _weighted_pick(pool)
		out.append(pool[pick])
		pool.remove_at(pick)   # 同一次三选一不重复出同一张
	return out


func _roll_weapon_card(w: WeaponBase) -> CardDef:
	var r: Dictionary = w.roll_upgrade()
	var mult: float = float(r["mult"])
	var u: WeaponUpgrade = r["upgrade"]

	var c := CardDef.new()
	c.id = StringName("w_roll_%s" % w.def.id)
	c.kind = "weapon_up"
	c.weapon_id = w.def.id
	c.rarity = String(r["rarity"])
	c.roll_mult = mult
	c.roll_upgrade_id = u.id if u != null else &""
	c.max_level = 1

	# 白 1~2 / 蓝 2~3 / 红 3~4
	var tag := "白"
	if mult >= 3.0:
		tag = "红"
	elif mult >= 2.0:
		tag = "蓝"
	c.title = "%s · 淬炼（%s %.2f×）" % [w.def.display_name, tag, mult]

	var lines: Array = ["基础伤害 +%.1f" % (WeaponBase.BASE_DAMAGE_STEP * mult)]
	if u != null:
		if u.op == "add":
			lines.append("%s +%.2f" % [u.title, u.value * mult])
		else:
			lines.append("%s ×%.2f" % [u.title, 1.0 + u.value * mult])
	else:
		lines.append("（无词条）")
	c.desc = "\n".join(lines)
	return c


func _eligible(c: CardDef) -> bool:
	if test_mode:
		return false
	if perk_stacks(String(c.id)) >= c.max_level:
		return false
	if c.kind == "stat":
		# 升级已拥有的书卷不占新槽；只有新书卷才受槽位限制
		if perk_stacks(String(c.id)) == 0 and tomes_full():
			return false
		return true
	if weapons == null:
		return false
	if c.kind == "weapon_new":
		return not weapons.has(c.weapon_id) and not weapons.slots_full()
	if c.kind == "weapon_up":
		# 静态池里不会有 weapon_up（词条牌是掷骰动态生成的），
		# 走到这里说明配置错了，直接不给出场机会
		push_error("[Progression] 静态池里出现了 weapon_up 卡: %s" % c.id)
		return false
	return false


func _weighted_pick(pool: Array[CardDef]) -> int:
	var total: float = 0.0
	for c in pool:
		total += float(RARITY_WEIGHT.get(c.rarity, 1.0))
	var r: float = randf() * total
	var acc: float = 0.0
	for i in range(pool.size() - 1):
		acc += float(RARITY_WEIGHT.get(pool[i].rarity, 1.0))
		if r < acc:
			return i
	return pool.size() - 1


## 拿牌。三类分派 —— 这是唯一的执行点。
func take_card(c: CardDef) -> bool:
	var lv: int = perk_stacks(String(c.id))
	if lv >= c.max_level:
		push_error("[Progression] 牌已满级: %s" % c.id)
		return false

	if c.kind == "weapon_new":
		if weapons == null or not weapons.equip(weapon_def(c.weapon_id)):
			return false
	elif c.kind == "weapon_up":
		if weapons == null or not weapons.apply_roll(c.weapon_id, c.roll_upgrade_id, c.roll_mult):
			return false
		# 动态牌是一次性的掷骰结果，不写进 _owned（它不是固定配置的卡）
		var heal_now: float = stats.value(&"heal_on_upgrade")
		if heal_now > 0.0:
			heal(heal_now)
		card_taken.emit(String(c.id), 1)
		return true

	_owned[c.id] = lv + 1
	recalc()
	var heal_amt: float = stats.value(&"heal_on_upgrade")
	if heal_amt > 0.0:
		heal(heal_amt)
	card_taken.emit(String(c.id), lv + 1)
	return true


func weapon_def(id: StringName) -> WeaponDef:
	var dir := DirAccess.open(WEAPON_DIR)
	if dir == null:
		push_error("[Progression] 武器目录不存在: %s" % WEAPON_DIR)
		return null
	for f in dir.get_files():
		if not (f.ends_with(".tres") or f.ends_with(".res")):
			continue
		var d: WeaponDef = load(WEAPON_DIR + "/" + f)
		if d != null and d.id == id:
			return d
	push_error("[Progression] 找不到武器定义: %s" % id)
	return null


## 已拥有几本不同的书卷（等级 > 0 的 stat 卡）
func tome_count() -> int:
	var n := 0
	for c in _cards:
		if c.kind == "stat" and perk_stacks(String(c.id)) > 0:
			n += 1
	return n


func tomes_full() -> bool:
	return tome_count() >= MAX_TOMES


func perk_stacks(id: String) -> int:
	return int(_owned.get(StringName(id), 0))


func card(id: StringName) -> CardDef:
	return _by_id.get(id, null)


## 结算面板用：[{title, level}, ...]
func owned_cards() -> Array:
	var out: Array = []
	for cid in _owned:
		out.append({
			"title": String(_by_id[cid].title),
			"level": int(_owned[cid]),
		})
	return out


# ================================================================
#  属性结算
# ================================================================

## 全量重建：清空 → 重放所有持有牌的 stat 效果。
## 不做增量 —— 增量会留下「牌没了但加成还在」的脏状态，查起来比重算贵得多。
func recalc() -> void:
	stats.clear()
	for cid in _owned:
		var c: CardDef = _by_id[cid]
		if c.kind != "stat":
			continue
		var lv: float = float(_owned[cid])
		for e in c.effects:
			if e.op == "mul":
				# 加性叠加：每级叠 (value-1)，不是连乘
				stats.mul(e.key, 1.0 + (e.value - 1.0) * lv, cid)
			else:
				stats.add(e.key, e.value * lv, cid)
	# 道具：纯数值的在这里一次算完，运行时零开销
	if items != null:
		for id in items._stacks:
			var d: ItemDef = items.def_of(id)
			if d == null or d.stats.is_empty():
				continue
			var n: float = float(items.stacks_of(id))
			for e in d.stats:
				if e.op == "mul":
					stats.mul(e.key, 1.0 + (e.value - 1.0) * n, id)
				else:
					stats.add(e.key, e.value * n, id)
	# 角色：开局一次性 + 每级成长
	if character != null:
		for e in character.base_stats:
			if e.op == "mul":
				stats.mul(e.key, e.value, character.id)
			else:
				stats.add(e.key, e.value, character.id)
		var lv: float = float(level)
		for e in character.per_level:
			if e.op == "mul":
				stats.mul(e.key, 1.0 + (e.value - 1.0) * lv, character.id)
			else:
				stats.add(e.key, e.value * lv, character.id)
	# 神龛：加过就永久，和牌无关
	for b in shrine_bonus:
		if String(b["op"]) == "mul":
			stats.mul(b["key"], float(b["value"]), &"shrine")
		else:
			stats.add(b["key"], float(b["value"]), &"shrine")
	# 上限收口：盾不能超过上限，血不能超过上限
	var max_hp: float = stats.value(&"max_hp")
	hp = minf(hp, max_hp) if hp > 0.0 else max_hp
	shield = minf(shield, stats.value(&"shield"))


## 神龛给一项永久加成。加完立刻重算，玩家马上感觉到。
func add_shrine_bonus(key: StringName, op: String, value: float, label: String) -> void:
	shrine_bonus.append({"key": key, "op": op, "value": value, "label": label})
	recalc()


func stat(key: StringName) -> float:
	return stats.value(key)


## 冲刺速度 = 走路速度 × SPRINT_RATIO。跟着移速一起涨，不单列一个属性。
func sprint_speed() -> float:
	return stats.value(&"move_speed") * SPRINT_RATIO


# ================================================================
#  经验 / 境界
# ================================================================

func exp_for_level(n: int) -> float:
	return round(EXP_BASE + EXP_COEF * pow(float(n), EXP_POW))


func add_exp(amount: float) -> void:
	if is_dead:
		return
	var gain: float = minf(stats.value(&"xp_gain"), XP_GAIN_CAP)
	exp_current += amount * gain
	while exp_current >= exp_to_next and level < MAX_LEVEL:
		exp_current -= exp_to_next
		level += 1
		exp_to_next = exp_for_level(level)
		# 角色被动按等级成长，所以每次升级都要重算一遍
		recalc()
		leveled_up.emit(level)
		if events != null:
			events.level_up.emit(level)
		_check_realm_by_level()


func _check_realm_by_level() -> void:
	_try_realm(func(i: int) -> bool: return level >= int(REALMS[i]["level"]))


func _check_realm_by_time() -> void:
	_try_realm(func(i: int) -> bool: return elapsed >= float(REALMS[i]["time"]))


func _try_realm(ok: Callable) -> void:
	for i in range(REALMS.size() - 1, -1, -1):
		if ok.call(i):
			if i > realm_index:
				realm_index = i
				realm_name = String(REALMS[i]["name"])
				realm_changed.emit(realm_name, realm_index)
			return


# ================================================================
#  生命
# ================================================================

func heal(amount: float) -> void:
	if is_dead or amount <= 0.0:
		return
	hp = minf(hp + amount, stats.value(&"max_hp"))
	if events != null:
		events.player_healed.emit(amount)


# ================================================================
#  金币
# ================================================================

## 收到 amount 枚基准金币，乘收益倍率后取整。
func add_gold(amount: float) -> void:
	if amount <= 0.0:
		return
	var gained: int = int(round(amount * maxf(stats.value(&"gold_gain"), 0.0)))
	gold += gained
	if events != null and gained > 0:
		events.pickup_taken.emit(&"gold", float(gained))


## 花钱。不够就不花，返回 false —— 调用方据此决定要不要开箱。
func spend_gold(amount: int) -> bool:
	if amount <= 0:
		return true
	if gold < amount:
		return false
	gold -= amount
	return true


## 受伤。顺序照 Megabonk：闪避 → 护甲压缩 → 护盾（整次吃掉）→ 血。
##
## ⚠️「护盾整次吃掉」是照抄的机制，不是 bug：
##    5 点护盾能挡下一次 100 点伤害，所以残盾也是保命的。
##    代价是护盾不"溢出"到血量 —— 要么盾碎、要么血掉。
func take_damage(amount: float, from: Vector3 = Vector3.ZERO) -> void:
	if is_dead or amount <= 0.0:
		return

	# ① 闪避：逐次独立判定，闪掉就完全免伤
	if randf() < stats.evasion_chance():
		if events != null:
			events.player_dodged.emit()
		return

	# ② 护甲：双曲压缩后的减伤
	var dmg: float = amount * (1.0 - stats.armor_reduction())
	_shield_wait = SHIELD_DELAY
	if events != null:
		events.player_hurt.emit(dmg, from)

	# ③ 护盾：整次吃掉，不溢出
	if shield > 0.0:
		shield = maxf(0.0, shield - dmg)
		return

	# ④ 扣血
	hp -= dmg
	if hp <= 0.0:
		hp = 0.0
		is_dead = true
		died.emit({
			"time": elapsed,
			"kills": kill_count,
			"level": level,
			"realm": realm_name,
			"cards": owned_cards(),
			"weapons": weapons.owned() if weapons != null else [],
			"items": items.owned() if items != null else [],
			"gold": gold,
			"stage": stage,
			# 局外银币的收益倍率（聚宝诀那条线）
			"silver_gain": stats.value(&"silver_gain"),
		})
