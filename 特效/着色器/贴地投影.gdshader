shader_type spatial;
// 贴地投影：把一张图"投"到它下方**真实渲染出来的那一面**地上。
//
// 【为什么不自己算地形高度铺网格】
// 地形是 TerraBrush 的 clipmap 网格，按 LOD 渲染 —— 近处细分、远处粗分。
// 高度图（getHeightAtPosition）给的是 1m 纹素的最近邻值，坡上和实际渲染面能差 0.3m 以上，
// 远处 LOD 一粗差得更多。自己铺网格永远追不上它，缺口就是地形三角形从网格中间穿出来。
//
// 【为什么不用 Decal】
// Decal 能投，但它只有标准贴图管线 —— 我们这四层靠自定义着色器做硬边、三段色阶、
// 描边（见 风格化.gdshader），换 Decal 等于把风格化整套丢掉。
//
// 【做法】
// 每个像素从深度缓冲还原"这条视线真正打到的那一点"的世界坐标，
// 换算成以贴片中心为原点的平面坐标，落在方框内就采样贴图。
// 不管地形怎么 LOD、怎么起伏，贴图永远贴在真正的地表上。
//
// 【几何】
// 一块包住投影范围的盒子，render_mode 里 cull_front + depth_test_disabled：
//   · cull_front —— 只画背面。一条视线穿过凸盒子只命中一个背面，正好画一次，
//     不会像正反两面都画那样叠出两倍透明度。
//   · depth_test_disabled —— 背面在深度上永远输给地形，开着深度测试就一个像素都画不出来。
//     遮挡交给"从深度缓冲还原世界坐标 + 出框 discard"，那是精确的；
//     靠着色器自己的深度去比反而会把整块贴花吃掉。
//
// ⚠️ 和 风格化.gdshader 的关系：风格化三步（硬边 / 色阶 / 描边）两边是同一套公式，
//    只是 UV 来源不同（那边是网格 UV，这边是世界坐标投影）。改风格时两边一起改。
//    多出来的只有本文件顶部的深度还原和出框判定。

render_mode unshaded, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled, blend_mix;

uniform sampler2D main_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

// 投影体：中心（世界坐标）、朝向、沿朝向的半长、垂直朝向的半宽、竖直半边
//
// 方贴花（爆炸焦痕）传 dir = (1,0)、half_len = half_wid；
// 条带（剑气犁地）传剑气方向、half_len 拉长、half_wid 压到几厘米。
// 同一个着色器、同一条出框判定，不分支。
uniform vec3 center = vec3(0.0);
uniform vec2 dir = vec2(1.0, 0.0);
uniform float half_len = 1.0;
uniform float half_wid = 1.0;
uniform float half_height = 4.0;

uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

// ---- 硬边 ----
uniform float shape_lo : hint_range(0.0, 1.0) = 0.10;
uniform float shape_hi : hint_range(0.0, 1.0) = 0.26;
// 边缘抖动强度。0 = 干净的矢量边；0.2 以上就毛糙了（水墨）
uniform float ragged : hint_range(0.0, 0.5) = 0.0;
uniform float ragged_scale : hint_range(1.0, 40.0) = 9.0;
uniform float ragged_speed : hint_range(0.0, 4.0) = 0.7;

// ---- 色阶 ----
uniform float band_a : hint_range(0.0, 1.0) = 0.30;
uniform float band_b : hint_range(0.0, 1.0) = 0.62;
uniform float cold_gain = 0.42;
uniform float hot_gain = 1.10;
uniform float hot_add = 1.40;
uniform vec4 style_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

// ---- 描边 ----
uniform vec4 edge_color : source_color = vec4(0.05, 0.028, 0.02, 1.0);
uniform float edge_px : hint_range(0.0, 0.10) = 0.018;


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
	// ---- 1. 深度缓冲 -> 世界坐标 ----
	// Godot 4 官方写法：屏幕 UV 和深度都还原成 NDC，乘 INV_PROJECTION 进视空间，
	// 再乘 INV_VIEW 回世界。投影矩阵自己处理了 reversed-Z，不用手动翻。
	float dpt = texture(depth_tex, SCREEN_UV).x;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, dpt);
	vec4 vpos = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vpos.xyz /= vpos.w;
	vec3 wpos = (INV_VIEW_MATRIX * vec4(vpos.xyz, 1.0)).xyz;

	// ---- 2. 出框就丢掉 ----
	// 写成"全部满足才留下"的正向判断：天空的深度还原出来可能是 NaN / inf，
	// 而 NaN 参与任何比较都是 false。用 `if (abs(...) > ...) discard` 这种反向写法，
	// NaN 会让条件为 false，于是天空也照样画出一片花花绿绿的东西。
	//
	// 投影矩形可以是任意朝向：把地面坐标投到 (沿朝向, 垂直朝向) 这组基上再比大小。
	vec2 p = wpos.xz - center.xz;
	vec2 ex = normalize(dir);
	vec2 ey = vec2(-ex.y, ex.x);
	float along = dot(p, ex);
	float across = dot(p, ey);
	bool inside = abs(along) <= half_len
			&& abs(across) <= half_wid
			&& abs(wpos.y - center.y) <= half_height;
	if (!inside) {
		discard;
	}

	// ---- 3. 投影 UV ----
	// u 顺着朝向，v 逆着垂直方向 —— dir=(1,0) 时就是原来的 "u 顺 +X、v 逆 +Z"
	vec2 uv = vec2(along / (2.0 * half_len) + 0.5, 0.5 - across / (2.0 * half_wid));

	// ---- 4. 以下与 风格化.gdshader 完全一致 ----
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
	vec3 base = tint.rgb * style_tint.rgb;
	vec3 col = base * cold_gain;
	if (a > band_a) {
		col = base;
	}
	if (a > band_b) {
		col = base * hot_gain + vec3(hot_add);
	}
	col = mix(col, edge_color.rgb, ring);

	ALBEDO = col;
	ALPHA = max(shape, ring) * tint.a;
}
