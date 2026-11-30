class_name StatSheet
extends RefCounted
## 属性结算表。全部加成的**唯一出口**。
##
##   value(key) = (初值 + Σ加算) × Π乘算
##
## 三层数值（照 Megabonk 的口径）：
##   Weapon Stat    武器自己的面板，每把武器一份（WeaponBase）
##   Character Stat 本类，宝典 / 道具 / 角色被动 / 神龛都改这里
##   Effective      实际生效 = Weapon Stat × Character Stat
##
## ⚠️ 别的地方不许再乘一遍百分比。要加成就在牌 / 道具里写一条 modifier。
##
## 为什么保留来源记录：一件道具给错属性时，只能靠"谁加的"定位。
## 代价是每 key 一个字符串数组，量级完全无所谓。

var _add: Dictionary = {}      # key -> float
var _mul: Dictionary = {}      # key -> float（初值 1）
var _src: Dictionary = {}      # key -> Array[{src, op, val}]，仅用于排查


func clear() -> void:
	_add.clear()
	_mul.clear()
	_src.clear()


# ================================================================
#  写入
# ================================================================

func add(key: StringName, v: float, src: StringName = &"") -> void:
	if not StatKeys.has_key(key):
		push_error("[Stat] 未登记的 key: %s（来源 %s）" % [key, src])
		return
	_add[key] = float(_add.get(key, 0.0)) + v
	_trace(key, src, "add", v)


func mul(key: StringName, v: float, src: StringName = &"") -> void:
	if not StatKeys.has_key(key):
		push_error("[Stat] 未登记的 key: %s（来源 %s）" % [key, src])
		return
	_mul[key] = float(_mul.get(key, 1.0)) * v
	_trace(key, src, "mul", v)


## 常用写法：+15% 就是 add_pct(key, 0.15)
func add_pct(key: StringName, pct: float, src: StringName = &"") -> void:
	mul(key, 1.0 + pct, src)


func _trace(key: StringName, src: StringName, op: String, v: float) -> void:
	if src == &"":
		return
	var list: Array = _src.get(key, [])
	if list.is_empty():
		_src[key] = list
	list.append({"src": src, "op": op, "val": v})


# ================================================================
#  读取
# ================================================================

func value(key: StringName) -> float:
	if not StatKeys.has_key(key):
		push_error("[Stat] 读了未登记的 key: %s" % key)
		return 0.0
	return (float(StatKeys.BASE[key]) + float(_add.get(key, 0.0))) \
			* float(_mul.get(key, 1.0))


## 护甲实际减伤。内部值走双曲：I / (0.75 + I)，永远到不了 1。
##   0.10 -> 11.8%   0.50 -> 40.0%   1.00 -> 57.1%   2.00 -> 72.7%
func armor_reduction() -> float:
	var i: float = maxf(value(&"armor"), 0.0)
	return i / (0.75 + i)


## 闪避实际概率。内部值走双曲：I / (1 + I)。
##   0.10 -> 9.1%   0.50 -> 33.3%   1.00 -> 50.0%   5.00 -> 83.3%
func evasion_chance() -> float:
	var i: float = maxf(value(&"evasion"), 0.0)
	return i / (1.0 + i)


## 必定暴击的概率（封顶 1.0）
func crit_chance() -> float:
	return clampf(value(&"crit_chance"), 0.0, 1.0)


## 超出 100% 的暴击率，按 overcrit_ratio 折算成「再暴击一次」的概率。
func overcrit_chance() -> float:
	var raw: float = value(&"crit_chance")
	var ratio: float = clampf(value(&"overcrit_ratio"), 0.0, 1.0)
	if raw <= 1.0 or ratio <= 0.0:
		return 0.0
	# 超出部分每满 100% 算一层，层内线性插值；这里只取一层
	return fmod(raw - 1.0, 1.0) * ratio


## 超出 100% 的暴击率有几整层（每层 = 必定多暴一次）
func overcrit_layers() -> int:
	var raw: float = value(&"crit_chance")
	var ratio: float = clampf(value(&"overcrit_ratio"), 0.0, 1.0)
	if raw <= 1.0 or ratio <= 0.0:
		return 0
	return int(floor((raw - 1.0) * ratio))


# ================================================================
#  排查
# ================================================================

