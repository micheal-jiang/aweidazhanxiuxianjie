extends Node
class_name ItemSystem
## 道具系统：持有份数 + 事件分发 + 召唤物。
##
## 职责边界：
##   本类     持有、叠层、把事件转发给每件道具的 behavior
##   ItemDef  静态数据（属性加成 + 一个 behavior）
##   ItemProc 等  具体逻辑
##
## 为什么 event 只在这里订阅一次：
##   85 件道具如果各自 connect，一次命中会有 85 次信号派发。
##   这里只派发给**已持有**的那十几件，代价可控。
##
## 纯数值道具（behavior == null）不进分发表 —— 它们的加成在
## Progression.recalc() 里一次算完，运行时零开销。

const ITEM_DIR: String = "res://config/items"
## 召唤物上限：再多也看不清，还会吃掉弹体预算
const MAX_MINIONS: int = 24

var ctx: CombatContext = null
var _defs: Dictionary = {}            # StringName -> ItemDef
var _by_rarity: Dictionary = {}       # rarity -> Array[ItemDef]（掉落用）
var _stacks: Dictionary = {}          # StringName -> int
var _active: Array = []               # [{def, stacks}] 有 behavior 的
var _minions: Array = []


func setup(c: CombatContext) -> void:
	ctx = c
	_load()
	ctx.events.hit_landed.connect(_on_hit)
	ctx.events.crit_landed.connect(_on_crit)
	ctx.events.kill_happened.connect(_on_kill)
	ctx.events.player_hurt.connect(_on_hurt)
	ctx.events.player_dodged.connect(_on_dodge)


func _load() -> void:
	var dir := DirAccess.open(ITEM_DIR)
	if dir == null:
		push_error("[Item] 目录不存在: %s" % ITEM_DIR)
		return
	var names: Array = []
	for f in dir.get_files():
		if f.ends_with(".tres") or f.ends_with(".res"):
			names.append(f)
	names.sort()
	for f in names:
		var d: ItemDef = load(ITEM_DIR + "/" + f)
		if d == null or d.id == &"":
			push_error("[Item] 加载失败: %s" % f)
			continue
		if not d.enabled:
			continue
		_defs[d.id] = d
		if not _by_rarity.has(d.rarity):
			_by_rarity[d.rarity] = []
		_by_rarity[d.rarity].append(d)
	print("[Item] 道具 %d 件" % _defs.size())


# ================================================================
#  持有
# ================================================================

## 拿 n 份。返回是否成功（已满份返回 false）。
func add(id: StringName, n: int = 1) -> bool:
	if not _defs.has(id):
		push_error("[Item] 没有这件道具: %s" % id)
		return false
	var d: ItemDef = _defs[id]
	var cur: int = int(_stacks.get(id, 0))
	if cur >= d.max_stacks:
		return false
	var want: int = mini(cur + n, d.max_stacks)
	_stacks[id] = want
	_rebuild_active()
	if d.behavior != null:
		d.behavior.on_stacks_changed(self, d, want)
	return true


func stacks_of(id: StringName) -> int:
	return int(_stacks.get(id, 0))


func def_of(id: StringName) -> ItemDef:
	return _defs.get(id, null)


func can_take(id: StringName) -> bool:
	var d: ItemDef = _defs.get(id, null)
	if d == null:
		return false
	return int(_stacks.get(id, 0)) < d.max_stacks


## 持有清单：[{name, stacks}]（HUD / 结算面板）
func owned() -> Array:
	var out: Array = []
	for id in _stacks:
		out.append({
			"name": String(_defs[id].display_name),
			"stacks": int(_stacks[id]),
		})
	return out


## 按稀有度随机取一件还能拿的。池空返回 null。
func random_of(rarity: String) -> ItemDef:
	var pool: Array = []
	for d in _by_rarity.get(rarity, []):
		if can_take(d.id):
			pool.append(d)
	if pool.is_empty():
		return null
	return pool[randi() % pool.size()]


# ================================================================
#  掉落（宝箱）
# ================================================================

## 稀有度权重。照 Megabonk 的拆包值。
const BASE_WEIGHT: Dictionary = {
	"common": 70.0, "rare": 15.0, "epic": 6.0, "legendary": 1.5,
}
## 从高到低，池空时往下退一档
const RARITY_DOWN: Array = ["legendary", "epic", "rare", "common"]


