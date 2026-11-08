extends Node3D
## 特效总管 —— 游戏逻辑唯一能接触的特效入口。
##
## 放在 arena 场景里（节点名 VFX）。scripts/ 下的游戏代码只调这里的公开方法，
## 不直接碰粒子、材质、贴图。想换一套视觉，改 特效/ 文件夹里的东西就行，
## 游戏逻辑一行都不用动。
##
## 池化：预制体在 _ready 时全部建好并隐藏，用的时候轮着播。
## 运行期不实例化、不销毁节点，避免战斗里反复创建对象掉帧。
##
## 对外只暴露两种东西：一个"播一下"的动作（爆炸 / 剑气痕迹），和一个槽位号（火球 / 飞剑）。
## 槽位号是整数，游戏逻辑拿不到节点，也就没法绕过这里去改特效。
##
## 三类东西长得像但寿命模型不同，所以各有一套：
##   爆发（burst）—— 播一遍自己收，一次性
##   本体（orb / sword）—— 有槽位号，跟着弹道挪，用完还回来
##   贴地痕迹（scar）—— 一次性，但数量多、互相重叠，轮转复用

## 火球命中爆炸。想换成别的爆炸效果，在检查器里改这个引用。
@export var burst_scene: PackedScene = preload("res://特效/预制体/火球爆炸.tscn")
## 同时存在的爆炸实例数。一次爆炸要演 2.8 秒（焦痕 + 烟），
## 攻速上来后一秒能炸两三下，池子小了会把还没演完的爆炸抢去重播。
@export var burst_pool: int = 16

## 火球本体（飞行中那颗烧着的球）。想换整套外形，在检查器里改这个引用。
@export var orb_scene: PackedScene = preload("res://特效/预制体/火球本体.tscn")
## 同时在飞的球数。武器系统按 orb_capacity() 建自己的槽位表，数量只在这里定义。
@export var orb_pool: int = 16

## 飞剑本体（御剑弹道）。想换整套外形，在检查器里改这个引用。
@export var sword_scene: PackedScene = preload("res://特效/预制体/飞剑.tscn")
## 同时在飞的剑数（峰值：5 剑 × 0.36s × 2 发/秒 ≈ 4 把）。
@export var sword_pool: int = 16

## 剑气犁地的一道痕迹。
@export var scar_scene: PackedScene = preload("res://特效/预制体/剑痕.tscn")
## 同时存在的痕迹数。一条活 1.4 秒、一次出鞘能犁好几道，8 条够用；
## 轮转复用 —— 超了就先抢最早的那条。
@export var scar_pool: int = 8

var _bursts: Array = []
var _burst_cursor: int = 0

var _orbs: Array = []
var _orb_free: Array = []      # 空闲槽位（栈）

var _swords: Array = []
var _sword_free: Array = []

var _scars: Array = []
var _scar_cursor: int = 0


func _ready() -> void:
	_bursts = _build_pool(burst_scene, burst_pool)
	_orbs = _build_pool(orb_scene, orb_pool)
	for i in range(_orbs.size()):
		_orb_free.append(i)
	_swords = _build_pool(sword_scene, sword_pool)
	for i in range(_swords.size()):
		_sword_free.append(i)
	_scars = _build_pool(scar_scene, scar_pool)


func _build_pool(scene: PackedScene, count: int) -> Array:
	var out: Array = []
	for i in range(count):
		var n = scene.instantiate()
		n.visible = false
		add_child(n)
		out.append(n)
	return out


# ---------------- 爆发 ----------------

## 火球命中爆炸。radius 是爆炸半径（米），视觉尺寸跟着它走。
## 贴地焦痕的位置就是爆炸点本身 —— 贴片读深度缓冲往脚下投影，不采样地形。
func fireball_impact(pos: Vector3, radius: float) -> void:
	var b = _bursts[_burst_cursor]
	_burst_cursor = (_burst_cursor + 1) % _bursts.size()
	b.play(pos, radius)


# ---------------- 火球本体 ----------------

## 火球视觉槽位总数。武器系统照这个数建自己的槽位表 ——
## 一个火球配一个视觉，数量只有这一处定义，避免两边各写一个数字然后偷偷对不上。
func orb_capacity() -> int:
	return _orbs.size()


## 要一个火球视觉，返回槽位号。radius 决定整个特效的缩放，
## 所以升级把球变大时，火焰壳、拖尾、火星会一起长大。
func fireball_spawn(pos: Vector3, radius: float) -> int:
	var idx: int = _orb_free.pop_back()
	_orbs[idx].play(pos, radius)
	return idx


## 每帧把火球挪到新的飞行位置。拖尾靠发射点自己移动产生，这里不用给方向。
func fireball_move(idx: int, pos: Vector3) -> void:
	_orbs[idx].move_to(pos)


## 回收槽位。停发射、隐藏、槽位还回池子。
func fireball_release(idx: int) -> void:
	_orbs[idx].stop()
	_orb_free.append(idx)


# ---------------- 飞剑本体 ----------------

## 飞剑槽位总数。和火球一样，武器系统照这个数建槽位表。
func sword_capacity() -> int:
	return _swords.size()


## 要一个飞剑视觉，返回槽位号。dir 决定剑身朝向，出鞘那一刻就定死。
func sword_spawn(pos: Vector3, dir: Vector3) -> int:
	var idx: int = _sword_free.pop_back()
	_swords[idx].play(pos, dir)
	return idx


## 每帧把剑挪到新的位置。剑只走直线，朝向不变。
func sword_move(idx: int, pos: Vector3) -> void:
	_swords[idx].move_to(pos)


func sword_release(idx: int) -> void:
	_swords[idx].stop()
	_sword_free.append(idx)


# ---------------- 贴地痕迹 ----------------

## 从 from 沿 dir 犁出 length 米的一道剑气痕迹。
## 贴地由痕迹自己读深度缓冲完成，这里只给世界里的路径。
func scar_mark(from: Vector3, dir: Vector3, length: float) -> void:
	var s = _scars[_scar_cursor]
	_scar_cursor = (_scar_cursor + 1) % _scars.size()
	s.play(from, dir, length)
