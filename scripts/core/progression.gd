extends Node
## 成长系统：经验 / 等级 / 境界 / 词条
## 数值来源：docs/PROJECT_BASELINE.md（已冻结）
##
## 闭环链路：
##   敌人死亡 -> EnemyManager 掉落灵石 -> PickupManager 吸取
##   -> add_exp() -> 经验满 -> level_up() -> 弹出 3 选 1
##   -> take_perk() -> recalc() -> 属性变强 -> 打更强的怪

signal leveled_up(new_level: int)
signal realm_changed(realm_name: String, realm_index: int)
signal perk_taken(perk_id: String, stacks: int)
signal died(stats: Dictionary)

# ---------------- 冻结常量 ----------------
const EXP_BASE: float = 15.0
const EXP_COEF: float = 6.0
const EXP_POW: float = 1.35

const BASE_MAX_HP: float = 100.0
const BASE_HP_PER_LEVEL: float = 4.0
const BASE_MOVE_SPEED: float = 3.0
const BASE_SPRINT_SPEED: float = 4.5
const BASE_DAMAGE: float = 14.0
const BASE_FIRE_INTERVAL: float = 2.0
const BASE_CRIT_RATE: float = 0.05
const BASE_CRIT_MULT: float = 1.5
const BASE_SWORD_COUNT: int = 1
const BASE_PENETRATION: int = 1
const BASE_DASH_CD: float = 3.5
const BASE_SKILL_CD: float = 12.0       # 神通「万剑归宗」冷却
const BASE_AURA_LEVEL: int = 0

# ---------------- 弹体（武器替换，不是状态流派）----------------
# 拿到弹体卡后飞剑彻底停用：攻击变成慢速大球，撞到人原地炸开。
# 这里只放卡牌决定的属性；速度/射程这种恒定参数也在这一层，方便以后加"射程+50%"类卡。
const ORB_SPEED: float = 16.0             # m/s。飞剑视觉是 110，弹体慢约 7 倍
const ORB_RANGE: float = 22.0             # 射程 = 索敌范围；飞满约 1.4s
const BASE_ORB_RADIUS: float = 0.22       # Lv1 球体半径
const ORB_RADIUS_PER_LEVEL: float = 0.11  # 每层 +0.11，Lv5 = 0.66
const ORB_DAMAGE_PER_LEVEL: float = 0.25  # 每层 +25%，Lv5 = 2.0 倍
const ORB_BLAST_BASE: float = 2.0         # 命中爆炸的基础半径
const ORB_BLAST_PER_RADIUS: float = 1.8   # 球体每大 1m，爆炸半径 +1.8m

## 弹体用哪种元素（特效总管的 Element）：决定球和爆炸长什么样。
## 现在只有「火球」一张弹体卡，所以是常量；以后火球/冰弹并存时，这里要跟着卡走。
const VFX := preload("res://特效/脚本/特效总管.gd")
const ORB_ELEMENT: int = VFX.Element.FIRE


const MAX_PERK_STACKS: int = 5
const MAX_LEVEL: int = 60

# 境界表（15 分钟标准局）：等级 或 时间，取先满足者
const REALMS: Array[Dictionary] = [
	{"name": "练气", "level": 1,  "time": 0.0},
	{"name": "筑基", "level": 5,  "time": 80.0},
	{"name": "金丹", "level": 11, "time": 225.0},
	{"name": "元婴", "level": 18, "time": 420.0},
	{"name": "化神", "level": 24, "time": 615.0},
	{"name": "炼虚", "level": 29, "time": 765.0},
	{"name": "大乘", "level": 32, "time": 855.0},
]

