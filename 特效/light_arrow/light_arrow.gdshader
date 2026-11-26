shader_type canvas_item;
render_mode blend_add, unshaded;

// ============================================================
//  光矢 · 光柱（弹球对战 · 光之女皇球技能二）
//
//  ⚠⚠ 用户 2026-11-07：「我让你参考的是我给你的太阳舞的光柱特效」
//     所以质感是【从 特效/sun_dance/sun_dance.gdshader 的 ray_layer 搬过来的】，
//     只把「从中心放射」换成「沿一条直线传导」：
//       · 宽度从根到梢收窄 —— 锥形刀锋，不是等宽直筒
//       · 沿长度向外流动的能量脉冲（flow）—— 「不单调」的关键就是这一条
//       · 中轴近白，边缘随长度变色的彩虹
//       · 加性混合 + 抖色
//     这四样用 CanvasItem 的 polyline 逐层糊是做不出来的，别再回去改画法。
//
//  ⚠ 坐标全在【屏幕像素】空间里算：GDScript 侧已经把
//    「world_off + pos * world_zoom」算好传进来了（这个项目没有 Camera2D）。
// ============================================================

// 场地裁剪矩形（UV 空间：x, y, w, h）。整屏就给 (0,0,1,1)
uniform vec4 arena_uv = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec2 view_size = vec2(1080.0, 1920.0);

// ── 一道光的形状（全部沿用太阳舞那一套名字，方便对照）
uniform float thickness = 7.0;      // 半宽（屏幕像素，根部）
uniform float root_width = 1.55;    // 根部宽度倍数
uniform float taper = 0.52;         // 梢部宽度倍数（越小「粗→细」越明显）
uniform float edge_soft = 0.72;     // 0 硬刀锋 / 1 柔光带
uniform float tip_fade = 0.28;      // 末端在最后百分之几淡出
uniform float flow_freq = 7.0;      // 沿光柱有几个流动脉冲
uniform float flow_speed = 7.0;     // 脉冲跑多快
uniform float intensity = 1.0;
// 色相沿一条光柱走几圈：0 = 一条光柱一个纯色（截图里太阳舞刃的样子）/ 1 = 彩虹灯管
uniform float hue_turn = 0.20;
uniform float enraged_mix = 0.0;    // 0 粉紫彩虹 / 1 亮金
uniform float pure_mix = 0.0;       // 0 原样 / 1 低血狂暴：去掉一切彩与金，收成太阳般的纯白光

// ── 最多 6 道光（参数上限 beam_count = 9，这里取 6 够用；超了自动丢）
uniform int line_n = 0;
uniform vec2 la[6];        // 起点屏幕坐标
uniform vec2 lb[6];        // 终点屏幕坐标
uniform float line_lit[6]; // 点亮到哪儿（0..1）
uniform float line_k[6];   // 这道光整体的透明度

const float TWO_PI = 6.28318530718;
const int MAX_LINE = 6;

