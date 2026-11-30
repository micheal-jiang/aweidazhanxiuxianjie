class_name HitEvent
extends RefCounted
## 一次命中/击杀的完整快照。
##
## ⚠️ 这个对象**是短命的**：发出后立刻被所有监听者读一遍，然后就没人该再引用它。
##    道具不许把它存起来，否则读到的是很久以前那次命中的数据。

## 被打的敌人槽位下标（EnemyManager 的内部下标）
var target: int = -1
## 本次实际造成的伤害（已经过暴击、护甲、增伤）
var damage: float = 0.0
## 这一下是否暴击
var crit: bool = false
## 这一下是否打死
var killed: bool = false
## 谁打的：武器 id / 道具 id / 状态 id。用来做「某个来源专属」的效果
var source_id: StringName = &""
## 命中点世界坐标
var pos: Vector3 = Vector3.ZERO
## 是否范围伤害命中（AoE）。用于区分「单体命中」和「爆炸蹭到」
var aoe: bool = false
## 目标是否精英
var elite: bool = false
## 目标被打之前的血量比例（0~1）。焚尽、战术镜这类要读它
var hp_ratio_before: float = 1.0


func _init(t: int = -1, dmg: float = 0.0) -> void:
	target = t
	damage = dmg
