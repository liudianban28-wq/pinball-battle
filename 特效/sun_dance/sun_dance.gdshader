shader_type canvas_item;
render_mode blend_add, unshaded;

// ============================================================
//  Sun Dance - 光之女皇「太阳舞」光刃（弹球对战适配版）
//
//  原版来自 sun_dance_demo（泰拉瑞亚光之女皇二创）。
//  相对原版只加不改：
//   · arena_uv   ：把光刃裁剪在场地矩形内（弹球对战的场地只占屏幕中间一块，
//                  不裁的话光刃会糊到 HUD 和场外墙上）
//   · spin_dir   ：顺/逆时针可切（原版只顺时针，换个球可以反过来）
//   · enraged_mix：原版是 bool 开/关，这里给个 0~1 的连续量，可以中途渐变
//  其余（垂线距离等宽、三组错开、拖影、光雾、抖色）一个字没动。
// ============================================================

uniform vec2  center_uv     = vec2(0.5, 0.5);    // 施法者在屏幕上的归一化位置
uniform vec2  aspect_vec    = vec2(0.5625, 1.0); // (宽/高, 1.0) 消除拉伸（竖屏默认）
uniform float spin          = 0.0;               // 全局旋转角（弧度）
uniform float spin_dir      = 1.0;               // 1 = 顺时针 / -1 = 逆时针
uniform float ray_count     = 6.0;               // 每组光刃数量
uniform float thickness     = 0.0042;            // 光刃半宽（screen height 为单位）
uniform float length_ratio  = 1.0;               // 最大半径（screen height 为单位）
uniform float taper_amount  = 0.28;              // 末端宽度倍数（做刀尖）
uniform float root_width    = 1.35;              // 根部宽度倍数（越大「粗→细」越明显）
uniform float edge_soft     = 0.65;              // 边缘光晕化 0 = 硬刀锋 / 1 = 柔光带
uniform float tip_fade      = 0.32;              // 末端在最后百分之几的长度里淡出
uniform float core_size     = 0.014;             // 中心核心半径
uniform float intensity     = 1.0;
uniform float enraged_mix   = 0.0;               // 0 粉紫彩虹 / 1 亮金
uniform float pure_mix      = 0.0;               // 0 原样 / 1 低血狂暴：去掉一切彩与金，收成太阳般的纯白光

// 三组光刃：角度错开 / 透明度 / 生长进度
uniform vec3 set_offset = vec3(0.0, 0.2618, 0.5236);
uniform vec3 set_alpha  = vec3(0.0, 0.0, 0.0);
uniform vec3 set_len    = vec3(0.0, 0.0, 0.0);

// 场地裁剪矩形（UV 空间：x, y, w, h）。整屏就给 (0,0,1,1)
uniform vec4 arena_uv = vec4(0.0, 0.0, 1.0, 1.0);

// 根部让位（占光刃全长的比例）。
// ⚠ 弹球对战里这个必须开：18 条刃全在球心交汇，根部本来就最粗（1.35 倍），
//   叠在一起直接饱和成一坨白饼，把球整个吞掉。给个 0~0.2 的让位，
//   中心只留核心光点，球就看得见了。
uniform float root_gap = 0.0;

// 0 = 省电（三组实刃）/ 1 = 标准（加拖影）/ 2 = 完整（加中心光雾）
uniform int quality = 2;

const float TWO_PI = 6.28318530718;

