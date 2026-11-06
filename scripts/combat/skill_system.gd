extends Node
## 神通「万剑归宗」：按 Q 释放，冷却由 Progression.skill_cd 决定（通玄词条 −8%/层）
##
## 为什么单独一个节点而不是塞进 WeaponSystem：
##   WeaponSystem 负责"一次普攻怎么打"，神通负责"什么时候额外打一轮"，
##   两者的计时器生命周期不同。神通的伤害 / 判定 / 视觉全部复用
##   WeaponSystem.cast_volley()，不重复实现一套弹道。

@export var volley_count: int = 12       # 扇形里射几道剑气
@export var volley_fan_deg: float = 70.0 # 扇形总角度
@export var damage_ratio: float = 0.8    # 每道剑气 = 普攻伤害 × 该值

var _prog: Node = null
var _weapon: Node = null
var _cd: float = 0.0


func setup(prog: Node, weapon: Node) -> void:
	_prog = prog
	_weapon = weapon


## 剩余冷却（HUD 用）
func cooldown_left() -> float:
	return maxf(0.0, _cd)


func _process(delta: float) -> void:
	if _cd > 0.0:
		_cd -= delta
	if not Input.is_action_just_pressed("skill") or _cd > 0.0:
		return
	_cd = float(_prog.skill_cd)
	_weapon.cast_volley(volley_count, volley_fan_deg, damage_ratio)
