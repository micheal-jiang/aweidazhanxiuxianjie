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
## 对外只暴露两种东西：一个"播一下"的动作（爆炸 / 剑气痕迹），和一个槽位号（弹体 / 飞剑）。
## 槽位号是整数，游戏逻辑拿不到节点，也就没法绕过这里去改特效。
##
## 四类东西长得像但寿命模型不同，所以各有一套：
##   爆发（burst）—— 播一遍自己收，一次性
##   弹体（orb）—— 有槽位号，跟着弹道挪，用完还回来
##   飞剑（sword）—— 同弹体，只是剑走直线、朝向定死
##   贴地痕迹（scar）—— 一次性，但数量多、互相重叠，轮转复用
##
## 爆发和弹体按**元素**分族。每族用哪个预制体、池子多大，
## 全在 burst_scenes / orb_scenes 两个数组里按顺序排 —— 加第二族（冰、雷、风）
## 只要往 Element 枚举和这两个数组末尾各加一项，本脚本的逻辑一行都不用动。

## 元素族。下标同时是 burst_scenes / orb_scenes 的下标，
## 三处靠顺序对齐 —— _ready() 会检查长度，配不齐直接报错，不静默降级。
## 目前只有火。冰族整套已经删掉（2026-11-09），只剩火球一张弹体卡。
enum Element { FIRE }

## 命中爆发，按元素排列：FIRE = 火球爆炸。
@export var burst_scenes: Array[PackedScene] = [
	preload("res://特效/预制体/火球爆炸.tscn"),
]
## 每种元素各自同时存在的爆炸实例数。一次爆炸要演 2.8 秒（贴痕 + 烟），
## 攻速上来后一秒能炸两三下，池子小了会把还没演完的爆炸抢去重播。
@export var burst_pool: int = 16

## 弹体本体，按元素排列：FIRE = 火球本体。
@export var orb_scenes: Array[PackedScene] = [
	preload("res://特效/预制体/火球本体.tscn"),
]
## 每种元素各自同时在飞的球数。武器系统按 orb_capacity() 建自己的槽位表，
## 数量只在这里定义。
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

var _bursts: Array = []         # [元素] -> Array[Node]
var _burst_cursor: Array = []   # [元素] -> int

var _orbs: Array = []           # [元素] -> Array[Node]
var _orb_free: Array = []       # [元素] -> Array[int]（空闲槽位栈）

var _swords: Array = []
var _sword_free: Array = []

var _scars: Array = []
var _scar_cursor: int = 0


func _ready() -> void:
	var n: int = Element.size()
	if burst_scenes.size() != n or orb_scenes.size() != n:
		push_error("[特效总管] burst_scenes 有 %d 项、orb_scenes 有 %d 项，但 Element 有 %d 种 —— 检查器里没按元素配齐" % [
			burst_scenes.size(), orb_scenes.size(), n])
		return

	for e in range(n):
		_bursts.append(_build_pool(burst_scenes[e], burst_pool))
		_burst_cursor.append(0)
		_orbs.append(_build_pool(orb_scenes[e], orb_pool))
		var free: Array = []
		for i in range(orb_pool):
			free.append(i)
		_orb_free.append(free)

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


## 地形（TerraBrush）。爆发和剑痕都要靠它知道地面在哪一高度 ——
## Decal 是从自己的 AABB 往下投的，盒子不压在真实地面上就投不到。
## 必须在第一次 burst_impact / scar_mark 之前调用，arena 在 _ready 里注入。
func set_terrain(t: Node) -> void:
	for e in range(_bursts.size()):
		for b in _bursts[e]:
			b.set_terrain(t)
	for s in _scars:
		s.set_terrain(t)


# ---------------- 爆发 ----------------

## 在 pos 处按元素炸开。radius 是爆炸半径（米），视觉尺寸跟着它走。
## 贴地痕迹的位置就是爆炸点本身 —— 贴片读深度缓冲往脚下投影，不采样地形。
func burst_impact(elem: int, pos: Vector3, radius: float) -> void:
	var nodes: Array = _bursts[elem]
	var idx: int = _burst_cursor[elem]
	_burst_cursor[elem] = (idx + 1) % nodes.size()
	nodes[idx].play(pos, radius)


# ---------------- 弹体本体 ----------------

## 该元素的弹体槽位总数。武器系统照这个数建自己的槽位表 ——
## 一个弹体配一个视觉，数量只有这一处定义，避免两边各写一个数字然后偷偷对不上。
func orb_capacity(elem: int) -> int:
	return _orbs[elem].size()


## 要一个弹体视觉，返回槽位号。radius 决定整个特效的缩放，
## 所以升级把球变大时，外壳、拖尾、碎屑会一起长大。
## dir 是水平飞行方向 —— 火球是圆的，用不上这个参数，留着是给以后的尖头弹体。
func orb_spawn(elem: int, pos: Vector3, radius: float, dir: Vector3) -> int:
	var idx: int = _orb_free[elem].pop_back()
	_orbs[elem][idx].play(pos, radius, dir)
	return idx


## 每帧把球挪到新的飞行位置。拖尾靠发射点自己移动产生，这里不用给方向。
func orb_move(elem: int, idx: int, pos: Vector3) -> void:
	_orbs[elem][idx].move_to(pos)


## 回收槽位。停发射、隐藏、槽位还回池子。
func orb_release(elem: int, idx: int) -> void:
	_orbs[elem][idx].stop()
	_orb_free[elem].append(idx)


# ---------------- 飞剑本体 ----------------

## 飞剑槽位总数。和弹体一样，武器系统照这个数建槽位表。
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
## 痕迹自己沿路径采样地形，把 Decal 的盒子套在那段起伏上 —— 这里只给世界里的路径。
func scar_mark(from: Vector3, dir: Vector3, length: float) -> void:
	var s = _scars[_scar_cursor]
	_scar_cursor = (_scar_cursor + 1) % _scars.size()
	s.play(from, dir, length)
