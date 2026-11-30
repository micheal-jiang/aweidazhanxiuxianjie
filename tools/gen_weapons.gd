extends SceneTree
## 生成 config/weapons/*.tres —— 30 把武器。
## 跑法：godot --headless --path . --script tools/gen_weapons.gd
##
## 数值口径来自 Megabonk 全量总表 §3.2（伤害 / 冷却 / 弹数 / 暴击 / 击退），
## 行为参数按我们的 6 个行为类重新映射。

const OUT: String = "res://config/weapons"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var n: int = 0
	for d in TABLE:
		if _write(d):
			n += 1
	print("[gen_weapons] 生成 %d 把" % n)
	quit()


func _write(d: Dictionary) -> bool:
	var w := WeaponDef.new()
	w.id = StringName(d["id"])
	w.display_name = d["name"]
	w.desc = d["desc"]
	w.behavior_scene = load(d["scene"])
	if w.behavior_scene == null:
		push_error("[gen_weapons] 场景加载失败: %s" % d["scene"])
		return false

	w.damage = float(d.get("dmg", 10.0))
	w.cooldown = float(d.get("cd", 1.0))
	w.projectile_count = int(d.get("count", 1))
	w.crit_bonus = float(d.get("crit", 0.0))
	w.knockback = float(d.get("kb", 1.0))

	w.speed = float(d.get("speed", 22.0))
	w.max_range = float(d.get("range", 20.0))
	w.pierce = int(d.get("pierce", 1))
	w.bounce = int(d.get("bounce", 0))
	w.spread_deg = float(d.get("spread", 0.0))
	w.homing = float(d.get("homing", 0.0))
	w.boomerang = bool(d.get("boom", false))

	w.blast_radius = float(d.get("blast", 0.0))
	w.radius = float(d.get("radius", 3.0))
	w.tick_interval = float(d.get("tick", 0.5))
	w.lifetime = float(d.get("life", 0.0))

	w.max_level = int(d.get("max", 20))
	w.element = String(ELEM.get(d["id"], "neutral"))

	var path: String = "%s/%s.tres" % [OUT, d["id"]]
	var err: int = ResourceSaver.save(w, path)
	if err != OK:
		push_error("[gen_weapons] 保存失败 %s: %d" % [path, err])
		return false
	print("  %s  %s" % [d["id"], d["name"]])
	return true


## 元素分配。**只影响弹体和爆炸的颜色**，不影响任何数值。
## 分法是按"这东西打出去应该是什么手感"：
##   火 = 爆裂/燃烧类；冰 = 减速/寒系；雷 = 穿刺/高速；毒 = 持续；中性 = 纯物理兵刃。
const ELEM: Dictionary = {
	"firestaff": "fire", "dragonbreath": "fire", "flamewalker": "fire",
	"mines": "fire", "axe": "fire", "rocket": "fire",
	"frostwalker": "ice", "bowers": "ice", "sniper": "ice",
	"lightning": "lightning", "bone": "lightning", "dexecutioner": "lightning",
	"thunder": "lightning",
	"poisonflask": "poison", "corrupted": "poison",
}

const S_PROJ := "res://scenes/weapons/projectile_weapon.tscn"
const S_MELEE := "res://scenes/weapons/melee_weapon.tscn"
const S_AURA := "res://scenes/weapons/aura_weapon.tscn"
const S_ORBIT := "res://scenes/weapons/orbit_weapon.tscn"
const S_DEPLOY := "res://scenes/weapons/deploy_weapon.tscn"
const S_BEAM := "res://scenes/weapons/beam_weapon.tscn"