vec3 hsv2rgb(vec3 c) {
	vec3 rgb = clamp(abs(mod(c.x * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
	return c.z * mix(vec3(1.0), rgb, c.y);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// 单组光刃的贡献
// ghost = 0 实刃 / 1 拖影（更宽、更暗，制造旋转残像）
vec3 ray_layer(
	float a, float r, float rn, float seg,
	float spin_i, float ga, float gl, float seed, float ghost,
	vec3 c_core, vec3 c_edge
) {
	if (ga < 0.002) {
		return vec3(0.0);
	}

	// 到最近一条光刃中心线的角度差
	float da = mod(a - spin_i + seg * 0.5, seg) - seg * 0.5;

	// 垂线距离：等宽光带的正确算法（用角度差会得到近粗远细的扇形）
	float d = abs(r * sin(da));

	// 根部更粗、末端收窄 —— 「从身体喷出」的锥形刀锋
	// ⚠ root_width 是根部倍数、taper_amount 是末端倍数，比值越大「粗→细」越夸张
	float rn_c = clamp(rn, 0.0, 1.0);
	float rn_t = mix(rn_c, sqrt(rn_c), 0.5);
	float w = thickness * (1.0 + ghost * 0.9) * mix(root_width, taper_amount, rn_t);

	// 光带剖面：细硬核 + 外晕
	// edge_soft 把它从「硬边刀锋」推到「柔光带」：内边界更靠里、外边界更远
	float e_in  = mix(0.45, 0.18, edge_soft);
	float e_out = mix(1.90, 3.60, edge_soft);
	float band = 1.0 - smoothstep(w * e_in, w * e_out, d);
	band *= mix(1.0, band, 0.45);

	// 沿半径向外流动的能量脉冲
	float flow = 0.78 + 0.42 * sin(r * 17.0 - TIME * 8.0 + seed * 6.0);

	// 有效长度遮罩 + 沿半径衰减
	float len_r = max(length_ratio * gl, 0.0001);
	float len_mask = 1.0 - smoothstep(len_r * (1.0 - clamp(tip_fade, 0.02, 0.9)), len_r, r);
	float radial_fade = sqrt(1.0 - clamp(r / len_r, 0.0, 1.0));
	float body = band * len_mask * mix(0.55, 1.0, radial_fade) * flow;

	// 光刃外面的柔和氛围光
	float soft_glow = (1.0 - smoothstep(w * 1.4, w * 5.5, d)) * mix(0.12, 0.34, edge_soft);

	// 根部让位：刀锋从中心外一圈才开始亮，中心留给核心
	if (root_gap > 0.0) {
		float gr = root_gap * len_r;
		float gm = smoothstep(gr * 0.45, gr, r);
		body *= gm;
		soft_glow *= gm;
	}

	// 白色只占极窄中轴，剩下全给彩色
	float edge_t = smoothstep(w * 0.22, w * 1.7, d);
	vec3 ray_col = mix(c_core, c_edge, edge_t);

	return (ray_col * body + c_edge * soft_glow * len_mask) * ga;
}

void fragment() {
	// ── 场地裁剪：场地外一个像素都不许亮
	vec2 q = (UV - arena_uv.xy) / max(arena_uv.zw, vec2(0.0001));
	float inside = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
	if (inside < 0.5) {
		COLOR = vec4(0.0);
	} else {
		vec2 p = (UV - center_uv) * aspect_vec;
		float r = length(p);
		float a = atan(p.y, p.x);

		float seg = TWO_PI / ray_count;
		float rn = r / max(length_ratio, 0.0001);

		// 常色：白核 + 粉紫晕 ／ 暴怒：暖白核 + 亮金晕
		vec3 c_core = mix(vec3(1.0, 1.0, 0.97), vec3(1.0, 1.0, 0.88), enraged_mix);
		vec3 c_glow = mix(vec3(1.0, 0.70, 0.98), vec3(1.0, 0.82, 0.35), enraged_mix);

		vec3 rbow = hsv2rgb(vec3(fract(rn * 1.15 - TIME * 0.12), 0.88, 1.12));
		vec3 c_edge = mix(c_glow, rbow, 1.0 - enraged_mix);

		// ── 低血狂暴（用户 2026-11-07：「彩色光芒变得像太阳一般的纯光芒」）
		//   pure_mix = 1 时把彩、金全部收掉，只留一层暖白 —— 像直视太阳那种纯光。
		c_core = mix(c_core, vec3(1.0, 1.0, 0.965), pure_mix);
		c_glow = mix(c_glow, vec3(0.98, 0.96, 0.90), pure_mix);
		c_edge = mix(c_edge, vec3(1.0, 0.975, 0.90), pure_mix);

		vec3 accum = vec3(0.0);

		float s0 = spin * spin_dir;
		float off_x = set_offset.x * spin_dir;
		float off_y = set_offset.y * spin_dir;
		float off_z = set_offset.z * spin_dir;

		accum += ray_layer(a, r, rn, seg, s0 + off_x, set_alpha.x, set_len.x, 0.00, 0.0, c_core, c_edge);
		accum += ray_layer(a, r, rn, seg, s0 + off_y, set_alpha.y, set_len.y, 0.33, 0.0, c_core, c_edge);
		accum += ray_layer(a, r, rn, seg, s0 + off_z, set_alpha.z, set_len.z, 0.66, 0.0, c_core, c_edge);

		// 拖影层：最贵的一块，按档位开关
		if (quality >= 1) {
			const float GHOST_LAG = 0.05;
			accum += ray_layer(a, r, rn, seg, s0 + off_x - GHOST_LAG * spin_dir, set_alpha.x * 0.30, set_len.x * 0.94, 0.00, 1.0, c_core, c_edge);
			accum += ray_layer(a, r, rn, seg, s0 + off_y - GHOST_LAG * spin_dir, set_alpha.y * 0.30, set_len.y * 0.94, 0.33, 1.0, c_core, c_edge);
			accum += ray_layer(a, r, rn, seg, s0 + off_z - GHOST_LAG * spin_dir, set_alpha.z * 0.30, set_len.z * 0.94, 0.66, 1.0, c_core, c_edge);
		}

		// 中心核心
		float core_a = max(max(set_alpha.x, set_alpha.y), set_alpha.z);
		float core = 1.0 - smoothstep(core_size * 0.30, core_size * 1.5, r);
		core *= core;
		accum += c_core * core * 1.45 * core_a * (0.90 + 0.10 * sin(TIME * 38.0));

		// 外层柔光（低血狂暴时稍微晕开一点，但别加太多 —— 加太多中心会糊成一坨白，
		//   把球吞掉；「更亮」主要靠 intensity 抬，不靠这里堆）
		float halo = (1.0 - smoothstep(0.0, core_size * (4.5 + pure_mix * 0.8), r)) * (0.22 + pure_mix * 0.05);
		accum += c_glow * halo * core_a;

		// 大面积光雾：用有理式近似 exp(-k*r)，比 exp 便宜
		if (quality >= 2) {
			float mist = 1.0 / (1.0 + r * r * 14.0) * 0.24;
			accum += c_glow * mist * core_a;
		}

		accum *= intensity;

		// 抖色：抹掉大面积柔光在 8bit 输出上的同心色带
		float dither = (hash21(FRAGCOORD.xy + vec2(fract(TIME) * 97.0)) - 0.5) / 200.0;
		COLOR = vec4(max(accum + dither, vec3(0.0)), 1.0);
	}
}
