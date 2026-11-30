extends SceneTree
## 生成 config/cards/*.tres —— 23 条宝典变成 22 张牌（混沌诀待做，enabled=false）。
## 跑法：godot --headless --path . --script tools/gen_cards.gd
##
## 数值口径来自 Megabonk：Common 品质每级的值。
## 品质放大（Rare ×1.4 / Epic ×1.6 / Legendary ×2.0）留给「稀有度管强度」那一层，
## 不写进 .tres —— 否则同一张牌会出现两套数值。

const OUT: String = "res://config/cards"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var n: int = 0
	for i in range(TABLE.size()):
		var d: Dictionary = TABLE[i]
		if _write(d, i):
			n += 1
	print("[gen_cards] 生成 %d 张，其中启用 %d 张" % [n, _enabled_count()])
	quit()


func _enabled_count() -> int:
	var n := 0
	for d in TABLE:
		if bool(d.get("on", true)):
			n += 1
	return n


func _write(d: Dictionary, idx: int) -> bool:
	var c := CardDef.new()
	c.id = StringName(d["id"])
	c.title = d["title"]
	c.desc = d["desc"]
	c.rarity = d["rarity"]
	c.kind = "stat"
	c.max_level = int(d["max"])
	c.enabled = bool(d.get("on", true))

	for e in d["fx"]:
		var ef := CardEffect.new()
		ef.key = StringName(e[0])
		ef.op = e[1]
		ef.value = float(e[2])
		c.effects.append(ef)

	var path: String = "%s/%02d_%s.tres" % [OUT, idx, d["id"]]
	var err: int = ResourceSaver.save(c, path)
	if err != OK:
		push_error("[gen_cards] 保存失败 %s: %d" % [path, err])
		return false
	return true


## [id, 标题, 说明, 稀有度, 上限, 效果表]
const TABLE: Array = [
	# ---------------- common ----------------
	{"id": "tome_agility", "title": "御风诀", "desc": "身法轻了，走位和风筝都更从容。",
		"rarity": "common", "max": 8, "fx": [[&"move_speed", "mul", 1.15]]},
	{"id": "tome_cooldown", "title": "疾攻诀", "desc": "所有武器出手更快。",
		"rarity": "common", "max": 8, "fx": [[&"attack_speed", "mul", 1.075]]},
	{"id": "tome_damage", "title": "破妄诀", "desc": "所有伤害整体抬高，是每一套输出的地基。",
		"rarity": "common", "max": 8, "fx": [[&"damage_mult", "mul", 1.08]]},
	{"id": "tome_evasion", "title": "流云诀", "desc": "有几率完全闪掉一次攻击。",
		"rarity": "common", "max": 8, "fx": [[&"evasion", "add", 0.10]]},
	{"id": "tome_health", "title": "固元诀", "desc": "拓宽经脉，生命上限提高。",
		"rarity": "common", "max": 8, "fx": [[&"max_hp", "add", 25.0]]},
	{"id": "tome_precision", "title": "破锋诀", "desc": "击中要害的概率提高。超过满值会转成超级暴击。",
		"rarity": "common", "max": 8, "fx": [[&"crit_chance", "add", 0.07]]},
	{"id": "tome_projspeed", "title": "流光诀", "desc": "飞出去的都更快，命中更稳、射得更远。",
		"rarity": "common", "max": 8, "fx": [[&"projectile_speed", "mul", 1.15]]},
	{"id": "tome_regen", "title": "回春诀", "desc": "持续自行恢复生命。",
		"rarity": "common", "max": 8, "fx": [[&"hp_regen", "add", 40.0]]},
	{"id": "tome_size", "title": "巨灵诀", "desc": "所有攻击的体积与作用范围变大。",
		"rarity": "common", "max": 8, "fx": [[&"size", "mul", 1.10]]},
	{"id": "tome_xp", "title": "悟道诀", "desc": "悟性提升，经验获取加快（全局十倍封顶）。",
		"rarity": "common", "max": 8, "fx": [[&"xp_gain", "mul", 1.07]]},

	# ---------------- rare ----------------
	{"id": "tome_armor", "title": "玄甲诀", "desc": "硬抗伤害的能力提升。收益递减，永远到不了免疫。",
		"rarity": "rare", "max": 6, "fx": [[&"armor", "add", 0.12]]},
	{"id": "tome_attraction", "title": "摄物诀", "desc": "隔空摄物的范围大幅扩张。",
		"rarity": "rare", "max": 6, "fx": [[&"pickup_range", "mul", 1.75]]},
	{"id": "tome_bloody", "title": "噬血诀", "desc": "造成伤害时按比例回血。",
		"rarity": "rare", "max": 6, "fx": [[&"lifesteal", "add", 0.10]]},
	{"id": "tome_duration", "title": "长明诀", "desc": "一切持续效果维持更久。",
		"rarity": "rare", "max": 6, "fx": [[&"duration", "mul", 1.15]]},
	{"id": "tome_luck", "title": "天机诀", "desc": "天机偏向你，奖励的品质整体上移。",
		"rarity": "rare", "max": 6, "fx": [[&"luck", "add", 0.08]]},
	{"id": "tome_knockback", "title": "震荡诀", "desc": "所有攻击把敌人推得更远。本身没有击退的武器不受影响。",
		"rarity": "rare", "max": 6, "fx": [[&"knockback", "mul", 1.20]]},
	{"id": "tome_quantity", "title": "万剑诀", "desc": "每次出手多一发。对所有武器都生效。",
		"rarity": "rare", "max": 6, "fx": [[&"projectile_count", "add", 1.0]]},
	{"id": "tome_shield", "title": "罡气诀", "desc": "外放罡气挡伤害，脱战后自行重聚。",
		"rarity": "rare", "max": 6, "fx": [[&"shield", "add", 25.0]]},
	{"id": "tome_thorns", "title": "刺甲诀", "desc": "被贴身时反弹伤害给对面。",
		"rarity": "rare", "max": 6, "fx": [[&"thorns", "add", 15.0]]},

	# ---------------- epic ----------------
	{"id": "tome_chaos", "title": "混沌诀", "desc": "每次升级随机强化一项属性。",
		"rarity": "epic", "max": 4, "on": false,
		"fx": [[&"damage_mult", "mul", 1.12]]},
	{"id": "tome_cursed", "title": "渡劫诀", "desc": "引雷劫加身：敌人更强，收获也更多。",
		"rarity": "epic", "max": 4, "fx": [[&"difficulty", "add", 0.035]]},
	{"id": "tome_golden", "title": "聚财诀", "desc": "击杀与开箱的金币收益提高。",
		"rarity": "epic", "max": 4, "fx": [[&"gold_gain", "mul", 1.12]]},
	{"id": "tome_silver", "title": "聚宝诀", "desc": "局外银币的结算倍率提高。",
		"rarity": "epic", "max": 4, "fx": [[&"silver_gain", "mul", 1.12]]},
]