const TABLE: Array = [
	# ---------------- 投射物 ----------------
	{"id": "firestaff", "name": "火球杖", "desc": "火球命中后炸开，直击与范围两段伤害。",
		"scene": S_PROJ, "dmg": 10.0, "cd": 0.50, "speed": 16.0, "range": 20.0, "blast": 2.0},
	{"id": "bow", "name": "穿云弓", "desc": "穿透箭，一条线上的敌人全吃。",
		"scene": S_PROJ, "dmg": 9.0, "cd": 0.92, "speed": 34.0, "range": 28.0, "pierce": 3},
	{"id": "sniper", "name": "落星弩", "desc": "超远距离单发，穿透一切。",
		"scene": S_PROJ, "dmg": 22.0, "cd": 1.00, "speed": 60.0, "range": 36.0, "pierce": 5, "crit": 0.05},
	{"id": "bone", "name": "白骨钉", "desc": "命中后在敌人之间弹射，单体高暴击。",
		"scene": S_PROJ, "dmg": 11.0, "cd": 0.40, "speed": 26.0, "range": 22.0, "bounce": 2, "crit": 0.10},
	{"id": "revolver", "name": "连珠铳", "desc": "一次齐射六发，子弹会弹射。",
		"scene": S_PROJ, "dmg": 5.0, "cd": 1.40, "speed": 30.0, "range": 20.0, "count": 6, "bounce": 1, "spread": 8.0},
	{"id": "lightning", "name": "引雷杖", "desc": "闪电在敌群中反复弹跳，人越多越强。",
		"scene": S_PROJ, "dmg": 7.0, "cd": 1.10, "speed": 30.0, "range": 20.0, "bounce": 3},
	{"id": "dagger", "name": "追影刃", "desc": "智能追踪的匕首，命中后弹向下一个。",
		"scene": S_PROJ, "dmg": 9.0, "cd": 0.50, "speed": 28.0, "range": 20.0, "homing": 1.0, "bounce": 2},
	{"id": "rocket", "name": "追魂弹", "desc": "锁定目标一路追过去，冷却极短。",
		"scene": S_PROJ, "dmg": 11.0, "cd": 0.30, "speed": 22.0, "range": 24.0, "homing": 0.8, "crit": 0.05},
	{"id": "bananarang", "name": "玄月轮", "desc": "飞到尽头折返，去程回程各算一次命中。",
		"scene": S_PROJ, "dmg": 9.0, "cd": 0.80, "speed": 18.0, "range": 16.0, "boom": true},
	{"id": "shotgun", "name": "散元枪", "desc": "扇形霰弹，贴脸时全部命中，越远越散。",
		"scene": S_PROJ, "dmg": 9.0, "cd": 1.00, "speed": 26.0, "range": 12.0, "count": 7, "spread": 32.0},
	{"id": "dexecutioner", "name": "断魂戟", "desc": "直线穿刺，命中有几率直接抹掉一个普通敌人。",
		"scene": S_PROJ, "dmg": 9.0, "cd": 0.80, "speed": 40.0, "range": 24.0, "pierce": 5},
	{"id": "bloodmagic", "name": "血魔幡", "desc": "召唤血魔法，击杀时小概率永久提升生命上限。",
		"scene": S_PROJ, "dmg": 9.0, "cd": 1.50, "speed": 20.0, "range": 20.0},
	{"id": "dice", "name": "易数骰", "desc": "每次造成 1~6 的随机伤害，掷出大点数时暴击率永久提升。",
		"scene": S_PROJ, "dmg": 3.5, "cd": 0.70, "speed": 20.0, "range": 16.0, "crit": 0.10},
	{"id": "tornado", "name": "罡风卷", "desc": "放出龙卷风，边推进边把敌人掀开。",
		"scene": S_PROJ, "dmg": 8.0, "cd": 0.80, "speed": 14.0, "range": 16.0, "blast": 1.4, "kb": 3.0},

	# ---------------- 近战 ----------------
	{"id": "sword", "name": "飞剑", "desc": "最基础的扇形挥砍，可同时命中多个敌人。",
		"scene": S_MELEE, "dmg": 11.0, "cd": 0.75, "range": 18.0, "pierce": 2, "spread": 60.0},
	{"id": "katana", "name": "斩魄刀", "desc": "自动锁定最近的目标高速斩击，单体刺客。",
		"scene": S_MELEE, "dmg": 11.0, "cd": 0.40, "range": 14.0, "pierce": 1, "spread": 30.0},
	{"id": "herosword", "name": "豪侠剑", "desc": "前方多目标斩击，另带一道远程剑气。",
		"scene": S_MELEE, "dmg": 11.0, "cd": 0.75, "range": 12.0, "pierce": 3, "spread": 90.0},
	{"id": "corrupted", "name": "凶煞剑", "desc": "前后双向斩击，没有死角。",
		"scene": S_MELEE, "dmg": 12.0, "cd": 0.80, "range": 10.0, "pierce": 4, "spread": 180.0},
	{"id": "scythe", "name": "收割镰", "desc": "360 度环绕横扫，贴脸时一片全清。",
		"scene": S_MELEE, "dmg": 11.0, "cd": 0.85, "range": 8.0, "pierce": 99, "spread": 360.0},
	{"id": "dragonbreath", "name": "炎龙息", "desc": "自动锁敌的锥形火焰，持续烧穿一条走廊。",
		"scene": S_MELEE, "dmg": 16.0, "cd": 1.20, "range": 7.0, "pierce": 99, "spread": 40.0},

	# ---------------- 光环 ----------------
	{"id": "aura", "name": "灵压环", "desc": "以自身为中心持续碾压，站进人堆就是绞肉机。",
		"scene": S_AURA, "dmg": 6.0, "cd": 0.50, "radius": 3.2},
	{"id": "frostwalker", "name": "寒冰环", "desc": "冻结并伤害身周敌人，冰系控制的核心。",
		"scene": S_AURA, "dmg": 9.0, "cd": 0.50, "radius": 3.0},

	# ---------------- 环绕 ----------------
	{"id": "chunkers", "name": "绕体石", "desc": "三块巨石绕着自身旋转，碰到就碎人骨头。",
		"scene": S_ORBIT, "dmg": 12.0, "cd": 1.00, "count": 3, "radius": 2.6, "speed": 2.0},
	{"id": "aegis", "name": "护身符", "desc": "两片护盾环绕，撞上来的人被震开。",
		"scene": S_ORBIT, "dmg": 10.0, "cd": 1.00, "count": 2, "radius": 2.2, "speed": 2.6, "kb": 3.0},

	# ---------------- 布置 ----------------
	{"id": "mines", "name": "布雷符", "desc": "在身周布下雷符，敌人踩中即爆。",
		"scene": S_DEPLOY, "dmg": 10.0, "cd": 1.00, "range": 3.0, "radius": 2.2, "life": 14.0, "blast": 2.2, "tick": 0.4},
	{"id": "axe", "name": "断岳斧", "desc": "掷出巨斧，落地砸一片并原地滞留。",
		"scene": S_DEPLOY, "dmg": 6.0, "cd": 1.40, "range": 6.0, "radius": 2.4, "life": 3.0, "blast": 2.4, "tick": 0.5},
	{"id": "poisonflask", "name": "毒瘴瓶", "desc": "抛出毒瓶，落地化成一片持续腐蚀的毒云。",
		"scene": S_DEPLOY, "dmg": 5.0, "cd": 0.80, "range": 11.0, "radius": 2.6, "life": 4.0, "tick": 0.4},
	{"id": "flamewalker", "name": "焚地靴", "desc": "移动时在脚下留下一路火焰轨迹。",
		"scene": S_DEPLOY, "dmg": 5.0, "cd": 0.14, "range": 0.0, "radius": 1.7, "life": 1.8, "tick": 0.4},
	{"id": "blackhole", "name": "归墟珠", "desc": "放出一片吞噬一切的虚无，站在里面的人被慢慢磨死。",
		"scene": S_DEPLOY, "dmg": 4.5, "cd": 1.00, "range": 13.0, "radius": 3.6, "life": 3.0, "tick": 0.35},

	# ---------------- 连线 ----------------
	{"id": "noodle", "name": "牵星索", "desc": "拴住最近的目标，连线路径上的敌人一起受伤。",
		"scene": S_BEAM, "dmg": 10.0, "cd": 0.50, "range": 16.0},
]
