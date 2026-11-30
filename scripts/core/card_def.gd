class_name CardDef
extends Resource
## 一次升级选择。三类，用 kind 区分：
##
##   stat        改属性。23 条宝典全是这一类，effects 里写 add/mul。
##   weapon_new  装一把新武器。weapon_id 指 config/weapons 里的 id。
##   weapon_up   给已有武器升一级。
##
## 为什么合成一类：三选一的池子必须是**一个**列表。
## 分成「宝典池 / 武器池」两套抽取逻辑，就会有两套权重、两套满级判断，
## 加第三类的时候又得再抄一遍。这里只留一个池子，kind 决定出现条件。

@export var id: StringName = &""

@export var title: String = ""

## 卡片上的说明。写「这张牌改变了什么」，不重复数值。
@export_multiline var desc: String = ""

## 抽牌权重：common 10 / rare 5 / epic 2 / legendary 1
@export_enum("common", "rare", "epic", "legendary") var rarity: String = "common"

@export_enum("stat", "weapon_new", "weapon_up") var kind: String = "stat"

## kind = weapon_new / weapon_up 时指向的武器 id
@export var weapon_id: StringName = &""
## kind == "weapon_up" 时，指向 WeaponDef.upgrades 里的哪一条词条
@export var upgrade_id: StringName = &""

## ---- 运行时掷骰结果（只有动态生成的武器牌才有，静态配置卡都是默认值）----
## 骰子倍数 1~4。0 表示这张牌不是掷出来的。
var roll_mult: float = 0.0
## 这次掷骰抽到的词条 id。空 = 这次没抽到词条，只加基础伤害。
var roll_upgrade_id: StringName = &""

@export_range(1, 99) var max_level: int = 3

## 关掉 = 不进池子（文件留着，随时打开）
@export var enabled: bool = true

@export var effects: Array[CardEffect] = []
