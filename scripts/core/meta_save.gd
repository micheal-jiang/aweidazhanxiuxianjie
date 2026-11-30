class_name MetaSave
extends RefCounted
## 局外存档。一局结束才写一次，开局读一次。
##
## 为什么不做成 autoload：项目里 autoload 只有一个 MotionComfort，
## 而且 `--check-only` 下看不见 autoload —— 全靠依赖注入的东西更好测。
## 这里用静态类，谁需要谁调。
##
## 存档格式是 JSON，字段少、能手动改、坏了也能一眼看出是哪一项。
## 路径 user://meta.json（Windows 在 %APPDATA%\Godot\app_userdata\... 下）。

const PATH: String = "user://meta.json"
const VERSION: int = 1

## 默认解锁的角色。新玩家一进来就有三个能玩，不是只有一个。
const DEFAULT_UNLOCKED: Array = ["sir_oofie", "fox", "monke"]

## 解锁价格（银币）。按"玩起来差别多大"定价，不看强度。
const PRICE: Dictionary = {
	"calcium": 200, "clumsy": 200, "tony": 300,
	"athena": 300, "bandit": 300, "birdo": 300,
	"ninja": 450, "vlad": 450, "noelle": 450,
	"ogre": 450, "bush": 450, "amog": 450,
	"cl4nk": 600, "spaceman": 600, "robinette": 600,
	"megachad": 800, "chadwell": 800, "dicehead": 900,
}

## 银币换算。**只按"打得好不好"给，不看随机掉落** ——
## 否则玩家会觉得多刷几局比打得好更划算。
const SILVER_PER_KILL: float = 1.0
const SILVER_PER_MINUTE: float = 6.0
const SILVER_PER_STAGE: float = 40.0

var total_silver: int = 0
var runs: int = 0
var best_stage: int = 0
var best_time: float = 0.0
var total_kills: int = 0
var unlocked: Array = []


static func load_or_new() -> MetaSave:
	var m := MetaSave.new()
	m.unlocked = DEFAULT_UNLOCKED.duplicate()
	if not FileAccess.file_exists(PATH):
		return m
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		push_warning("[存档] 打不开 %s，按新档处理" % PATH)
		return m
	var txt: String = f.get_as_text()
	f.close()
	var data = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		push_warning("[存档] 内容不是 JSON 对象，按新档处理")
		return m
	m.total_silver = int(data.get("total_silver", 0))
	m.runs = int(data.get("runs", 0))
	m.best_stage = int(data.get("best_stage", 0))
	m.best_time = float(data.get("best_time", 0.0))
	m.total_kills = int(data.get("total_kills", 0))
	# 存档里的解锁列表是真相；默认列表只用于_新档_。
	# 合并而不是覆盖：以后新增默认角色时老档也能拿到。
	for id in data.get("unlocked", []):
		if not m.unlocked.has(String(id)):
			m.unlocked.append(String(id))
	return m


func save() -> void:
	var data := {
		"version": VERSION,
		"total_silver": total_silver,
		"runs": runs,
		"best_stage": best_stage,
		"best_time": best_time,
		"total_kills": total_kills,
		"unlocked": unlocked,
	}
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		push_error("[存档] 写不了 %s" % PATH)
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func is_unlocked(id: String) -> bool:
	return unlocked.has(id)


func price_of(id: String) -> int:
	return int(PRICE.get(id, 0))


## 买一个角色。钱不够/已有/没有定价都返回 false。
func unlock(id: String) -> bool:
	if is_unlocked(id):
		return false
	var p: int = price_of(id)
	if p <= 0 or total_silver < p:
		return false
	total_silver -= p
	unlocked.append(id)
	save()
	return true


## 一局结束结算。返回本局拿到的银币。
func settle(kills: int, seconds: float, stage: int, silver_gain: float) -> int:
	var raw: float = float(kills) * SILVER_PER_KILL \
			+ (seconds / 60.0) * SILVER_PER_MINUTE \
			+ float(stage) * SILVER_PER_STAGE
	var gained: int = int(round(raw * maxf(silver_gain, 0.0)))
	total_silver += gained
	runs += 1
	total_kills += kills
	best_stage = maxi(best_stage, stage)
	best_time = maxf(best_time, seconds)
	save()
	return gained