## 幸运 -> 稀有度。照 Megabonk：
##   S  = ln(L/100 + 1) × 1.5
##   Wᵢ = baseWeightᵢ × 1.5^(-(3-i)×S)
## luck 传的是面板值（0.08 = 8%），不是百分数。
func roll_rarity(luck: float) -> String:
	var l: float = maxf(luck, 0.0) * 100.0
	var s: float = log(l / 100.0 + 1.0) * 1.5
	var w: Array = []
	var total: float = 0.0
	for i in range(RARITY_DOWN.size()):
		var key: String = RARITY_DOWN[3 - i]        # common..legendary
		var wt: float = float(BASE_WEIGHT[key]) * pow(1.5, -(3.0 - float(i)) * s)
		w.append(wt)
		total += wt
	var r: float = randf() * total
	var acc: float = 0.0
	for i in range(w.size()):
		acc += float(w[i])
		if r < acc:
			return RARITY_DOWN[3 - i]
	return "common"


## 宝箱：按幸运滚一次品质，给一件。该档位池空就往下退。
func grant_from_chest(luck: float) -> ItemDef:
	var r: String = roll_rarity(luck)
	var start: int = RARITY_DOWN.find(r)
	if start < 0:
		start = RARITY_DOWN.size() - 1
	for i in range(start, RARITY_DOWN.size()):
		var d: ItemDef = random_of(RARITY_DOWN[i])
		if d != null:
			add(d.id, 1)
			return d
	return null


func owned_count() -> int:
	var n: int = 0
	for id in _stacks:
		n += int(_stacks[id])
	return n


func _rebuild_active() -> void:
	_active.clear()
	for id in _stacks:
		var d: ItemDef = _defs[id]
		if d.behavior == null:
			continue
		_active.append({"def": d, "stacks": int(_stacks[id])})


# ================================================================
#  事件分发
# ================================================================

func _on_hit(ev: HitEvent) -> void:
	for e in _active:
		(e["def"] as ItemDef).behavior.on_hit(self, e["def"], int(e["stacks"]), ev)


func _on_crit(ev: HitEvent) -> void:
	for e in _active:
		(e["def"] as ItemDef).behavior.on_crit(self, e["def"], int(e["stacks"]), ev)


func _on_kill(ev: HitEvent) -> void:
	for e in _active:
		(e["def"] as ItemDef).behavior.on_kill(self, e["def"], int(e["stacks"]), ev)


func _on_hurt(amount: float, from: Vector3) -> void:
	for e in _active:
		(e["def"] as ItemDef).behavior.on_hurt(self, e["def"], int(e["stacks"]), amount, from)


func _on_dodge() -> void:
	for e in _active:
		(e["def"] as ItemDef).behavior.on_dodge(self, e["def"], int(e["stacks"]))


func _process(delta: float) -> void:
	if ctx == null:
		return
	if not _active.is_empty():
		for e in _active:
			(e["def"] as ItemDef).behavior.on_tick(self, e["def"], int(e["stacks"]), delta)
	_update_minions(delta)


# ================================================================
#  召唤物（收魂幡 / 鬼仆 / 傀影）
# ================================================================
## 一个只有"追人 + 撞到就消失"的灵体。用弹体视觉槽位显示，
## 但不占武器的弹体预算太久 —— lifetime 到点自动回收。

func summon(pos: Vector3, damage: float, count: int, lifetime: float) -> void:
	for i in range(count):
		if _minions.size() >= MAX_MINIONS:
			return
		if ctx.orb_budget_left() <= 0:
			return
		var fx: int = ctx.vfx.orb_spawn(0, pos, 0.22, Vector3.FORWARD)
		ctx.claim_orb()
		_minions.append({
			"pos": pos,
			"target": -1,
			"left": lifetime,
			"damage": damage,
			"fx": fx,
			"speed": 12.0,
		})


func _update_minions(delta: float) -> void:
	if _minions.is_empty():
		return
	var i: int = 0
	while i < _minions.size():
		var m: Dictionary = _minions[i]
		m["left"] = float(m["left"]) - delta
		if float(m["left"]) <= 0.0:
			_kill_minion(i)
			continue
		var t: int = int(m["target"])
		if t < 0 or not ctx.is_valid(t):
			t = ctx.nearest(m["pos"], 30.0)
			m["target"] = t
			if t < 0:
				i += 1
				continue
		var to: Vector3 = ctx.aim_pos(t) - m["pos"]
		var d: float = to.length()
		if d < 1.1:
			ctx.hit(t, float(m["damage"]), &"item_summon", false)
			_kill_minion(i)
			continue
		var dir: Vector3 = to.normalized()
		var np: Vector3 = m["pos"] + dir * float(m["speed"]) * delta
		m["pos"] = np
		ctx.vfx.orb_move(0, int(m["fx"]), np)
		i += 1


func _kill_minion(i: int) -> void:
	ctx.vfx.orb_release(0, int(_minions[i]["fx"]))
	ctx.release_orb()
	_minions.remove_at(i)
