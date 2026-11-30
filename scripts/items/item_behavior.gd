class_name ItemBehavior
extends Resource
## 一件道具的**触发逻辑**。纯数值道具不需要它（ItemDef.stats 就够）。
##
## 为什么是 Resource 而不是 Node：
##   道具没有位置、没有可见外观、不参与场景树，它只是一段"事件来了做点什么"的逻辑。
##   用 Resource 可以直接写进 .tres，加道具不用动代码，也不用 set_script()。
##
## ⚠️ 每个 .tres 里的 behavior 是**唯一实例**，内部状态（冷却、计数）可以直接存在自己身上。
##    一件道具一个文件，不会串。
##
## 参数约定：
##   sys      ItemSystem，拿 ctx / 工具
##   def      自己的 ItemDef
##   stacks   当前持有份数（1 份 = 一层）

func on_hit(_sys: Node, _def: ItemDef, _stacks: int, _ev: HitEvent) -> void:
	pass


func on_crit(_sys: Node, _def: ItemDef, _stacks: int, _ev: HitEvent) -> void:
	pass


func on_kill(_sys: Node, _def: ItemDef, _stacks: int, _ev: HitEvent) -> void:
	pass


func on_hurt(_sys: Node, _def: ItemDef, _stacks: int, _amount: float, _from: Vector3) -> void:
	pass


func on_dodge(_sys: Node, _def: ItemDef, _stacks: int) -> void:
	pass


## 每帧。只有真正需要连续计时的道具才用（周期触发、状态轮询）。
func on_tick(_sys: Node, _def: ItemDef, _stacks: int, _delta: float) -> void:
	pass


## 份数变化时调一次（拾取新的一份）。用于重置内部状态。
func on_stacks_changed(_sys: Node, _def: ItemDef, _stacks: int) -> void:
	pass
