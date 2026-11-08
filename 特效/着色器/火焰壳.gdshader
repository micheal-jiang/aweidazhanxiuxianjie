shader_type spatial;
// 火焰壳：包在内核球外面的一层加法混合球壳。
//
// 只用一张灰度噪声贴图给"形状"，颜色全部在这里混 —— 换配色不用重做贴图。
// 两层 UV 以不同速度反向滚动，图案就不会像贴纸一样死死贴在球上，
// 而是自己"烧"起来。这是火球看起来是活的唯一原因。
//
// 贴图不需要 alpha 通道：黑 = 不发光，白 = 最亮，加法混合下天然就是透明度。

render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_disabled;

uniform sampler2D flow_a : repeat_enable, filter_linear_mipmap;
uniform sampler2D flow_b : repeat_enable, filter_linear_mipmap;

// 火焰最亮处 / 最暗处。两个都超过 1 才会被 glow_hdr_threshold 抓住起泛光。
uniform vec4 hot_color : source_color = vec4(1.0, 0.82, 0.36, 1.0);
uniform vec4 cool_color : source_color = vec4(1.0, 0.26, 0.04, 1.0);
uniform float energy : hint_range(0.0, 8.0) = 1.6;

// 两层滚动速度。A 慢一点绕球转，B 快一点斜着爬，错开才有"翻腾"的感觉。
uniform vec2 scroll_a = vec2(0.06, 0.015);
uniform vec2 scroll_b = vec2(-0.035, 0.05);
uniform float scale_b : hint_range(0.5, 4.0) = 1.9;

// 密度：两层相加后的放大系数。hardness：越大火焰纹越细、黑的地方越多。
uniform float density : hint_range(0.2, 3.0) = 1.3;
uniform float hardness : hint_range(0.5, 4.0) = 1.4;

void fragment() {
	vec2 uv_a = UV + scroll_a * TIME;
	vec2 uv_b = UV * scale_b + scroll_b * TIME;

	float a = texture(flow_a, uv_a).r;
	float b = texture(flow_b, uv_b).r;

	float mask = pow(clamp((a + b) * density * 0.5, 0.0, 1.0), hardness);

	ALBEDO = mix(cool_color.rgb, hot_color.rgb, clamp(b * 1.5, 0.0, 1.0)) * energy;
	ALPHA = mask;
}
