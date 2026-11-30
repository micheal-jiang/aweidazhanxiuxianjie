class_name ItemProc
extends ItemBehavior
## 通用「事件触发一次效果」。**一件道具 90% 的情况都是这个**：
##
##   命中/暴击/受击/击杀 → 掷一次概率 → 造成伤害（单体或范围）→ 可选施加状态
##
## 覆盖的例子：
##   巨力        2% 几率 ×20 伤害           hit   chance_flat 0.02  ratio 20
##   雷珠        26% 几率 0.4× 伤害 + 眩晕  hit   hyperbolic
##   冰魄        28% 几率 0.4× 伤害 + 冻结  hit   hyperbolic + status
##   力拳        13.8% 几率 AOE + 击退      hit   hyperbolic + radius
##   仙人掌      受击时环射 3 根刺           hurt  ratio×荆棘
##   毒桶        受击放毒圈                  hurt  AOE + status
##   判官匕      1% 秒杀（stacks 只加增伤）  hit   用 execute 分支
##
## 概率只有两种算法，不引入第三种：
##   hyperbolic  p = b/(b+k)，b = chance_base × 份数。永远到不了 1（除非 k=0）
##   linear      p = chance_per_stack × 份数，封顶 chance_cap
##
## ⚠️ 伤害里 `* stacks` 是刻意的：份数既提升触发率也提升伤害，
##    否则「再拿一份」只值一点点，玩家感受不到。

@export_enum("hit", "crit", "hurt", "kill") var trigger: String = "hit"

@export_group("触发概率")
@export_enum("hyperbolic", "linear", "always") var chance_mode: String = "hyperbolic"
## hyperbolic：每份的原始值；linear：每份的概率
@export var chance_base: float = 0.25
## hyperbolic 的常数 k：p = b/(b+k)
@export var chance_k: float = 0.6
@export_range(0.0, 1.0, 0.01) var chance_cap: float = 1.0

@export_group("伤害")
## 基准取自哪里：hit=本次伤害 / thorns=荆棘属性 / level=8+角色等级
@export_enum("hit", "thorns", "level") var base: String = "hit"
## 伤害 = 基准 × ratio × 份数 + flat × 份数
@export var damage_ratio: float = 0.0
@export var damage_flat: float = 0.0
## >0 时以命中点为中心炸一圈；0 = 只打当前目标
@export var radius: float = 0.0

@export_group("附加")
## 触发时给目标施加的状态（poison / ice / burn ...）
@export var apply_status: StringName = &""
@export var status_stacks: int = 1
## 内置冷却（秒）。0 = 不限制
@export var cooldown: float = 0.0
## 触发时按最大生命的比例回血（吸血手套 / 魔刃）
@export var heal_ratio: float = 0.0
## 触发时直接给一笔金币（金盾）
@export var gold_flat: float = 0.0
## 触发时直接抹掉目标（判官匕）。精英改为扣固定比例最大生命
@export var execute: bool = false
## 对玩家自己造成伤害（凯文）
@export var self_damage: float = 0.0
## 自伤时最低保留到几点血（凯文永远打不死自己）
@export var self_floor_hp: float = 1.0

var _cd: float = 0.0


func on_stacks_changed(_sys: Node, _def: ItemDef, _stacks: int) -> void:
	_cd = 0.0


func on_tick(_sys: Node, _def: ItemDef, _stacks: int, delta: float) -> void:
	if _cd > 0.0:
		_cd -= delta


func on_hit(sys: Node, def: ItemDef, stacks: int, ev: HitEvent) -> void:
	if trigger == "hit":
		_fire(sys, def, stacks, ev)


func on_crit(sys: Node, def: ItemDef, stacks: int, ev: HitEvent) -> void:
	if trigger == "crit":
		_fire(sys, def, stacks, ev)


func on_kill(sys: Node, def: ItemDef, stacks: int, ev: HitEvent) -> void:
	if trigger == "kill":
		_fire(sys, def, stacks, ev)


func on_hurt(sys: Node, def: ItemDef, stacks: int, amount: float, from: Vector3) -> void:
	if trigger != "hurt":
		return
	var ev := HitEvent.new(-1, amount)
	ev.pos = from
	_fire(sys, def, stacks, ev)


func _fire(sys: Node, def: ItemDef, stacks: int, ev: HitEvent) -> void:
	if _cd > 0.0:
		return

	# 受击触发没有"目标"，所以必须能自成一个中心
	var center: Vector3 = ev.pos if ev.target < 0 else sys.ctx.body_pos(ev.target)

	if not _roll(stacks):
		return

	_cd = cooldown
	if self_damage > 0.0:
		_hurt_self(sys, stacks)

	var dmg: float = _damage(sys, stacks, ev)
	if heal_ratio > 0.0:
		sys.ctx.prog.heal(sys.ctx.stats.value(&"max_hp") * heal_ratio * float(stacks))
	if gold_flat > 0.0:
		sys.ctx.prog.add_gold(gold_flat * float(stacks))
	if execute and ev.target >= 0:
		_kill(sys, ev.target)
		return
	if dmg <= 0.0 and apply_status == &"":
		return

	if radius > 0.0:
		if dmg > 0.0:
			sys.ctx.vfx.burst_impact(0, center, radius)
			sys.ctx.blast(center, radius, dmg, def.id)
		if apply_status != &"":
			_apply_status_area(sys, center, stacks)
	else:
		if ev.target >= 0:
			if dmg > 0.0:
				sys.ctx.hit(ev.target, dmg, def.id, true)
			if apply_status != &"":
				sys.ctx.dmg.apply_status(ev.target, apply_status, status_stacks * stacks)


func _roll(stacks: int) -> bool:
	match chance_mode:
		"always":
			return true
		"linear":
			var p: float = chance_base * float(stacks)
			return randf() < minf(p, chance_cap)
		_:
			var b: float = chance_base * float(stacks)
			if b <= 0.0:
				return false
			var p: float = b / (b + maxf(chance_k, 0.0001))
			return randf() < minf(p, chance_cap)


func _damage(sys: Node, stacks: int, ev: HitEvent) -> float:
	var b: float = 0.0
	match base:
		"thorns":
			b = sys.ctx.stats.value(&"thorns")
		"level":
			b = 8.0 + float(sys.ctx.prog.level)
		_:
			b = ev.damage
	return b * damage_ratio * float(stacks) + damage_flat * float(stacks)


func _apply_status_area(sys: Node, center: Vector3, stacks: int) -> void:
	var targets: Array = []
	sys.ctx.mgr.sphere_overlaps(center, radius, targets)
	for t in targets:
		sys.ctx.dmg.apply_status(int(t), apply_status, status_stacks * stacks)


## 处决：普通敌人直接抹掉，精英扣固定比例最大生命
func _kill(sys: Node, target: int) -> void:
	if sys.ctx.is_elite(target):
		sys.ctx.hit(target, sys.ctx.mgr.hp_max_of(target) * 0.02, &"execute", false)
		return
	sys.ctx.hit(target, 1.0e9, &"execute", false)


func _hurt_self(sys: Node, stacks: int) -> void:
	var dmg: float = self_damage * float(stacks)
	var p = sys.ctx.prog
	if float(p.hp) - dmg < self_floor_hp:
		dmg = maxf(0.0, float(p.hp) - self_floor_hp)
	if dmg > 0.0:
		p.take_damage(dmg)
