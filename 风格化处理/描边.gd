extends RefCounted
## 角色描边：给材质挂一个「反面外壳」pass
## ============================================================
## 原理见 描边.gdshader。这里只负责按档位造材质并缓存。
##
## ⚠️ 描边材质必须**全局共用同一份**。敌人材质是逐只 duplicate 的（受击闪白要独立），
##    但 next_pass 要是跟着复制，就是 252 份材质、252 套 uniform —— 纯浪费。
##    所以按档位做缓存，同档角色拿到的是同一个 Material 实例。
##
## ⚠️ 为什么从 StandardMaterial3D + grow_amount 换成 ShaderMaterial：
##    实测 grow_amount 在这批蒙皮 glb 上完全不生效（0.02 改到 2.0 轮廓纹丝不动），
##    而同一套顶点外扩写进自定义着色器就正常。见 memory 2026-11-10。

const SHADER := preload("res://风格化处理/描边.gdshader")

## 描边分档。数值越大边越粗，用来一眼区分威胁等级。
enum Tier { NORMAL, ELITE, BOSS }

## 各档线宽（**世界空间米数**）。要改线宽就改这里，全项目同档角色一起变。
## 参考：正常游戏视角下 1 米 ≈ 140 像素，所以 0.007 m 大约是 1 个像素的线。
## ⚠️ 低于 1 像素的线会开始闪（每帧采样点不同），再细就不是"细线"而是"噪点"了。
const WIDTH: Dictionary = {
	Tier.NORMAL: 0.007,
	Tier.ELITE: 0.007,
	Tier.BOSS: 0.007,
}

## 描边颜色。纯黑太硬（像剪贴画贴上去的），改成偏冷的中性深色，
## 让它落在"暗部"里而不是浮在画面最前面。
const COLOR: Color = Color(0.11, 0.10, 0.14)

static var _cache: Dictionary = {}

static func material(tier: int) -> ShaderMaterial:
	if _cache.has(tier):
		return _cache[tier]
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("line_color", COLOR)
	m.set_shader_parameter("width", float(WIDTH[tier]))
	_cache[tier] = m
	return m

static func apply(mat: Material, tier: int) -> void:
	if mat == null:
		push_error("[描边] 材质为空，挂不上描边")
		return
	mat.next_pass = material(tier)
