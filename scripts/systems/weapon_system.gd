extends Node3D
class_name WeaponSystem
## 武器槽管理。**只管装/卸/升级**，不含任何武器行为。
##
## 每把武器是一个子节点（WeaponBase 的子类），自己跑冷却、自己打伤害。
## 加一把武器 = 加一个 WeaponDef 的 .tres，本类一行都不用改。
##
## 槽位上限照 Megabonk：起始 1 把，随进度最多 6 把。
## 满了以后再抽到新武器就不给装（roll 阶段就该过滤掉，这里只做最后一道）。

## 武器槽上限。对标 Megabonk：默认 2，解锁后最多 4。
## 我们还没有 meta 解锁系统，先用最终值 4。
const MAX_SLOTS: int = 4
## Megabonk 的初始槽位数（以后再接解锁）
const SLOTS_INITIAL: int = 2

var ctx: CombatContext = null
var _slots: Array[WeaponBase] = []
var _by_id: Dictionary = {}      # StringName -> WeaponBase


func setup(c: CombatContext) -> void:
	ctx = c


## 装备一把新武器。已有同 id 就升级。返回是否成功。
func equip(def: WeaponDef) -> bool:
	if def == null:
		return false
	if _by_id.has(def.id):
		return upgrade(def.id)
	if _slots.size() >= MAX_SLOTS:
		return false
	if def.behavior_scene == null:
		push_error("[Weapon] %s 没有配 behavior_scene -> 装不上" % def.id)
		return false
	var node: Node = def.behavior_scene.instantiate()
	var w := node as WeaponBase
	if w == null:
		push_error("[Weapon] %s 的 behavior_scene 根节点不是 WeaponBase" % def.id)
		node.queue_free()
		return false
	w.name = "W_%s" % def.id
	add_child(w)
	w.setup(ctx, def)
	_slots.append(w)
	_by_id[def.id] = w
	ctx.events.weapon_equipped.emit(def.id, 1)
	return true


func upgrade(id: StringName) -> bool:
	if not _by_id.has(id):
		return false
	return (_by_id[id] as WeaponBase).upgrade()


func has(id: StringName) -> bool:
	return _by_id.has(id)


## 卸掉全部武器（测试场重置用）。节点立刻释放，_by_id / _slots 一起清空。
func clear_all() -> void:
	for w in _slots:
		w.queue_free()
	_slots.clear()
	_by_id.clear()


## 所有已装备的武器实例（按装备顺序）
func slots() -> Array[WeaponBase]:
	return _slots


## 应用一次掷骰结果。upgrade_id 为空表示这次没词条，只加基础伤害。
func apply_roll(weapon_id: StringName, upgrade_id: StringName, mult: float) -> bool:
	var w: WeaponBase = get_weapon(weapon_id)
	if w == null:
		return false
	var u: WeaponUpgrade = null
	if upgrade_id != &"":
		for x in w.def.upgrades:
			if x.id == upgrade_id:
				u = x
				break
		if u == null:
			push_error("[Weapon] %s 没有词条 %s" % [weapon_id, upgrade_id])
			return false
	w.apply_roll(u, mult)
	return true


## 按 id 取武器实例。没有返回 null。
func get_weapon(id: StringName) -> WeaponBase:
	return _by_id.get(id) as WeaponBase


## 给某把武器加一层词条。返回 false 表示武器没装或词条已满级。
func apply_upgrade(weapon_id: StringName, upgrade_id: StringName) -> bool:
	var w: WeaponBase = get_weapon(weapon_id)
	if w == null:
		return false
	for u in w.def.upgrades:
		if u.id == upgrade_id:
			return w.apply_upgrade(u)
	push_error("[Weapon] %s 没有词条 %s" % [weapon_id, upgrade_id])
	return false


## 某条词条是否已满级（武器没装也算满级，因为它不可能出场）
func is_upgrade_maxed(weapon_id: StringName, upgrade_id: StringName) -> bool:
	var w: WeaponBase = get_weapon(weapon_id)
	if w == null:
		return true
	for u in w.def.upgrades:
		if u.id == upgrade_id:
			return w.is_upgrade_maxed(u)
	return true


func is_maxed(id: StringName) -> bool:
	if not _by_id.has(id):
		return false
	var w: WeaponBase = _by_id[id]
	return w.level >= w.def.max_level


func slots_full() -> bool:
	return _slots.size() >= MAX_SLOTS


func slot_count() -> int:
	return _slots.size()


## 结算面板 / HUD 用：[{name, level, max_level}]
func owned() -> Array:
	var out: Array = []
	for w in _slots:
		out.append({
			"name": w.def.display_name,
			"level": w.level,
			"max_level": w.def.max_level,
		})
	return out


func clear() -> void:
	for w in _slots:
		w.queue_free()
	_slots.clear()
	_by_id.clear()
