class_name WeaponBase
extends Node3D
## 一把武器的运行时。**只做三件事**：计时、算数、把命中交给 DamageSystem。
##
## 子类只实现 _try_fire()。其余（冷却、伤害、数量、体积、射程、击退、暴击）
## 全部在这里统一算 —— 否则 30 把武器会有 30 套算法，改一个数值要改 30 处。
##
## 三层数值里的「Weapon Stat」就是本类：
##   damage()       武器面板伤害（随武器等级涨）
##   final_damage() 武器面板 × 角色伤害倍率
## 角色属性（宝典/道具/角色被动）一律从 ctx.stats 读，不在武器里存。

## 武器每升一级，面板伤害 +12%（加性）
## 武器等级不再自带伤害成长 —— 等级只是"拿到过几次词条"的计数。
## 所有成长都来自词条掷骰（对标 Megabonk）。
## 删掉这个常量后，没配词条的武器伤害恒等于 def.damage。

var def: WeaponDef = null
var level: int = 1
var ctx: CombatContext = null

var _cd: float = 0.0

## 词条加成。key = WeaponUpgrade.field，value = Vector2(加法累计, 乘法累计-1)
## 只作用于**这个实例**，不影响同类武器的其他实例。
## 一次攻击的多发弹体在时间上散开的窗口占比。
## 0.5 = 前一半冷却时间把 N 发均匀打完，后一半是间隙（不发射）。
const BURST_WINDOW: float = 0.5

## 每次升级必加的伤害步长（再乘骰子倍数）
const BASE_DAMAGE_STEP: float = 1.0
## 第一骰：这次升级带词条的概率
const UPGRADE_CHANCE: float = 0.6

var _bonus: Dictionary = {}
## 每条词条各自升到几级。key = String(upgrade.id)
var _upgrade_levels: Dictionary = {}

## 射击阶段状态：本轮还剩几发、距离下一发多久、两发间隔
var _burst_left: int = 0
var _burst_timer: float = 0.0
var _burst_gap: float = 0.0
## 本轮第几发（0-based）。子类用它做扇形分布，不再自己循环。
var _burst_index: int = 0


func setup(c: CombatContext, d: WeaponDef) -> void:
	ctx = c
	def = d
	level = 1
	_cd = 0.0


func _process(delta: float) -> void:
	if ctx == null or def == null:
		return

	# 阶段 1：射击中 —— 按间隔把本轮剩余的发数打出去
	if _burst_left > 0:
		_burst_timer -= delta
		if _burst_timer <= 0.0:
			if _try_fire():
				_burst_left -= 1
				_burst_index += 1
				_burst_timer += _burst_gap
			else:
				# 没目标（或预算不够），本轮作废，等下一个冷却周期
				_burst_left = 0
		return

	# 阶段 2：间隙 —— 不发射，等冷却
	_cd -= delta
	if _cd <= 0.0:
		_start_burst()


## 开始一轮射击。firing window 内把 N 发均匀打完，剩下的时间是间隙。
func _start_burst() -> void:
	var n: int = burst_count()
	var cd: float = cooldown()
	_cd = cd
	_burst_left = n
	_burst_index = 0
	_burst_timer = 0.0
	# n 发均匀分布在 cd * BURST_WINDOW 之内；n == 1 时立刻打出去
	_burst_gap = (cd * BURST_WINDOW) / float(n) if n > 1 else 0.0


## 本轮要分几次发出去。默认 1（一次发完）。
## 投射物类覆写成 count()：多颗火球在时间上依次飞出去，而不是同一帧叠在一起。
func burst_count() -> int:
	return 1


## 子类实现。返回是否真的开火了。
func _try_fire() -> bool:
	push_error("[Weapon] %s 没实现 _try_fire()" % def.id)
	return false


func upgrade() -> bool:
	if level >= def.max_level:
		return false
	level += 1
	if ctx != null and ctx.events != null:
		ctx.events.weapon_equipped.emit(def.id, level)
	return true


## 词条加成：先加后乘。没有词条时就是 base，不影响原有数值。
func _u(field: String, base: float) -> float:
	var v: Vector2 = _bonus.get(field, Vector2.ZERO)
	return (base + v.x) * (1.0 + v.y)


## 加一层词条。返回 false 表示这条已满级。
## 同时推进武器总等级（封顶 def.max_level）—— 武器等级就是"拿到过几次词条"。
func apply_upgrade(u: WeaponUpgrade) -> bool:
	var key := String(u.id)
	var lv: int = int(_upgrade_levels.get(key, 0))
	if lv >= u.max_level:
		return false
	_upgrade_levels[key] = lv + 1
	var v: Vector2 = _bonus.get(u.field, Vector2.ZERO)
	if u.op == "add":
		v.x += u.value
	else:
		# 每级 ×(1+value)，多级累乘
		v.y = (1.0 + v.y) * (1.0 + u.value) - 1.0
	_bonus[u.field] = v
	if level < def.max_level:
		level += 1
	if ctx != null and ctx.events != null:
		ctx.events.weapon_equipped.emit(def.id, level)
	return true


## 单次升级掷三次骰，返回结果（只计算，不应用）。
##   { "mult": float, "upgrade": WeaponUpgrade 或 null, "rarity": String }
## mult 1~4，用立方分布让低倍率更常见：白(1~2) ≈69% / 蓝(2~3) ≈18% / 红(3~4) ≈13%
func roll_upgrade() -> Dictionary:
	var mult: float = 1.0 + 3.0 * pow(randf(), 3.0)

	# 第一骰：这次有没有词条
	var u: WeaponUpgrade = null
	if randf() < UPGRADE_CHANCE:
		var avail: Array = []
		for x in def.upgrades:
			if not is_upgrade_maxed(x):
				avail.append(x)
		if not avail.is_empty():
			u = avail[randi() % avail.size()]

	var rarity := "common"
	if mult >= 3.0:
		rarity = "epic"
	elif mult >= 2.0:
		rarity = "rare"
	return {"mult": mult, "upgrade": u, "rarity": rarity}


