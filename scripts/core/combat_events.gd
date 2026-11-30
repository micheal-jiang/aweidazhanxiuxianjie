extends Node
class_name CombatEvents
## 战斗事件总线。**唯一职责：转发**。不判断、不结算、不持有状态。
##
## 为什么要有它：
##   85 件道具里 54 件是「命中/暴击/击杀/受击时做点什么」。
##   没有总线的话，每件道具都要去改 DamageSystem / Player / EnemyManager，
##   加第 55 件的时候没人说得清它挂在哪。
##
## 谁发：
##   DamageSystem  -> hit_landed / crit_landed / kill_happened / heal
##   Player        -> hurt / dodged
##   WeaponBase    -> fired
##   Progression   -> level_up / stage_enter
## 谁收：
##   ItemSystem（再分发给每件持有的道具）、HUD、成就等
##
## ⚠️ 监听者必须**只读** HitEvent，不许修改。要加伤害请发新的伤害请求，
##    否则同一份伤害会被改两遍，而且顺序不确定。

## 直接伤害命中（不含持续伤害 tick）
signal hit_landed(ev: HitEvent)
## 命中的那一下是暴击
signal crit_landed(ev: HitEvent)
## 直接伤害击杀
signal kill_happened(ev: HitEvent)
## 玩家受伤。amount 是扣完护甲/护盾后的实际扣血值
signal player_hurt(amount: float, from: Vector3)
## 玩家闪避成功
signal player_dodged()
## 玩家被治疗
signal player_healed(amount: float)
## 任意武器开火（含副武器）
signal weapon_fired(weapon_id: StringName, pos: Vector3, dir: Vector3)
## 范围爆炸。**只在 CombatContext.blast 里发**，那是全项目唯一的 AoE 入口，
## 所以"有爆炸"这件事不会漏也不会重。
signal explosion(pos: Vector3, radius: float)
## 武器装上了 / 升了一级
signal weapon_equipped(weapon_id: StringName, level: int)
## 玩家升级
signal level_up(new_level: int)
## 进入新关卡
signal stage_enter(stage: int)

## 拾到东西（金币）。音效用，不参与任何数值结算。
signal pickup_taken(kind: StringName, amount: float)
