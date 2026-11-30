extends SceneTree
## 生成 config/characters/*.tres —— 20 个角色。
## 跑法：godot --headless --path . --script tools/gen_characters.gd
##
## 20 个里 14 个是「某项属性 +N/级」，这是照抄 megabonk 的结构：
## 角色被动不需要花活，它只要让"开局那一下"不一样就够了。
## 剩下 6 个有真机制（速度累积 / 格挡 / 金币转伤 / 传染 / 闪避处决 / 滞空），
## 那些机制我们还没有，先用最接近的属性顶着，并在说明里写实话。

const OUT: String = "res://config/characters"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var n := 0
	for d in TABLE:
		if _write(d):
			n += 1
	print("[gen_characters] 生成 %d 个" % n)
	quit()


func _write(d: Dictionary) -> bool:
	var c := CharacterDef.new()
	c.id = StringName(d["id"])
	c.display_name = d["name"]
	c.desc = d["desc"]
	c.start_weapon = StringName(d["weapon"])
	for e in d.get("per", []):
		var ef := CardEffect.new()
		ef.key = StringName(e[0])
		ef.op = e[1]
		ef.value = float(e[2])
		c.per_level.append(ef)
	for e in d.get("base", []):
		var ef := CardEffect.new()
		ef.key = StringName(e[0])
		ef.op = e[1]
		ef.value = float(e[2])
		c.base_stats.append(ef)

	var path: String = "%s/%s.tres" % [OUT, d["id"]]
	var err: int = ResourceSaver.save(c, path)
	if err != OK:
		push_error("[gen_characters] 保存失败 %s: %d" % [path, err])
		return false
	print("  %s  %s  起始武器=%s" % [d["id"], d["name"], d["weapon"]])
	return true


const TABLE: Array = [
	{"id": "fox", "name": "灵狐", "weapon": "firestaff",
		"desc": "天生近天机。幸运随等级成长，更容易开出好东西。",
		"per": [[&"luck", "add", 0.015]]},
	{"id": "sir_oofie", "name": "铁卫", "weapon": "sword",
		"desc": "起步最稳。护甲随等级成长，收益递减但永远不亏。",
		"per": [[&"armor", "add", 0.010]]},
	{"id": "calcium", "name": "骨修", "weapon": "bone",
		"desc": "越跑越快。移速随等级成长。",
		"per": [[&"move_speed", "add", 0.015]]},
	{"id": "megachad", "name": "大能", "weapon": "aura",
		"desc": "罡气外放。护盾随等级成长，脱战自行重聚。",
		"per": [[&"shield", "add", 2.0]]},
	{"id": "ogre", "name": "巨魔", "weapon": "axe",
		"desc": "蛮力。伤害随等级成长。",
		"per": [[&"damage_mult", "add", 0.015]]},
	{"id": "cl4nk", "name": "机巧", "weapon": "revolver",
		"desc": "精密构装。暴击率随等级成长。",
		"per": [[&"crit_chance", "add", 0.010]]},
	{"id": "athena", "name": "战姬", "weapon": "aegis",
		"desc": "以攻代守。荆棘随等级成长，贴脸最赚。",
		"per": [[&"thorns", "add", 2.0]]},
	{"id": "robinette", "name": "金算", "weapon": "bow",
		"desc": "算盘打得响。金币收益随等级成长。",
		"per": [[&"gold_gain", "add", 0.010]]},
	{"id": "monke", "name": "猿公", "weapon": "bananarang",
		"desc": "筋骨结实。生命上限随等级成长。",
		"per": [[&"max_hp", "add", 2.0]]},
	{"id": "tony", "name": "迅影", "weapon": "dagger",
		"desc": "眼疾手快。拾取范围随等级大幅扩张。",
		"per": [[&"pickup_range", "mul", 1.02]]},
	{"id": "bush", "name": "灌木", "weapon": "sniper",
		"desc": "一枪入魂。暴击伤害随等级成长。",
		"per": [[&"crit_damage", "add", 0.005]]},
	{"id": "birdo", "name": "浮羽", "weapon": "tornado",
		"desc": "身轻如羽。伤害随等级成长。",
		"per": [[&"damage_mult", "add", 0.010]]},
	{"id": "noelle", "name": "霜女", "weapon": "frostwalker",
		"desc": "寒气外扩。攻击体积随等级成长。",
		"per": [[&"size", "mul", 1.010]]},
	{"id": "amog", "name": "毒君", "weapon": "poisonflask",
		"desc": "百毒缠身。伤害随等级成长。",
		"per": [[&"damage_mult", "add", 0.010]]},
	{"id": "spaceman", "name": "星客", "weapon": "blackhole",
		"desc": "悟性超群。经验获取随等级成长。",
		"per": [[&"xp_gain", "mul", 1.010]]},
	{"id": "bandit", "name": "流寇", "weapon": "dexecutioner",
		"desc": "手脚极快。攻速随等级成长。",
		"per": [[&"attack_speed", "mul", 1.012]]},
	{"id": "ninja", "name": "忍者", "weapon": "katana",
		"desc": "来去无踪。闪避随等级成长，收益递减。",
		"per": [[&"evasion", "add", 0.005]]},
	{"id": "vlad", "name": "血修", "weapon": "bloodmagic",
		"desc": "以血养身。吸血随等级成长。",
		"per": [[&"lifesteal", "add", 0.010]]},
	{"id": "chadwell", "name": "苦修", "weapon": "corrupted",
		"desc": "自加难度。敌人更强，收益也更高。",
		"per": [[&"difficulty", "add", 0.010]]},
	{"id": "dicehead", "name": "骰首", "weapon": "dice",
		"desc": "命由天定。暴击率随等级成长，但每次开局的手气不同。",
		"per": [[&"crit_chance", "add", 0.005]]},
]
