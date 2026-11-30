shader_type spatial;
// 地形风格化：内置地形采样 + 卡通两段光 + 饱和度提升 + 边缘光
//
// ⚠️ 这是 TerraBrush 的 customShader 入口，替换的是**整个 clipmap 地形材质**
//    （C++ 侧直接渲染，场景树里没有 MeshInstance3D，不能按普通 Mesh 改材质）。
//
// ⚠️ 必须 include **heightmap_**clipmap_shader_include，不是 clipmap_shader_include。
//    后者是植被/水面的头，只声明 HeightmapTextures / OffsetPosition，里面没有
//    贴图数组和 calculateHeightmapFragment。include 错了的症状很明确：
//    地形能渲染、高度也对，但**完全没有贴图**，整片是纯色 —— 2026-11-17 踩过。
//
// ⚠️ uniform 全部在 include 里声明过了，这里**一个都不能再声明**，
//    重复声明会编译失败。要加参数只能加新名字。
//
// 和内置写实版的差别只有三处：
//   diffuse_toon 取代 diffuse_burley   —— 光照压成明确的两段
//   specular_disabled                  —— 去掉写实高光
//   饱和度/亮度重映射 + 边缘光          —— 往手绘动画的纯色块靠
render_mode cull_back, blend_mix, depth_draw_opaque, diffuse_toon, specular_disabled;

#include "res://addons/terrabrush/Resources/Shaders/heightmap_clipmap_shader_include.gdshaderinc"

varying vec3 _worldVertex;
varying vec3 _worldNormal;
varying vec3 _triplanarPos;
varying vec3 _triplanarPowerNormal;

// 贴图本身是手绘的；这里再推一点饱和度，让色块更像平涂
uniform float saturation : hint_range(0.5, 2.0) = 1.35;
uniform float brightness : hint_range(0.2, 2.0) = 0.52;
// 落日场景的暖色增益。贴图本身是黄绿色的土，不推一把会显得"发霉"。
// 只提红压蓝，不改明度，地形起伏不会被染色抹平。
uniform vec3 warm_tint : source_color = vec3(1.22, 0.86, 0.62);
// 边缘光：手绘动画的轮廓常有一道提亮，用它把地形和角色压出层次
uniform float rim_strength : hint_range(0.0, 2.0) = 0.18;



vec3 saturate_color(vec3 c, float s) {
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	return mix(vec3(l), c, s);
}


void vertex() {
	_worldVertex = vec3(0);
	_worldNormal = vec3(0);
	_triplanarPos = vec3(0);
	_triplanarPowerNormal = vec3(0);
	calculateHeightmapVertex(
		MODEL_MATRIX,
		CUSTOM0,
		COLOR,
		VERTEX,
		NORMAL,
		_worldVertex,
		_worldNormal,
		_triplanarPos,
		_triplanarPowerNormal
	);
}


void fragment() {
	vec3 albedo = vec3(0.0);
	vec3 nrm = vec3(0.0);
	float metallic_v = 0.0;
	float specular_v = 0.0;
	float roughness_v = 1.0;

	calculateHeightmapFragment(
		_worldVertex,
		_worldNormal,
		_triplanarPos,
		_triplanarPowerNormal,
		COLOR,
		albedo,
		nrm,
		metallic_v,
		specular_v,
		roughness_v
	);

	vec3 c = saturate_color(albedo, saturation) * brightness;


	ALBEDO = saturate_color(albedo, saturation) * brightness * warm_tint;
	NORMAL_MAP = nrm;
	METALLIC = metallic_v;
	SPECULAR = specular_v;
	ROUGHNESS = roughness_v;

	RIM = rim_strength;
	RIM_TINT = 0.35;
}
