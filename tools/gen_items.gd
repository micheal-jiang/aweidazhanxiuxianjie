extends SceneTree
## 生成 config/items/*.tres —— 85 件道具。
## 跑法：godot --headless --path . --script tools/gen_items.gd
##
## 数值口径见 D:\游戏设计\Megabonk全量技能总表.md 第 4 章。
## 几率型一律用双曲（hyperbolic），这是 megabonk 的做法：
##   p = b/(b+k)，b = chance_base × 份数，永远到不了 1。
##
## ⚠️ enabled=false 的不是"没做完"，是**依赖的系统还不存在**（金币 / 宝箱 /
##    神龛 / 罐子 / 动态伤害 / 血印 / 时停）。文件留着，系统一到位改一个字就能开。

const OUT: String = "res://config/items"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var on := 0
	var off := 0
	for i in range(TABLE.size()):
		var d: Dictionary = TABLE[i]
		if _write(d, i):
			if bool(d.get("on", true)):
				on += 1
			else:
				off += 1
	print("[gen_items] 共 %d 件，启用 %d / 禁用 %d" % [on + off, on, off])
	quit()


func _write(d: Dictionary, idx: int) -> bool:
	var it := ItemDef.new()
	it.id = StringName(d["id"])
	it.display_name = d["name"]
	it.desc = d["desc"]
	it.rarity = d["rarity"]
	it.max_stacks = int(d.get("max", 5))
	it.enabled = bool(d.get("on", true))

	for e in d.get("stats", []):
		var ef := CardEffect.new()
		ef.key = StringName(e[0])
		ef.op = e[1]
		ef.value = float(e[2])
		it.stats.append(ef)

	if d.has("beh"):
		it.behavior = _make_behavior(d["beh"])
		if it.behavior == null:
			push_error("[gen_items] behavior 类型未知: %s" % d["id"])
			return false

	var path: String = "%s/%02d_%s.tres" % [OUT, idx, d["id"]]
	var err: int = ResourceSaver.save(it, path)
	if err != OK:
		push_error("[gen_items] 保存失败 %s: %d" % [path, err])
		return false
	return true


func _make_behavior(spec: Dictionary) -> Resource:
	match String(spec["type"]):
		"proc":
			var b := ItemProc.new()
			b.trigger = String(spec.get("trigger", "hit"))
			b.chance_mode = String(spec.get("mode", "hyperbolic"))
			b.chance_base = float(spec.get("chance", 0.2))
			b.chance_k = float(spec.get("k", 0.5))
			b.chance_cap = float(spec.get("cap", 1.0))
			b.base = String(spec.get("base", "hit"))
			b.damage_ratio = float(spec.get("ratio", 0.0))
			b.damage_flat = float(spec.get("flat", 0.0))
			b.radius = float(spec.get("radius", 0.0))
			b.apply_status = StringName(spec.get("status", ""))
			b.status_stacks = int(spec.get("stacks", 1))
			b.cooldown = float(spec.get("cd", 0.0))
			b.heal_ratio = float(spec.get("heal", 0.0))
			b.gold_flat = float(spec.get("gold", 0.0))
			b.execute = bool(spec.get("execute", false))
			b.self_damage = float(spec.get("self", 0.0))
			return b
		"periodic":
			var p := ItemPeriodic.new()
			p.interval = float(spec.get("interval", 15.0))
			p.damage_ratio = float(spec.get("ratio", 1.0))
			p.radius = float(spec.get("radius", 4.0))
			p.max_targets = int(spec.get("targets", 0))
			return p
		"summon":
			var s := ItemSummonOnKill.new()
			s.count_base = int(spec.get("count", 2))
			s.count_per_stack = int(spec.get("per", 0))
			s.damage_ratio = float(spec.get("ratio", 1.75))
			s.damage_sub = float(spec.get("sub", 9.0))
			s.lifetime = float(spec.get("life", 3.5))
			return s
	return null


const DISABLED_NOTE := ""


