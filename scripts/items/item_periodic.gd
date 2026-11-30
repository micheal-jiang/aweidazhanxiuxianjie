class_name ItemPeriodic
extends ItemBehavior
## 每 N 秒自动做一件事。和 ItemProc 的区别是：**不需要任何事件触发**，纯计时。
##
## 覆盖：灵核（自动向敌人发弹）、圣光（周期光爆）、圣经（治疗转伤害）。
##
## 间隔随份数变短（interval / 份数），这是 megabonk 的做法：
## 多拿一份 = 更频繁，而不是伤害更高。伤害只按 damage_ratio × 份数 涨。

@export var interval: float = 15.0
## 伤害 = (8 + 等级) × ratio × 份数
@export var damage_ratio: float = 1.0
## 以玩家为中心的范围半径
@export var radius: float = 4.0
## 每次炸几个目标（0 = 范围内全部）
@export var max_targets: int = 0

var _t: float = 0.0


func on_stacks_changed(_sys: Node, _def: ItemDef, _stacks: int) -> void:
	_t = 0.0


func on_tick(sys: Node, def: ItemDef, stacks: int, delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = maxf(0.15, interval / float(maxi(stacks, 1)))
	_fire(sys, def, stacks)


func _fire(sys: Node, def: ItemDef, stacks: int) -> void:
	var dmg: float = (8.0 + float(sys.ctx.prog.level)) * damage_ratio * float(stacks)
	var center: Vector3 = sys.ctx.player.global_position
	var targets: Array = []
	sys.ctx.mgr.sphere_overlaps(center, radius, targets)
	if targets.is_empty():
		return
	targets.sort_custom(func(a, b):
		return sys.ctx.body_pos(int(a)).distance_squared_to(center) \
				< sys.ctx.body_pos(int(b)).distance_squared_to(center))
	var n: int = targets.size() if max_targets <= 0 else mini(max_targets, targets.size())
	sys.ctx.vfx.burst_impact(0, center, radius * 0.7)
	for i in range(n):
		sys.ctx.hit(int(targets[i]), dmg, def.id, true)
