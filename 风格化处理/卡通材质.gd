extends RefCounted
## 卡通材质：把模型自带的 StandardMaterial3D 转成卡通着色器材质
## ============================================================
## 只搬「外观」这一层（albedo 贴图 / 变色），光照整套交给 卡通材质.gdshader 自己算。
##
## ⚠️ 为什么不再用 StandardMaterial3D 的 DIFFUSE_TOON / SPECULAR_TOON：
##    引擎自带的 toon 是平滑过渡的软阶梯，看上去只是"光照变平了一点"，
##    明暗之间没有明确的交界线，描边叠上去不成套。改成自定义 spatial 之后，
##    台阶位置 / 中间档亮度 / 暗部亮度全部是可调 uniform。
##
## ⚠️ 只认 1 个 surface。`material_override` 是一份材质盖住所有 surface，
##    surface 一多就会全部套用 surface 0 的贴图。
##
## ⚠️ 受击闪白不再写 mat.emission，改成 set_shader_parameter("flash", 值)。
##    这是本项目唯一一处调用方需要知道着色器存在的地方，写在 enemy_manager 里。

const SHADER := preload("res://风格化处理/卡通材质.gdshader")

static func build(src: Material, tag: String) -> ShaderMaterial:
	if src == null:
		push_error("[卡通材质] %s 的源材质为空" % tag)
		return null
	var s := src as StandardMaterial3D
	if s == null:
		push_error("[卡通材质] %s 的源材质不是 StandardMaterial3D -> 转不了卡通材质" % tag)
		return null
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("albedo_tex", s.albedo_texture)
	m.set_shader_parameter("albedo_color", s.albedo_color)
	return m
