class_name StatusDef
extends Resource
## 一种敌人状态的完整定义。纯数据，不含任何逻辑分支。
##
## 加一种新状态不需要改代码，字段组合就是全部行为：
##   减速       speed_mult < 1.0
##   燃烧       damage_per_sec > 0（按 tick_interval 结算，不吃暴击、不触发 on_hit）
##   叠层标记   max_stacks > 1，叠满时触发 trigger=on_status_full 的效果
##   被消费     由 EffectDef.consume_status 描述 —— 状态本身不关心自己怎么被消费
##
## 文件放 res://config/statuses/*.tres，DamageSystem 启动时按文件名排序全部加载。

@export var id: StringName = &""
@export var display_name: String = ""

@export_group("时间")
## 每次施加都会把剩余时间刷回 duration（刷新而不是叠加）
@export_range(0.1, 60.0, 0.1) var duration: float = 3.0
## 最大层数。1 = 不可叠层
@export_range(1, 20) var max_stacks: int = 1

@export_group("行为")
## 移速倍率：1.0 = 不减速，0.55 = 只剩 55% 速度
@export_range(0.05, 1.0, 0.05) var speed_mult: float = 1.0
## 每跳伤害 = damage_per_sec × tick_interval × 当前层数。0 = 不造成伤害
@export_range(0.0, 200.0, 0.5) var damage_per_sec: float = 0.0
@export_range(0.05, 5.0, 0.05) var tick_interval: float = 0.5

@export_group("视觉")
## 带该状态的敌人用这个颜色自发光，用来在战场上一眼看出谁身上挂着什么
@export var color: Color = Color(1, 1, 1, 1)
## 自发光强度，0 = 不染色
@export_range(0.0, 8.0, 0.1) var emission_energy: float = 0.0
