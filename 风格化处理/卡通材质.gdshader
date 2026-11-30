shader_type spatial;
// 卡通材质：硬边色阶 + 受击闪白
// ============================================================
// 为什么不用 StandardMaterial3D 的 DIFFUSE_TOON：
//    引擎自带的 toon 是平滑过渡的软阶梯，看上去只是"光照变平了一点"，
//    和描边凑在一起不够用 —— 描边要成立，明暗必须是明确的几段台阶。
//    这里自己写 light()，台阶位置和亮度全部可控。
//
// 三段光：暗部 + 中间档 + 亮部，两个阈值分别控制两条交界线在哪。
//   ndl < band_low            -> 0（只剩 ambient_floor 兜底）
//   band_low <= ndl < band_high -> level_mid
//   ndl >= band_high          -> 1
//
// ⚠️ ambient_light_disabled：关掉环境光，角色的暗部亮度完全由 ambient_floor 决定。
//    这样角色不会被环境光均匀提亮（那正是台阶糊掉的元凶），
//    但代价是角色和地形（地形用 TerraBrush 自己的着色器，仍然吃环境光）的暗部
//    可能不是同一个调子。觉得角色"浮在场景上"就优先调 ambient_floor。
//
// ⚠️ ambient_floor 做在 EMISSION 里，不是做在 light() 里：
//    light() 里带 ATTENUATION，投影里会被乘成 0，暗部就全黑了。

render_mode ambient_light_disabled;

uniform sampler2D albedo_tex : source_color, hint_default_white;
uniform vec4 albedo_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

// 暗部兜底亮度（代替环境光）
uniform float ambient_floor : hint_range(0.0, 1.0) = 0.20;
// 直射光总增益。1.0 会让白衣服直接过曝，0.5 左右才有台阶可看
uniform float light_gain : hint_range(0.0, 2.0) = 0.50;
// 两条交界线
uniform float band_low : hint_range(-1.0, 1.0) = 0.05;
uniform float band_high : hint_range(-1.0, 1.0) = 0.50;
// 中间档亮度（0.50 = 亮部的 50%）
uniform float level_mid : hint_range(0.0, 1.0) = 0.50;
// 交界处过渡宽度。0.02 是刀切硬边，0.09 已经糊成普通写实了 —— 0.05 是中间值：
// 有一条看得出位置的交界，但边缘是柔的而不是刀切
uniform float band_edge : hint_range(0.001, 0.4) = 0.05;

// 受击闪白：0 = 不闪，1 = 全白
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_power = 1.5;

// 菲涅尔边缘光：手绘动画的角色轮廓常有一道提亮，把角色从背景里"抠"出来。
// 做在 EMISSION 里而不是 RIM —— 本材质关了环境光、自己写 light()，
// RIM 那条管线在这套配置下不出效果。
uniform float rim_strength : hint_range(0.0, 2.0) = 0.0;
uniform vec4 rim_color : source_color = vec4(1.0, 0.88, 0.60, 1.0);

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb * albedo_color.rgb;
	ALBEDO = c;
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	EMISSION = c * ambient_floor
			+ flash_color.rgb * flash * flash_power
			+ rim_color.rgb * fres * rim_strength;
}

void light() {
	float ndl = dot(normalize(NORMAL), normalize(LIGHT));
	float k = level_mid * smoothstep(band_low - band_edge, band_low + band_edge, ndl)
		+ (1.0 - level_mid) * smoothstep(band_high - band_edge, band_high + band_edge, ndl);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * k * ATTENUATION * light_gain / PI;
}