# ---------------- MVP 12 词条定义 ----------------
const PERK_DEFS: Array[Dictionary] = [
	# ===== [调试] 只留「火球」，其余 13 张暂时停用，方便单独调火球 =====
	# 恢复方法：删掉这一对分隔注释和它们下面每行开头的 "	# " 即可。
	# {"id": "sword_count",  "name": "万剑诀·增", "desc": "飞剑数量 +1",              "max": 5},
	# {"id": "damage",       "name": "锋锐",      "desc": "伤害 +12%",                "max": 5},
	# {"id": "attack_speed", "name": "疾风",      "desc": "攻速 +10%",                "max": 5},
	# {"id": "penetration",  "name": "穿透",      "desc": "可穿透目标 +1",           "max": 5},
	# {"id": "crit_rate",    "name": "洞察",      "desc": "暴击率 +4%",              "max": 5},
	# {"id": "crit_damage",  "name": "灭魂",      "desc": "暴击伤害 +20%",             "max": 5},
	# {"id": "move_speed",   "name": "御风",      "desc": "移速 +5%",                "max": 5},
	# {"id": "max_hp",       "name": "淬体",      "desc": "最大生命 +10",           "max": 5},
	# {"id": "aura",         "name": "护体罡气",  "desc": "背后光环等级 +1",           "max": 5},
	# {"id": "dash_cd",      "name": "缩地",      "desc": "闪现冷却 −0.4s",         "max": 5},
	# {"id": "skill_cd",    "name": "通玄",      "desc": "神通冷却 −8%",            "max": 5},
	# {"id": "blood_qi",    "name": "血煞",      "desc": "击杀时煞气爆开\n对周围 1.8m 敌人造成 20%/层 伤害", "max": 5},
	# {"id": "blood_drink", "name": "饮血",      "desc": "击杀时汲取生机\n回复 1 点生命/层", "max": 5},
	# ===== [调试] 分隔线以上全部停用 =====
	{"id": "fireball",    "name": "火球",      "desc": "飞剑化为火球，命中时炸开\n球体随层数变大、伤害提高", "max": 5},
]

var level: int = 1
var exp_current: float = 0.0
var exp_to_next: float = 0.0
var realm_index: int = 0
var realm_name: String = "练气"

var elapsed: float = 0.0
var kill_count: int = 0
var is_dead: bool = false

# 词条层数：id -> 层数
var _perks: Dictionary = {}

# 计算后的最终属性
var max_hp: float = BASE_MAX_HP
var move_speed: float = BASE_MOVE_SPEED
var sprint_speed: float = BASE_SPRINT_SPEED
var damage: float = BASE_DAMAGE
var fire_interval: float = BASE_FIRE_INTERVAL
var crit_rate: float = BASE_CRIT_RATE
var crit_mult: float = BASE_CRIT_MULT
var sword_count: int = BASE_SWORD_COUNT
var penetration: int = BASE_PENETRATION
var dash_cd: float = BASE_DASH_CD
var skill_cd: float = BASE_SKILL_CD
var aura_level: int = BASE_AURA_LEVEL

## 弹体等级。0 = 没拿这张卡，主攻击仍是飞剑。>0 时飞剑整条路径不执行。
var orb_level: int = 0
var orb_radius: float = BASE_ORB_RADIUS
var orb_blast: float = ORB_BLAST_BASE
var orb_damage_mult: float = 1.0
var orb_speed: float = ORB_SPEED
var orb_range: float = ORB_RANGE

var hp: float = BASE_MAX_HP


func _ready() -> void:
	exp_to_next = exp_for_level(level)
	recalc()
	hp = max_hp


func _process(delta: float) -> void:
	if is_dead:
		return
	elapsed += delta
	_check_realm_by_time()


## 升级所需经验：EXP(N) = round(15 + 6 * N^1.35)
func exp_for_level(n: int) -> float:
	return round(EXP_BASE + EXP_COEF * pow(float(n), EXP_POW))


func add_exp(amount: float) -> void:
	if is_dead:
		return
	exp_current += amount
	while exp_current >= exp_to_next and level < MAX_LEVEL:
		exp_current -= exp_to_next
		level += 1
		exp_to_next = exp_for_level(level)
		max_hp = BASE_MAX_HP + BASE_HP_PER_LEVEL * float(level - 1)
		hp = minf(hp + BASE_HP_PER_LEVEL, max_hp)
		recalc()
		leveled_up.emit(level)
		_check_realm_by_level()


func _check_realm_by_level() -> void:
	for i in range(REALMS.size() - 1, -1, -1):
		if level >= int(REALMS[i]["level"]):
			if i > realm_index:
				realm_index = i
				realm_name = String(REALMS[i]["name"])
				realm_changed.emit(realm_name, realm_index)
			return