vec3 hsv2rgb(vec3 c) {
	vec3 rgb = clamp(abs(mod(c.x * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
	return c.z * mix(vec3(1.0), rgb, c.y);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// 一道光的贡献。idx 同时拿来当种子，几道平行光的流动相位不能一样
vec3 line_layer(int idx, vec2 px) {
	vec2 A = la[idx];
	vec2 B = lb[idx];
	vec2 dv = B - A;
	float L = length(dv);
	if (L < 2.0) {
		return vec3(0.0);
	}
	vec2 dir = dv / L;
	vec2 nrm = vec2(-dir.y, dir.x);

	// 起手之前光柱还没点亮，但【预告线】得从头到尾都是可见的 ——
	// 玩家要在光打过来之前就知道「这条线上会挨打」（用户 2026-11-07 要求）
	float lit = clamp(line_lit[idx], 0.0, 1.0);

	vec2 rel = px - A;
	float u = dot(rel, dir);
	float v = abs(dot(rel, nrm));

	float span = L * lit;
	float wmax = thickness * root_width;
	// 超出这条线两端的直接跳过（预告线最多铺到线段终点）
	if (u < -wmax * 1.2 || u > L + wmax * 1.2) {
		return vec3(0.0);
	}
	if (line_k[idx] < 0.004) {
		return vec3(0.0);
	}

	// 沿长度归一化：0 = 起点，1 = 线段终点
	float rn = clamp(u / L, 0.0, 1.0);

	// 常色 / 暴怒色。提前算，预告线也要用
	vec3 c_core = mix(vec3(1.0, 1.0, 0.97), vec3(1.0, 1.0, 0.88), enraged_mix);
	vec3 c_glow = mix(vec3(1.0, 0.72, 0.99), vec3(1.0, 0.82, 0.35), enraged_mix);
	//   ⚠⚠ 色相沿长度只走 0.20 圈（2026-11-07 第三次调）：
	//     0.55 圈时一条光柱自己就白→绿→黄→品红地变，看着像 RGB 灯带；
	//     用户要的是截图里太阳舞那种「一道刃 = 一个主色 + 窄白芯」。
	//     现在长度方向基本一色，三条之间的区别靠 idx 的 0.31 相位差来做。
	vec3 rbow = hsv2rgb(vec3(fract(rn * hue_turn - TIME * 0.06 + float(idx) * 0.31), 0.88, 1.12));
	vec3 c_edge = mix(c_glow, rbow, (1.0 - enraged_mix) * 0.85);

	// ── 低血狂暴（用户 2026-11-07：光女血量低于阈值时，另外两个技能的特效
	//     要和太阳舞一样，变成太阳般的纯光芒）。彩、金全收掉，只留暖白。
	c_core = mix(c_core, vec3(1.0, 1.0, 0.965), pure_mix);
	c_glow = mix(c_glow, vec3(0.98, 0.96, 0.90), pure_mix);
	c_edge = mix(c_edge, vec3(1.0, 0.975, 0.90), pure_mix);

	// ── ① 预告线：整条淡淡铺一层，未点亮的部分靠它「预告」
	//   ⚠ 它得覆盖全程（0..L），不能只在未点亮段 —— 否则点亮扫过去的时候，
	//     已经亮过的地方一熄灭，线就断了，看着像光柱在往回缩
	float pw = thickness * 1.05;
	float pre = 1.0 - smoothstep(pw * 0.55, pw * 1.25, v);
	// 尾巴（超出 L 的部分）不留
	pre *= 1.0 - step(L, u);
	vec3 accum = c_glow * pre * 0.20 * line_k[idx];

	if (lit < 0.002) {
		return accum;
	}

	// 沿长度收窄：根部粗、梢部细 —— 锥形刀锋（太阳舞里是沿半径收窄）
	float w = thickness * mix(root_width, taper, sqrt(rn));
	if (w < 0.35) {
		w = 0.35;
	}

	// ⚠ 横向兜底裁剪：任何一项（光带 / 外晕 / 传导头）都不许溢出到光柱 8 倍半宽以外。
	//   外晕本身延伸到 6.5w，所以这条线不会把它砍出硬边，只是拦住「算漏了乘 band」的情况。
	if (v > w * 8.0) {
		return accum;
	}

	// ── 光带剖面：数值直接照抄太阳舞 ray_layer
	//   ⚠ 2026-11-07 用户：「我最终只要看到高亮后的特效是我截图里的那样，你现在又
	//     直接过度的弄成平平无奇的光线了」。之前把亮度乘 0.74、外边界收到 2.70，
	//     结果就是一条细彩线。要的是太阳舞那种「粗、亮、彩色层次厚」的刀锋感。
	float e_in = mix(0.45, 0.18, edge_soft);
	float e_out = mix(1.90, 3.60, edge_soft);
	float band = 1.0 - smoothstep(w * e_in, w * e_out, v);
	band *= mix(1.0, band, 0.45);

	// 能量脉冲：太阳舞是 0.78 + 0.42（起伏很猛）。这里取 0.82 + 0.30 ——
	// 用户既要「跟截图一样亮」，也要「均匀一点」，这个幅度看得出流动、又不会成光斑串
	float flow = 0.82 + 0.30 * sin(rn * flow_freq * TWO_PI - TIME * flow_speed + float(idx) * 2.13);

	// 点亮段末端淡出（传导头附近收一下）
	float tail = 1.0 - smoothstep(span * (1.0 - clamp(tip_fade, 0.02, 0.9)), span, u);
	// 越远越暗一点点（照太阳舞：0.55 起）
	float radial = sqrt(1.0 - clamp(u / max(span, 1.0), 0.0, 1.0) * 0.55);
	// 峰值 ≈ band(1) × flow(1.12) × tail(1) × radial(1) × 0.95 ≈ 1.06（刚好压线）
	//   ⚠ 不能再高了：加性混合一到 1.0 就饱和成死白，彩色全被吃掉（翻车两次）
	float body = band * flow * tail * mix(0.55, 1.0, radial) * 0.95;

	// 配色：白色只占极窄中轴，剩下全给彩色 —— 照太阳舞，白芯到 1.7w 才完全转彩
	//   ⚠ 白芯一宽就变成一根白灯管，彩色全被盖掉
	float et = smoothstep(w * 0.22, w * 1.70, v);
	vec3 ray_col = mix(c_core, c_edge, et);

	// 光柱外面的柔和氛围光（照太阳舞：延伸到 5.5w，强度 0.34）
	float soft_glow = (1.0 - smoothstep(w * 1.4, w * 5.5, v)) * mix(0.12, 0.34, edge_soft);

	accum += ray_col * body + c_edge * soft_glow * tail;

	// 传导头：一个亮团领着光往前走。全亮了就不留（否则末端挂个白球）
	//
	// ⚠⚠⚠⚠⚠ 2026-11-07 用户报「特效会横着来一道白光」的根因就在这里：
	//   原来的 head 只在【沿光柱方向 u】用 smoothstep 收了口，
	//   垂直方向的 v 一个字都没限制 —— 于是 u ≈ span 那条【垂线】上，
	//   从 v = 0 一直到场地边界全都被加亮 0.75 + 0.35 ≈ 1.1，
	//   屏幕上就是一道横切整个场地的纯白光带（正好垂直于光柱）。
	//   传导头本来应该只是光柱上的一个「亮结」，横向必须和光柱同宽。
	if (lit < 0.985) {
		float head = 1.0 - smoothstep(0.0, w * 7.0, abs(u - span));
		float hband = 1.0 - smoothstep(w * e_in, w * e_out * 1.15, v);
		accum += (c_core * 0.72 + c_glow * 0.34) * head * hband;
	}

	return accum * line_k[idx] * intensity;
}

void fragment() {
	// ── 场地裁剪：场地外一个像素都不许亮（否则会糊到 HUD 上）
	vec2 q = (UV - arena_uv.xy) / max(arena_uv.zw, vec2(0.0001));
	float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);

	vec3 accum = vec3(0.0);
	if (inside > 0.5 && line_n > 0) {
		vec2 px = UV * view_size;
		for (int i = 0; i < MAX_LINE; i++) {
			if (i >= line_n) {
				break;
			}
			accum += line_layer(i, px);
		}
	}

	// 抖色：抹掉大面积柔光在 8bit 输出上的同心色带
	float dither = (hash21(FRAGCOORD.xy + vec2(fract(TIME) * 97.0)) - 0.5) / 200.0;
	COLOR = vec4(max(accum + dither, vec3(0.0)), 1.0);
}
