class_name ItemDef
extends Resource
## 一件道具。放 res://config/items/*.tres。
##
## 加一件道具 = 丢一个 .tres 进去。纯数值的填 stats 就完事；
## 要触发逻辑的再挂一个 behavior。
##
## 「份数」= 同一件道具能拿几次。megabonk 的叠加语义：
##   纯数值     线性叠（n 份 = n 倍）
##   几率触发   双曲叠（p = b/(b+k)），永远到不了 100%
##   伤害系数   线性叠

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var desc: String = ""

@export_enum("common", "rare", "epic", "legendary") var rarity: String = "common"

## 最多能拿几份。1 = 唯一
@export_range(1, 99) var max_stacks: int = 5

## 关掉 = 不进掉落池（依赖的系统还没做时用它，文件留着）
@export var enabled: bool = true

## 每份提供的属性加成。线性叠加。
@export var stats: Array[CardEffect] = []

## 触发逻辑。空 = 纯数值道具
@export var behavior: ItemBehavior = null
