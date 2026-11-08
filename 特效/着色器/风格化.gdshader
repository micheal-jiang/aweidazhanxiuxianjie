shader_type spatial;
// 风格化粒子材质：把照片级的柔焦贴图压成"画出来的"硬边色块。
//
// 只管粒子（GPUParticles3D 的 draw pass）。贴地贴花走 贴地投影.gdshader ——
// 那边的风格三步（硬边 / 色阶 / 描边）和本文件是同一套公式，只是 UV 来自深度还原
// 而不是网格 UV。改风格时两边一起改。
//
// 贴图约定：RGB 不看，只看 alpha 当"墨量"（我们所有特效贴图都是白 RGB + alpha 遮罩）。
//
// 三步：
//   1. 硬边    —— alpha 过 smoothstep，边缘从虚变实
//   2. 色阶    —— 按 alpha 分三段上色（冷 / 中 / 热），不再连续渐变
//   3. 描边    —— 把形状外扩一圈，减去本体，剩下的一环刷成深色，轮廓就"画"出来了
//
// 水墨那一档额外多一步：给 alpha 加一层噪声抖动，边缘就毛糙了，像笔触而不是矢量图。

render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform sampler2D main_tex : source_color, filter_linear_mipmap, repeat_disable;

// 主色。走 COLOR（粒子颜色 × 色带 × alpha 曲线）× tint，两边都乘一次。
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

// ---- 硬边 ----
uniform float shape_lo : hint_range(0.0, 1.0) = 0.10;
uniform float shape_hi : hint_range(0.0, 1.0) = 0.26;
// 边缘抖动强度。0 = 干净的矢量边；0.2 以上就毛糙了（水墨）
uniform float ragged : hint_range(0.0, 0.5) = 0.0;
uniform float ragged_scale : hint_range(1.0, 40.0) = 9.0;
uniform float ragged_speed : hint_range(0.0, 4.0) = 0.7;

// ---- 色阶 ----
uniform float band_a : hint_range(0.0, 1.0) = 0.30;   // 中色起点
uniform float band_b : hint_range(0.0, 1.0) = 0.62;   // 热色起点
uniform float cold_gain = 0.42;
uniform float hot_gain = 1.10;
uniform float hot_add = 1.40;
// 整体压色：换风格时用它把整套配色推到一起
uniform vec4 style_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

// ---- 描边 ----
uniform vec4 edge_color : source_color = vec4(0.05, 0.028, 0.02, 1.0);
uniform float edge_px : hint_range(0.0, 0.10) = 0.018;


void vertex() {
	// 粒子四边形拼成面向镜头的平面，自旋量在 INSTANCE_CUSTOM.x 里。
	// 缩放取 MODEL_MATRIX 各轴的模长，粒子的 scale_curve 才生效。
	float spin = INSTANCE_CUSTOM.x;
	mat4 bb = mat4(
		vec4(normalize(INV_VIEW_MATRIX[0].xyz) * length(MODEL_MATRIX[0].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[1].xyz) * length(MODEL_MATRIX[1].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[2].xyz) * length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(MODEL_MATRIX[3].xyz, 1.0));
	bb = bb * mat4(
		vec4(cos(spin), -sin(spin), 0.0, 0.0),
		vec4(sin(spin), cos(spin), 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
}


float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}


float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}


void fragment() {
	vec2 uv = UV;
	float wob = 0.0;
	if (ragged > 0.0) {
		float n = value_noise(uv * ragged_scale + vec2(TIME * ragged_speed, TIME * ragged_speed * 0.37));
		wob = (n - 0.5) * ragged;
	}

	float a = texture(main_tex, uv).a + wob;
	float shape = smoothstep(shape_lo, shape_hi, a);

	// 描边：四向取最大值 = 把形状外扩 edge_px，再减去本体，剩下的那一环就是轮廓
	float d = 0.0;
	if (edge_px > 0.0005) {
		d = max(d, texture(main_tex, uv + vec2(edge_px, 0.0)).a);
		d = max(d, texture(main_tex, uv - vec2(edge_px, 0.0)).a);
		d = max(d, texture(main_tex, uv + vec2(0.0, edge_px)).a);
		d = max(d, texture(main_tex, uv - vec2(0.0, edge_px)).a);
		d += wob;
	}
	float dilated = smoothstep(shape_lo, shape_hi, d);
	float ring = clamp(dilated - shape, 0.0, 1.0);

	// 三段色阶：冷（外圈）→ 中 → 热（核心），中间不留过渡
	vec3 base = COLOR.rgb * tint.rgb * style_tint.rgb;
	vec3 col = base * cold_gain;
	if (a > band_a) {
		col = base;
	}
	if (a > band_b) {
		col = base * hot_gain + vec3(hot_add);
	}
	col = mix(col, edge_color.rgb, ring);

	ALBEDO = col;
	ALPHA = max(shape, ring) * COLOR.a * tint.a;
}
