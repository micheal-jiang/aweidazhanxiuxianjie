class_name StatKeys
extends RefCounted
## 全部属性的**定义表**：key -> 初值。
##
## ⚠️ 这是 key 的唯一白名单。
##    写错 key 会在 StatSheet 里当场报错，不是静默返回 0。
##
## 分三类运算（见 StatSheet）：
##   加算   同类直接相加（投射物数、生命、暴击率、幸运…）
##   乘区   作为角色倍率乘到武器值上（伤害、体积、持续、击退、弹速…）
##   双曲   加了之后走 I/(K+I) 压缩，永远到不了 100%（护甲、闪避）
##
## 单位约定：
##   *_gain / *_mult / *_speed / size / duration / knockback  是**倍率**，1.0 = 正常
##   *_chance / *_ratio / luck / difficulty / regen_pct       是**小数**，0.15 = 15%
##   armor / evasion 是**内部值小数**，走双曲后才变成实际百分比

const BASE: Dictionary = {
	# ==================== 生存 ====================
	&"max_hp": 100.0,          # 最大生命
	&"hp_regen": 0.0,          # 每分钟回复多少 HP
	&"shield": 0.0,            # 护盾上限（先吃伤害，5 秒不受伤后回）
	&"armor": 0.0,             # 护甲内部值（双曲压缩）
	&"evasion": 0.01,          # 闪避内部值（双曲压缩）
	&"lifesteal": 0.0,         # 吸血比例
	&"thorns": 0.0,            # 荆棘：被近身时反给对方的扁平伤害

	# ==================== 伤害 ====================
	&"damage_mult": 1.0,       # 伤害倍率（乘区）
	&"crit_chance": 0.05,      # 暴击率
	&"crit_damage": 2.0,       # 暴击倍率
	&"overcrit_ratio": 0.0,    # 超出 100% 的暴击率有多少被吃成 Overcrit（1.0 = 全吃）
	&"execute_chance": 0.0,    # 对普通敌人的秒杀概率

	# ==================== 投射物 ====================
	&"projectile_count": 1.0,  # 投射物数（加算）
	&"projectile_speed": 1.0,  # 弹速倍率（乘区）
	&"size": 1.0,              # 体积倍率（乘区）
	&"duration": 1.0,          # 持续倍率（乘区）
	&"bounce": 0.0,            # 弹射次数（加算）
	&"knockback": 1.0,         # 击退倍率（乘区）

	# ==================== 攻击节奏 ====================
	&"attack_speed": 1.0,      # 攻速倍率（冷却 = 武器冷却 / 这个值）

	# ==================== 移动 ====================
	&"move_speed": 3.0,        # 米/秒
	&"jump_height": 1.0,       # 跳跃高度倍率
	&"extra_jumps": 0.0,       # 额外跳跃次数

	# ==================== 收益 ====================
	&"luck": 0.0,              # 幸运：只影响奖励稀有度，不影响战斗 RNG
	&"difficulty": 0.0,        # 难度：加敌人强度
	&"pickup_range": 5.0,      # 拾取半径（米）
	&"xp_gain": 1.0,           # 经验倍率（全局硬上限 10.0）
	&"gold_gain": 1.0,         # 金币倍率
	&"silver_gain": 1.0,       # 银币倍率

	# ==================== 条件增伤 ====================
	## 下面五个不是普通的伤害倍率，是**按目标状态**在 DamageSystem 里现算的。
	## 拆成独立 key 而不是塞进 damage_mult，因为它们的生效条件不同，
	## 混在一起以后没人查得清某一下为什么高。
	&"dmg_vs_elite": 0.0,        # 对精英 / 首领
	&"dmg_vs_full": 0.0,         # 对满血目标（>90%）
	&"dmg_close": 0.0,           # 近身（4 米内）
	&"dmg_missing_scale": 0.0,   # 每缺 1% 生命，增伤 N%（残血狂战）
	&"dmg_per_100hp": 0.0,       # 每 100 点最大生命，增伤 N%（厚土环）
	&"dmg_airborne": 0.0,        # 滞空时增伤（飘带）

	# ==================== 场景物 ====================
	&"jar_count": 0.0,           # 每关额外多刷几个罐子（南瓜灯）

	# ==================== 局内节奏 ====================
	&"extra_option": 0.0,      # 三选一变几选一
	&"heal_on_upgrade": 0.0,   # 每次三选一回复多少 HP
	&"dash_cd": 3.5,           # 冲刺冷却
}

## 走双曲压缩的属性（加算后还要再压一道）
const HYPERBOLIC: Array = [&"armor", &"evasion"]

## 倍率型属性（mul 才有意义；add 上去会被当成 +N 倍，基本不该用）
const MULTIPLICATIVE: Array = [
	&"damage_mult", &"projectile_speed", &"size", &"duration",
	&"knockback", &"attack_speed", &"move_speed", &"jump_height",
	&"xp_gain", &"gold_gain", &"silver_gain",
	&"dmg_vs_elite", &"dmg_vs_full", &"dmg_close",
	&"dmg_missing_scale", &"dmg_per_100hp", &"dmg_airborne",
]


static func has_key(k: StringName) -> bool:
	return BASE.has(k)


static func base(k: StringName) -> float:
	return float(BASE.get(k, 0.0))
