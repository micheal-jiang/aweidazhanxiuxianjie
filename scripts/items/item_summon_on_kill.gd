class_name ItemSummonOnKill
extends ItemBehavior
## 击杀时召唤 N 个追踪灵体。覆盖：收魂幡、鬼仆、傀影。
##
## 灵体本身由 ItemSystem 统一维护（一个共享的小投射物池），
## 这里只负责"什么时候召、召几个、伤害多少"。

@export var count_base: int = 2
@export var count_per_stack: int = 0
@export var damage_ratio: float = 1.75
## 单只伤害 = ((8 + 等级) × ratio × 份数 - 9)
@export var damage_sub: float = 9.0
@export var lifetime: float = 3.5


func on_kill(sys: Node, def: ItemDef, stacks: int, _ev: HitEvent) -> void:
	var n: int = count_base + count_per_stack * (stacks - 1)
	if n <= 0:
		return
	var dmg: float = maxf(1.0, (8.0 + float(sys.ctx.prog.level)) * damage_ratio * float(stacks) - damage_sub)
	sys.summon(sys.ctx.player.global_position, dmg, n, lifetime)
