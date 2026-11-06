class_name EffectDef
extends Resource
## 一个"效果"的完整配置。DamageSystem 按 trigger 分类执行，不含任何效果专属代码。
##
## 加一个新效果不用写代码，填几行数据就是一条新技能：
##   命中点燃   trigger=on_hit          apply_status=burn
##   命中减速   trigger=on_hit          apply_status=slow   chance=0.35
##   标记爆裂   trigger=on_status_full  require_status=mark  aoe_radius=3.5
##              damage_ratio=0.8  consume_status=mark  consume_per_stack=0.15
##
## 文件放 res://config/effects/*.tres，按文件名排序加载（排序保证触发顺序稳定）。

@export var id: StringName = &""
## on_hit          每次直接伤害命中
## on_kill         直接伤害击杀（持续伤害致死不算 —— 否则燃烧会自己触发自己）
## on_status_full  某个状态刚叠满层的那一次
## on_interval     每隔 interval 秒触发一次，以玩家为中心（光环类）
@export_enum("on_hit", "on_kill", "on_status_full", "on_interval") var trigger: String = "on_hit"
@export_range(0.0, 1.0, 0.01) var chance: float = 1.0
## 仅 on_interval 使用：触发间隔（秒）
@export_range(0.05, 5.0, 0.05) var interval: float = 0.5

@export_group("词条联动")
## 填了词条 id 时：伤害 × 该词条层数，且层数为 0 时整条效果不执行。
## 例：护体罡气填 "aura"，没点这张卡就完全没有光环。
@export var scale_by_perk: StringName = &""

@export_group("状态")
## 只在目标带该状态时才触发；空 = 无条件。
## on_status_full 时这里必须填"是哪种状态满了"，否则不会执行。
@export var require_status: StringName = &""
## 触发时给目标施加的状态；空 = 不施加
@export var apply_status: StringName = &""
@export_range(0, 20) var status_stacks: int = 1
## 触发时消费掉的状态（层数清零）；空 = 不消费
@export var consume_status: StringName = &""
## 每消费一层，额外伤害 = 基准伤害 × 该值
@export_range(0.0, 5.0, 0.05) var consume_per_stack: float = 0.0

@export_group("伤害")
## 附加伤害 = 基准伤害 × 该值
@export_range(0.0, 5.0, 0.05) var damage_ratio: float = 0.0
## > 0 时以目标位置为中心做球形 AoE，否则只打目标自己
@export_range(0.0, 20.0, 0.5) var aoe_radius: float = 0.0

@export_group("治疗")
## 触发时给玩家回复的生命值，会再 × scale_by_perk 层数。0 = 不治疗。
## ⚠️ 纯治疗效果没有任何伤害，所以 DamageSystem._exec() 里的治疗结算
##    必须放在"extra <= 0 就 return"之前，否则永远执行不到。
@export_range(0.0, 100.0, 0.5) var heal_amount: float = 0.0
