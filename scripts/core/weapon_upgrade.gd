class_name WeaponUpgrade
extends Resource
## 武器词条。由 WeaponDef.upgrades 内联配置（用 sub_resource 写在武器 .tres 里）。
##
## 每条词条有自己的等级上限，加在**这把武器实例**上，不影响其他武器。
## 武器总等级（WeaponBase.level）只是"拿到过几次词条"的计数。

@export var id: StringName = &""
@export var title: String = ""
@export_multiline var desc: String = ""

## 作用字段，必须和 WeaponDef 的字段同名
@export_enum("damage", "cooldown", "speed", "max_range", "blast_radius",
		"projectile_count", "pierce", "bounce", "knockback") var field: String = "damage"
## add = 每级加 value；mul = 每级乘 (1 + value)，多级累乘
@export_enum("add", "mul") var op: String = "add"
@export var value: float = 1.0
@export var max_level: int = 3


## 第 level 级时这条词条带来的效果描述（HUD / 卡牌用）
func describe(level: int) -> String:
	if op == "add":
		return "%s +%s" % [title, String.num(value * level, 2)]
	return "%s ×%s" % [title, String.num(pow(1.0 + value, level), 2)]
