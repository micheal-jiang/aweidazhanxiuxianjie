class_name CharacterDef
extends Resource
## 一个可选角色。放 res://config/characters/*.tres。
##
## 角色 = 起始武器 + 一组「每级成长」。这是幸存者类最便宜也最有效的一层：
## 20 个角色里 14 个只是"某项属性 +1%/级"，玩家体感却完全不同开局。
##
## ⚠️ 每级成长走 StatSheet，**不写死公式**。
##    加数值改 .tres，不加代码。

@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var desc: String = ""

## 起始武器 id（config/weapons 里的 id）
@export var start_weapon: StringName = &""

## 开局一次性加成
@export var base_stats: Array[CardEffect] = []

## 每级成长（实际加成 = value × 当前等级）
@export var per_level: Array[CardEffect] = []

@export var enabled: bool = true