## 应用一次掷骰结果：基础伤害一定加，词条（如果有）按倍数加。
func apply_roll(u: WeaponUpgrade, mult: float) -> void:
	# 基础伤害：每次升级都涨，这是保底成长
	var v: Vector2 = _bonus.get("damage", Vector2.ZERO)
	v.x += BASE_DAMAGE_STEP * mult
	_bonus["damage"] = v

	if u != null:
		var key := String(u.id)
		var lv: int = int(_upgrade_levels.get(key, 0))
		if lv < u.max_level:
			_upgrade_levels[key] = lv + 1
			var bv: Vector2 = _bonus.get(u.field, Vector2.ZERO)
			if u.op == "add":
				bv.x += u.value * mult
			else:
				bv.y = (1.0 + bv.y) * (1.0 + u.value * mult) - 1.0
			_bonus[u.field] = bv

	if level < def.max_level:
		level += 1
	if ctx != null and ctx.events != null:
		ctx.events.weapon_equipped.emit(def.id, level)


func upgrade_level(id: StringName) -> int:
	return int(_upgrade_levels.get(String(id), 0))


func is_upgrade_maxed(u: WeaponUpgrade) -> bool:
	return upgrade_level(u.id) >= u.max_level


# ================================================================
#  数值（唯一出口，子类不许自己乘）
# ================================================================

## 实际攻击间隔 = 武器冷却 ÷ 角色攻速
func cooldown() -> float:
	var asp: float = maxf(_stat(&"attack_speed"), 0.05)
	return maxf(0.03, _u("cooldown", def.cooldown) / asp)


## 武器面板伤害（含武器等级成长）
func damage() -> float:
	return _u("damage", def.damage)


## 实际伤害 = 面板 × 角色伤害倍率
func final_damage() -> float:
	return damage() * _stat(&"damage_mult")


## 单次发射数量 = 武器基础个 +（角色投射物数 - 1）
func count() -> int:
	var extra: int = int(_stat(&"projectile_count")) - 1
	return maxi(1, int(_u("projectile_count", float(def.projectile_count))) + extra)


func size_mult() -> float:
	return maxf(0.01, _stat(&"size"))


func speed_value() -> float:
	return _u("speed", def.speed) * maxf(0.01, _stat(&"projectile_speed"))


func range_value() -> float:
	return _u("max_range", def.max_range) * maxf(0.01, _stat(&"size"))


## 命中爆炸半径（0 = 不爆炸）
func blast_value() -> float:
	return _u("blast_radius", def.blast_radius) * size_mult()


## 光环 / 环绕 / 布置 的实际半径
func radius_value() -> float:
	return def.radius * size_mult()


## 元素索引。子类用它决定弹体和爆炸染什么色，不再各自写死 0。
func elem() -> int:
	return def.element_index()


func knockback_value() -> float:
	return _u("knockback", def.knockback) * maxf(0.0, _stat(&"knockback"))


func pierce_value() -> int:
	return maxi(1, int(_u("pierce", float(def.pierce))))


func bounce_value() -> int:
	return maxi(0, int(_u("bounce", float(def.bounce))) + int(_stat(&"bounce")))


func _stat(k: StringName) -> float:
	if ctx == null or ctx.stats == null:
		return 0.0
	return ctx.stats.value(k)


# ================================================================
#  通用动作（子类共用，避免各写一遍）
# ================================================================

## 打一个目标。返回是否击杀。
## 活下来才会被推开 —— 死了再推是白算一遍位置。
func hit_one(target: int, amount: float, aoe: bool = false) -> bool:
	if not ctx.is_valid(target):
		return false
	var killed: bool = ctx.hit(target, amount, def.id, aoe, def.crit_bonus)
	if not killed:
		ctx.knock(target, ctx.player.global_position, knockback_value())
	return killed


## 以某点为中心炸一圈。返回击杀数。活下来的被从爆心推开。
func hit_blast(center: Vector3, radius: float, amount: float, exclude: int = -1) -> int:
	return ctx.blast(center, radius, amount, def.id, knockback_value(), exclude)


## 朝目标的水平方向。弹道武器贴地飞，所以只要水平分量。
## 水平方向（y 拍平）。近战横扫用这个 —— 刀是绕身体转的，不该上下飘。
func dir_flat_to(target: int, from: Vector3) -> Vector3:
	var p: Vector3 = ctx.aim_pos(target)
	var d := Vector3(p.x - from.x, 0.0, p.z - from.z)
	return d.normalized() if d.length_squared() > 0.0001 else Vector3.FORWARD


## 3D 方向，含高度差。投射物用这个。
## 用 dir_flat_to 的话，敌人站高一点（沙丘、台阶）就永远打不到 ——
## 火球会从敌人脚底下水平飞过去。
func dir_to(target: int, from: Vector3) -> Vector3:
	var p: Vector3 = ctx.aim_pos(target)
	var d := p - from
	return d.normalized() if d.length_squared() > 0.0001 else Vector3.FORWARD


## 相机右向量（横向散布用）。相机俯仰时它仍是水平的。
func cam_right() -> Vector3:
	var r: Vector3 = ctx.cam.global_basis.x
	return r.normalized() if r.length_squared() > 0.000001 else Vector3.RIGHT