func _check_realm_by_time() -> void:
	for i in range(REALMS.size() - 1, -1, -1):
		if elapsed >= float(REALMS[i]["time"]):
			if i > realm_index:
				realm_index = i
				realm_name = String(REALMS[i]["name"])
				realm_changed.emit(realm_name, realm_index)
			return


## 词条层数
func perk_stacks(id: String) -> int:
	return int(_perks.get(id, 0))


func has_perk(id: String) -> bool:
	return perk_stacks(id) > 0


## 随机抽取 n 个可选词条（排除已满层的）
func roll_choices(n: int = 3) -> Array:
	var pool: Array = []
	for d in PERK_DEFS:
		if perk_stacks(String(d["id"])) < int(d.get("max", MAX_PERK_STACKS)):
			pool.append(d)
	pool.shuffle()
	if pool.size() <= n:
		return pool
	return pool.slice(0, n)


func take_perk(id: String) -> void:
	var s := perk_stacks(id)
	var mx := MAX_PERK_STACKS
	for d in PERK_DEFS:
		if String(d["id"]) == id:
			mx = int(d.get("max", MAX_PERK_STACKS))
			break
	if s >= mx:
		return
	_perks[id] = s + 1
	recalc()
	perk_taken.emit(id, s + 1)


## 重算所有最终属性（base + 词条加成）
func recalc() -> void:
	max_hp = BASE_MAX_HP + BASE_HP_PER_LEVEL * float(level - 1) + 10.0 * float(perk_stacks("max_hp"))
	move_speed = BASE_MOVE_SPEED * (1.0 + 0.05 * float(perk_stacks("move_speed")))
	sprint_speed = BASE_SPRINT_SPEED * (1.0 + 0.05 * float(perk_stacks("move_speed")))
	damage = BASE_DAMAGE * (1.0 + 0.12 * float(perk_stacks("damage")))
	fire_interval = BASE_FIRE_INTERVAL / (1.0 + 0.10 * float(perk_stacks("attack_speed")))
	crit_rate = BASE_CRIT_RATE + 0.04 * float(perk_stacks("crit_rate"))
	crit_mult = BASE_CRIT_MULT + 0.20 * float(perk_stacks("crit_damage"))
	sword_count = BASE_SWORD_COUNT + perk_stacks("sword_count")
	penetration = BASE_PENETRATION + perk_stacks("penetration")
	dash_cd = maxf(0.8, BASE_DASH_CD - 0.4 * float(perk_stacks("dash_cd")))
	skill_cd = maxf(2.0, BASE_SKILL_CD * (1.0 - 0.08 * float(perk_stacks("skill_cd"))))
	aura_level = BASE_AURA_LEVEL + perk_stacks("aura")

	# 弹体：0 层时下面的值没有意义（没人读），但公式不写 if 分支。
	# step 是相对 Lv1 的档位偏移，Lv1 = 0，Lv5 = 4。
	orb_level = perk_stacks("fireball")
	var orb_step: float = float(maxi(orb_level - 1, 0))
	orb_radius = BASE_ORB_RADIUS + ORB_RADIUS_PER_LEVEL * orb_step
	orb_blast = ORB_BLAST_BASE + orb_radius * ORB_BLAST_PER_RADIUS
	orb_damage_mult = 1.0 + ORB_DAMAGE_PER_LEVEL * orb_step
	orb_speed = ORB_SPEED
	orb_range = ORB_RANGE


## 回复生命。已死就不再生效 —— 否则死亡结算出来以后还能被治疗效果拉回来。
func heal(amount: float) -> void:
	if is_dead:
		return
	if amount <= 0.0:
		return
	hp = minf(hp + amount, max_hp)


func take_damage(amount: float) -> void:
	if is_dead:
		return
	hp -= amount
	if hp <= 0.0:
		hp = 0.0
		is_dead = true
		died.emit({
			"time": elapsed,
			"kills": kill_count,
			"level": level,
			"realm": realm_name,
			"perks": _perks.duplicate(),
		})


## 当前 DPS（用于 HUD 与平衡验证）
func current_dps() -> float:
	return damage / maxf(fire_interval, 0.01) * float(sword_count) * (1.0 + crit_rate * (crit_mult - 1.0))