## [id, 名称, 说明, 稀有度, 上限, on, stats, beh]
## on 缺省 = true
const TABLE: Array = [
	# ==================== COMMON 26 ====================
	{"id": "battery", "name": "电芯", "desc": "出手更快。",
		"rarity": "common", "max": 5, "stats": [[&"attack_speed", "mul", 1.08]]},
	{"id": "beefy_ring", "name": "厚土环", "desc": "生命越厚，打人越重。每 100 点生命上限换一份伤害。",
		"rarity": "common", "max": 5, "stats": [[&"dmg_per_100hp", "add", 0.20]]},
	{"id": "beer", "name": "烈酒", "desc": "伤害提高，但身板变脆。",
		"rarity": "common", "max": 5, "stats": [[&"damage_mult", "mul", 1.20], [&"max_hp", "mul", 0.95]]},
	{"id": "borgar", "name": "汉堡", "desc": "击杀时几率掉落回复食物。",
		"rarity": "common", "max": 5, "on": false},
	{"id": "boss_buster", "name": "破障印", "desc": "对精英与首领额外造成伤害。",
		"rarity": "common", "max": 5, "stats": [[&"dmg_vs_elite", "add", 0.15]]},
	{"id": "brass_knuckles", "name": "近身拳套", "desc": "四米内伤害更高。",
		"rarity": "common", "max": 5, "stats": [[&"dmg_close", "add", 0.20]]},
	{"id": "cactus", "name": "仙人掌", "desc": "被贴身时射出荆棘尖刺，360 度环射。",
		"rarity": "common", "max": 8,
		"beh": {"type": "proc", "trigger": "hurt", "mode": "always", "base": "thorns", "ratio": 1.0, "radius": 2.5}},
	{"id": "clover", "name": "三叶草", "desc": "天机偏向你。",
		"rarity": "common", "max": 8, "stats": [[&"luck", "add", 0.065]]},
	{"id": "credit_card_red", "name": "红契", "desc": "每开一个箱子，伤害永久提高一点。",
		"rarity": "common", "max": 5, "on": false},
	{"id": "cursed_doll", "name": "咒偶", "desc": "诅咒一个敌人，按最大生命持续掉血。",
		"rarity": "common", "max": 5, "on": false},
	{"id": "forbidden_juice", "name": "禁果露", "desc": "击中要害的概率提高。",
		"rarity": "common", "max": 8, "stats": [[&"crit_chance", "add", 0.10]]},
	{"id": "ghost", "name": "鬼仆", "desc": "击杀时唤出数只追命幽魂。",
		"rarity": "common", "max": 5,
		"beh": {"type": "summon", "count": 6, "per": 6, "ratio": 2.0, "sub": 0.0, "life": 30.0}},
	{"id": "golden_glove", "name": "金手指", "desc": "所有金币收益提高。",
		"rarity": "common", "max": 5, "stats": [[&"gold_gain", "mul", 1.15]]},
	{"id": "gym_sauce", "name": "强身膏", "desc": "伤害提高。",
		"rarity": "common", "max": 8, "stats": [[&"damage_mult", "mul", 1.10]]},
	{"id": "ice_crystal", "name": "冰晶", "desc": "命中几率冰封敌人。",
		"rarity": "common", "max": 8,
		"beh": {"type": "proc", "mode": "linear", "chance": 0.09, "ratio": 0.0, "status": "ice", "stacks": 1}},
	{"id": "key", "name": "钥匙", "desc": "开箱时有机会不花钱。",
		"rarity": "common", "max": 20, "on": false},
	{"id": "medkit", "name": "药箱", "desc": "持续自行恢复生命。",
		"rarity": "common", "max": 5, "stats": [[&"hp_regen", "add", 35.0]]},
	{"id": "moldy_cheese", "name": "霉奶酪", "desc": "命中几率使敌人中毒。",
		"rarity": "common", "max": 8,
		"beh": {"type": "proc", "mode": "linear", "chance": 0.40, "status": "poison", "stacks": 2}},
	{"id": "oats", "name": "灵麦", "desc": "生命上限提高。",
		"rarity": "common", "max": 8, "stats": [[&"max_hp", "add", 25.0]]},
	{"id": "old_mask", "name": "旧面具", "desc": "精英出现得更频繁。",
		"rarity": "common", "max": 5, "on": false},
	{"id": "skuleg", "name": "魔骨", "desc": "引来的敌人更强，收获也更多。",
		"rarity": "common", "max": 5, "stats": [[&"difficulty", "add", 0.07]]},
	{"id": "slippery_ring", "name": "滑手环", "desc": "更难被打中。收益递减。",
		"rarity": "common", "max": 10, "stats": [[&"evasion", "add", 0.15]]},
	{"id": "tactical_glasses", "name": "战术镜", "desc": "对满血敌人额外造成伤害，一刀一个开局最赚。",
		"rarity": "common", "max": 5, "stats": [[&"dmg_vs_full", "add", 0.20]]},
	{"id": "time_bracelet", "name": "时光镯", "desc": "经验获取加快。",
		"rarity": "common", "max": 5, "stats": [[&"xp_gain", "mul", 1.08]]},
	{"id": "turbo_socks", "name": "疾行袜", "desc": "移动更快。",
		"rarity": "common", "max": 8, "stats": [[&"move_speed", "mul", 1.15]]},
	{"id": "wrench", "name": "扳手", "desc": "充能神龛更快、奖励更好。",
		"rarity": "common", "max": 5, "on": false},

	# ==================== RARE 20 ====================
	{"id": "backpack", "name": "百宝囊", "desc": "所有武器每次多打一发。",
		"rarity": "rare", "max": 5, "stats": [[&"projectile_count", "add", 1.0]]},
	{"id": "beacon", "name": "引路灯", "desc": "充能神龛变成治疗区，后续关卡多刷神龛。",
		"rarity": "rare", "max": 5, "on": false},
	{"id": "campfire", "name": "篝火", "desc": "站定不动时快速回血。",
		"rarity": "rare", "max": 5, "on": false},
	{"id": "cowards_cloak", "name": "怯者披风", "desc": "常驻移速提高。",
		"rarity": "rare", "max": 5, "stats": [[&"move_speed", "mul", 1.05]]},
	{"id": "credit_card_green", "name": "青契", "desc": "开箱加幸运，但箱子更贵。",
		"rarity": "rare", "max": 5, "on": false},
	{"id": "demonic_blade", "name": "魔刃", "desc": "暴击时按最大生命回血。",
		"rarity": "rare", "max": 5,
		"beh": {"type": "proc", "trigger": "crit", "mode": "linear", "chance": 0.25,
			"ratio": 0.0, "heal": 0.005}},
	{"id": "demonic_blood", "name": "魔血", "desc": "每击杀永久提高生命上限。",
		"rarity": "rare", "max": 5, "on": false},
	{"id": "echo_shard", "name": "回声片", "desc": "击杀时几率多掉一颗灵石。",
		"rarity": "rare", "max": 5, "on": false},
	{"id": "electric_plug", "name": "电插", "desc": "受击时向四周放电。",
		"rarity": "rare", "max": 5,
		"beh": {"type": "proc", "trigger": "hurt", "mode": "always", "ratio": 1.0,
			"flat": 8.0, "radius": 4.0}},
	{"id": "feathers", "name": "羽衣", "desc": "跳得更高，多一段跳。",
		"rarity": "rare", "max": 3, "stats": [[&"jump_height", "add", 0.15], [&"extra_jumps", "add", 1.0]]},
	{"id": "golden_shield", "name": "金盾", "desc": "受伤时掉一把金币。",
		"rarity": "rare", "max": 5,
		"beh": {"type": "proc", "trigger": "hurt", "mode": "always", "gold": 6.0}},
	{"id": "golden_sneakers", "name": "金履", "desc": "跑动时产金。",
		"rarity": "rare", "max": 5, "on": false},
	{"id": "idle_juice", "name": "静心露", "desc": "站定越久伤害越高。",
		"rarity": "rare", "max": 5, "on": false},
	{"id": "leeching_crystal", "name": "吸灵晶", "desc": "生命上限大幅提高。",
		"rarity": "rare", "max": 5, "stats": [[&"max_hp", "add", 50.0]]},
	{"id": "moldy_gloves", "name": "霉手袋", "desc": "定期在命中处引爆毒云。",
		"rarity": "rare", "max": 5,
		"beh": {"type": "proc", "mode": "always", "cd": 9.5, "ratio": 1.5,
			"radius": 3.0, "status": "poison", "stacks": 10}},
	{"id": "phantom_shroud", "name": "幻影披", "desc": "闪避后下一击双倍，并短暂加速。",
		"rarity": "rare", "max": 5, "on": false},
	{"id": "pumpkin", "name": "南瓜灯", "desc": "每关多刷十个罐子，罐子给的金币也更多。",
		"rarity": "rare", "max": 5,
		"stats": [[&"jar_count", "add", 10.0], [&"gold_gain", "mul", 1.18]]},
	{"id": "scarf", "name": "飘带", "desc": "脚离地时伤害提高。跳起来打更疼。",
		"rarity": "rare", "max": 5, "stats": [[&"dmg_airborne", "add", 0.33]]},
	{"id": "thunder_mitts", "name": "雷手", "desc": "命中时召雷，自带冷却。",
		"rarity": "rare", "max": 5,
		"beh": {"type": "proc", "mode": "always", "cd": 10.0, "ratio": 1.5, "radius": 2.5}},
	{"id": "unstable_transfusion", "name": "血符", "desc": "命中几率在敌人身上叠一层血印，血印会持续掉血。",
		"rarity": "rare", "max": 5,
		"beh": {"type": "proc", "mode": "linear", "chance": 0.35,
			"status": "bloodmark", "stacks": 1}},

	# ==================== EPIC 19 ====================
	{"id": "big_bonk", "name": "巨力", "desc": "极低概率打出二十倍重击。",
		"rarity": "epic", "max": 5,
		"beh": {"type": "proc", "mode": "linear", "chance": 0.02, "ratio": 20.0}},
	{"id": "bob_dead", "name": "傀影", "desc": "每移动一段距离唤出一只傀影。",
		"rarity": "epic", "max": 5, "on": false},
	{"id": "bobs_light", "name": "圣光", "desc": "周期性光爆，清扫身周一切。",
		"rarity": "epic", "max": 5,
		"beh": {"type": "periodic", "interval": 42.0, "ratio": 20.0, "radius": 6.0}},
	{"id": "cursed_grabbies", "name": "凶爪", "desc": "难度上升，生命上限下降。",
		"rarity": "epic", "max": 5,
		"stats": [[&"difficulty", "add", 0.10], [&"max_hp", "mul", 0.80]]},
	{"id": "demonic_soul", "name": "魔魂", "desc": "每击杀永久提高伤害。",
		"rarity": "epic", "max": 5, "on": false},
	{"id": "eagle_claw", "name": "鹰爪", "desc": "对空中敌人加伤，并可把地面敌人挑飞。",
		"rarity": "epic", "max": 5, "on": false},
	{"id": "gamer_goggles", "name": "血战镜", "desc": "血越少伤害越高，满血没有加成。",
		"rarity": "epic", "max": 5, "stats": [[&"dmg_missing_scale", "add", 0.01]]},
	{"id": "gas_mask", "name": "面罩", "desc": "每个中毒敌人给你护甲。",
		"rarity": "epic", "max": 5, "on": false},
	{"id": "grandmas_tonic", "name": "祖传药", "desc": "暴击时引发范围爆炸。",
		"rarity": "epic", "max": 5,
		"beh": {"type": "proc", "trigger": "crit", "mode": "linear", "chance": 0.5,
			"ratio": 0.5, "radius": 3.0}},
	{"id": "mirror", "name": "反照镜", "desc": "受击时把伤害反弹回去一片。",
		"rarity": "epic", "max": 5,
		"beh": {"type": "proc", "trigger": "hurt", "mode": "always", "ratio": 0.25, "radius": 2.5}},
	{"id": "kevin", "name": "凯文", "desc": "命中时有几率自伤一点，用来触发受伤类效果。",
		"rarity": "epic", "max": 8,
		"beh": {"type": "proc", "mode": "linear", "chance": 0.25, "self": 1.0}},
	{"id": "quins_mask", "name": "奎面", "desc": "荆棘伤害有几率炸开。",
		"rarity": "epic", "max": 5,
		"beh": {"type": "proc", "trigger": "hurt", "mode": "always", "base": "thorns",
			"ratio": 0.5, "radius": 3.0}},
	{"id": "shattered_knowledge", "name": "碎识", "desc": "经验碎片化成穿透伤害弹。",
		"rarity": "epic", "max": 5, "on": false},
	{"id": "slurp_gloves", "name": "吸髓手", "desc": "定期在命中处放血魔法，命中回血。",
		"rarity": "epic", "max": 5,
		"beh": {"type": "proc", "mode": "always", "cd": 9.0, "ratio": 3.15,
			"radius": 4.0, "heal": 0.075}},
	{"id": "slutty_cannon", "name": "追命炮", "desc": "命中时几率追加一发追踪火箭。",
		"rarity": "epic", "max": 5,
		"beh": {"type": "proc", "chance": 0.20, "k": 0.5, "cap": 0.6, "ratio": 1.0}},
	{"id": "spicy_meatball", "name": "火丸", "desc": "攻击时几率爆炸。",
		"rarity": "epic", "max": 5,
		"beh": {"type": "proc", "mode": "linear", "chance": 0.25, "ratio": 0.65, "radius": 2.5}},
	{"id": "spiky_shield", "name": "刺盾", "desc": "护甲提高，收益递减。",
		"rarity": "epic", "max": 5, "stats": [[&"armor", "add", 0.10]]},
	{"id": "toxic_barrel", "name": "毒桶", "desc": "受击时在身周放出毒圈。",
		"rarity": "epic", "max": 5,
		"beh": {"type": "proc", "trigger": "hurt", "mode": "always", "cd": 0.25,
			"radius": 3.0, "status": "poison", "stacks": 5}},
	{"id": "turbo_skates", "name": "疾风靴", "desc": "跑得越快，出手越快。",
		"rarity": "epic", "max": 5, "on": false},

	# ==================== LEGENDARY 20 ====================
	{"id": "anvil", "name": "玄铁砧", "desc": "武器升级时多给一条属性。",
		"rarity": "legendary", "max": 1, "on": false},
	{"id": "bloody_cleaver", "name": "血刃", "desc": "命中时叠两层血印，挨打的人会一直流血。",
		"rarity": "legendary", "max": 5,
		"beh": {"type": "proc", "mode": "linear", "chance": 0.50,
			"status": "bloodmark", "stacks": 2}},
	{"id": "chonkplate", "name": "厚甲", "desc": "允许溢出治疗，并给出吸血。",
		"rarity": "legendary", "max": 5, "stats": [[&"lifesteal", "add", 0.20]]},
	{"id": "dragonfire", "name": "龙炎", "desc": "命中几率召出龙息火场。",
		"rarity": "legendary", "max": 5,
		"beh": {"type": "proc", "chance": 0.15, "k": 0.5, "ratio": 0.85, "radius": 2.5}},
	{"id": "energy_core", "name": "灵核", "desc": "自动向附近敌人倾泻能量弹。",
		"rarity": "legendary", "max": 5,
		"beh": {"type": "periodic", "interval": 2.0, "ratio": 2.0, "radius": 8.0, "targets": 7}},
	{"id": "giant_fork", "name": "巨叉", "desc": "暴击率大幅提高，超出部分转成超级暴击。",
		"rarity": "legendary", "max": 8,
		"stats": [[&"crit_chance", "add", 0.15], [&"overcrit_ratio", "add", 0.14]]},
	{"id": "golden_ring", "name": "空戒", "desc": "什么都没有。真的什么都没有。",
		"rarity": "legendary", "max": 1, "stats": []},
	{"id": "holy_book", "name": "圣经", "desc": "把治疗量转成范围伤害。",
		"rarity": "legendary", "max": 5, "on": false},
	{"id": "ice_cube", "name": "冰魄", "desc": "命中几率造成冰伤并冰封敌人。",
		"rarity": "legendary", "max": 5,
		"beh": {"type": "proc", "chance": 0.20, "k": 0.5, "ratio": 0.40,
			"status": "ice", "stacks": 1}},
	{"id": "joes_dagger", "name": "判官匕", "desc": "极小概率直接抹掉一个普通敌人。",
		"rarity": "legendary", "max": 10,
		"beh": {"type": "proc", "mode": "linear", "chance": 0.01, "execute": true}},
	{"id": "lightning_orb", "name": "雷珠", "desc": "命中几率召雷劈向附近敌人。",
		"rarity": "legendary", "max": 5,
		"beh": {"type": "proc", "chance": 0.25, "k": 0.6, "cap": 0.9, "ratio": 0.40, "radius": 2.0}},
	{"id": "overpowered_lamp", "name": "灵灯", "desc": "命中触发类效果多一次独立判定。",
		"rarity": "legendary", "max": 2, "on": false},
	{"id": "pot", "name": "炼器炉", "desc": "提高所有武器的等级上限。",
		"rarity": "legendary", "max": 9, "on": false},
	{"id": "power_gloves", "name": "力拳", "desc": "命中几率引发巨型爆炸与击退。",
		"rarity": "legendary", "max": 5,
		"beh": {"type": "proc", "chance": 0.08, "k": 0.5, "ratio": 1.25, "radius": 5.0}},
	{"id": "snek", "name": "蛇魔", "desc": "每次命中叠加剧毒。",
		"rarity": "legendary", "max": 5,
		"beh": {"type": "proc", "mode": "always", "ratio": 0.5, "status": "poison", "stacks": 4}},
	{"id": "soul_harvester", "name": "收魂幡", "desc": "击杀时唤出两只追踪灵魂。",
		"rarity": "legendary", "max": 5,
		"beh": {"type": "summon", "count": 2, "per": 0, "ratio": 1.75, "sub": 9.0, "life": 3.5}},
	{"id": "speed_boi", "name": "疾影", "desc": "血量过低时受击，时间减速并双倍伤害。",
		"rarity": "legendary", "max": 4, "on": false},
	{"id": "sucky_magnet", "name": "引灵磁", "desc": "周期性吸取全屏经验。",
		"rarity": "legendary", "max": 10, "on": false},
	{"id": "wizards_hat", "name": "道冠", "desc": "提高所有宝典的等级上限。",
		"rarity": "legendary", "max": 9, "on": false},
	{"id": "za_warudo", "name": "时停符", "desc": "致命伤时冻结时间，一次性。",
		"rarity": "legendary", "max": 25, "on": false},
]
