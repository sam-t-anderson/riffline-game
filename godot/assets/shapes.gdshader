shader_type canvas_item;
// Puts the points of shapes.gd's two shapes in place, many circles or lines in one go, exactly where the engine would
// put them for its own smooth lines; and colours the parts of pads.gd's one. Everything else that's drawn with it stays
// as it is.
// UV: x = which point along the line, y = 10 + which line of points round a circle, or 21 + which end of a line.
// For a pad: x = which part, y = 31: its colour, 30: see-through, 29: see-through black.
// For a note on the highway: x = 16 times which corner, and how wide a soft edge is, y = 40 + which line of points round it.
// For a long note's tail: y = 50 for its light, 51 for itself. For a keyboard's keys (keys.gd): y = 60 and up, which part.
// COLOR's alpha has what's drawn faded in or out with it already (CanvasItem.modulate).

float narrower(float wide) {  // what the engine makes of a smooth line's width, so that it doesn't look wider with its soft sides
	return wide <= 2.5 ? wide * 0.5 : wide <= 5.0 ? wide * 0.5 + (wide - 2.5) / 2.5 * (wide * 0.5 - 0.625) : wide - 0.625;
}

void vertex() {
	if (UV.y > 59.0) {
		// A key. COLOR: the light's. MODEL_MATRIX's third column: how strong it is.
		vec3 light = COLOR.rgb;
		float faded = COLOR.a;
		float lit = length(MODEL_MATRIX[2].xy) / length(MODEL_MATRIX[0].xy);
		int part = int(UV.y - 59.5);
		if (part == 0) {  // a white one, from its top...
			COLOR = vec4(mix(vec3(252.0, 252.0, 250.0) / 255.0, light, lit * 0.8), 1.0);
		} else if (part == 1) {  // ...to its front
			COLOR = vec4(mix(vec3(214.0, 214.0, 222.0) / 255.0, light, lit * 0.9), 1.0);
		} else if (part == 2) {  // a black one
			COLOR = vec4(mix(vec3(40.0, 38.0, 48.0) / 255.0, light, lit * 0.85), 1.0);
		} else if (part == 3) {
			COLOR = vec4(mix(vec3(10.0, 10.0, 14.0) / 255.0, light, lit * 0.6), 1.0);
		} else if (part == 4) {  // its gloss
			COLOR = vec4(1.0, 1.0, 1.0, 0.12);
		} else if (part == 5) {  // the gap beside a white one
			COLOR = vec4(0.0, 0.0, 0.0, 0.25);
		} else if (part == 6) {  // its front edge
			COLOR = vec4(0.0, 0.0, 0.0, 0.12);
		} else {  // the bright line at the top of one that's about to be played
			COLOR = vec4(light, lit);
			VERTEX = lit > 0.5 ? VERTEX : vec2(0.0);
		}
		COLOR.a *= faded;
		UV = vec2(0.0);
	} else if (UV.y > 49.0) {
		// A tail. VERTEX: which side, and 0 at the near end, 1 at the far one. MODEL_MATRIX's third column: how much of its
		// width is left at the far end (INSTANCE_CUSTOM keeps too few digits for a sharp edge). INSTANCE_CUSTOM: 1 while it's held.
		bool light = UV.y < 50.5;
		bool held = INSTANCE_CUSTOM.x > 0.5;
		vec3 road = vec3(22.0, 18.0, 40.0) / 255.0;
		bool far = VERTEX.y > 0.5;
		if (light) {
			COLOR.a *= far ? 0.02 : held ? 0.22 : 0.1;
		} else {
			COLOR.rgb = mix(road, COLOR.rgb, far ? 0.3 : held ? 0.85 : 0.55);
		}
		VERTEX.x *= (light ? 2.2 : 1.0) * (far ? length(MODEL_MATRIX[2].xy) / length(MODEL_MATRIX[0].xy) : 1.0);
		UV = vec2(0.0);
	} else if (UV.y > 39.0) {
		// A note, matte, with a darker rim and a dark gap round it. COLOR: its colour, and how far it has faded in.
		// MODEL_MATRIX: its width, its height and 1, all as large as they come out on the screen. INSTANCE_CUSTOM: how round its
		// corners are, how wide the rim is.
		int line = int(UV.y - 39.5);
		int corner = int(UV.x / 16.0);
		float soft = UV.x - float(corner) * 16.0;
		bool gap = line < 2;
		vec2 all = vec2(length(MODEL_MATRIX[0].xy), length(MODEL_MATRIX[1].xy)) / length(MODEL_MATRIX[2].xy);
		vec2 size = all + (gap ? 3.0 : 0.0);
		vec2 room = size - soft * 2.0;
		vec2 rim = gap ? vec2(0.0) : min(vec2(INSTANCE_CUSTOM.y), room * 0.5);  // (all rim, when it's that narrow)
		float radius = min(INSTANCE_CUSTOM.x + (gap ? 1.0 : 0.0), min(room.x, room.y) * 0.5);
		vec2 inside = line == 0 || line == 5 ? vec2(soft * 0.5) : line == 1 || line == 6 ? vec2(soft * -0.5)
			: line == 2 ? rim : line == 3 ? rim - soft * 0.5 : rim + soft * 0.5;  // this line, from the box's edge
		vec2 bend = min(vec2(max(radius - min(inside.x, inside.y) + (gap ? 0.0 : soft), 0.0)), size * 0.5 - inside);
		vec2 side = vec2(corner == 1 || corner == 2 ? 0.5 : -0.5, corner > 1 ? 0.5 : -0.5);
		vec2 edge = inside - (gap ? 1.5 : 0.0) + bend;
		vec3 dark = vec3(10.0, 8.0, 20.0) / 255.0;
		vec3 color = gap ? dark : mix(COLOR.rgb, dark, line == 2 || line == 4 ? 0.06 : 0.45);
		COLOR = vec4(color, line == 1 || line == 6 ? 0.0 : COLOR.a * (gap ? 0.9 : 1.0));
		VERTEX = side + (VERTEX * bend - side * 2.0 * edge) / all;
		UV = vec2(0.0);
	} else if (UV.y > 28.0) {
		// A silicone pad, matte, in a dark well, lit in a colour. COLOR: the light's. MODEL_MATRIX's third column: how strong
		// it is. INSTANCE_CUSTOM: its bar's colour; 1 when it's pressed, 2 more with a bar.
		vec3 light = COLOR.rgb;
		float faded = COLOR.a;
		float lit = length(MODEL_MATRIX[2].xy) / length(MODEL_MATRIX[0].xy);
		bool bar = INSTANCE_CUSTOM.w > 1.5;
		bool pressed = INSTANCE_CUSTOM.w - (bar ? 2.0 : 0.0) > 0.5;
		vec3 body = mix(vec3(30.0, 26.0, 46.0) / 255.0, light, lit);
		int part = int(UV.x + 0.5);
		bool shown = true;
		vec4 c = vec4(0.0, 0.0, 0.0, 0.5);  // 0: the well
		if (part == 1) {  // its glow
			c = vec4(light, 0.2 * lit);
			shown = lit > 0.05;
		} else if (part == 2) {  // its darker lower edge
			c = vec4(body * 0.7, 1.0);
		} else if (part == 3) {
			c = vec4(body, 1.0);
		} else if (part == 4) {  // the line round it
			c = vec4(mix(body, vec3(1.0), 0.4), 0.7);
			shown = !pressed;
		} else if (part == 5) {  // the same while it's pressed
			c = vec4(1.0);
			shown = pressed;
		} else if (part == 6) {
			c = vec4(INSTANCE_CUSTOM.rgb, 1.0);
			shown = bar;
		}
		COLOR = UV.y < 29.5 ? vec4(0.0) : vec4(c.rgb, UV.y < 30.5 ? 0.0 : c.a * faded);
		VERTEX = shown ? VERTEX : vec2(0.0);
		UV = vec2(0.0);
	} else if (UV.y > 19.0) {
		// A line. VERTEX: which side of its middle, and 1 for the outside of the soft side.
		float i = UV.x;
		float end = UV.y - 21.0;
		float wide = narrower(abs(INSTANCE_CUSTOM.w));
		float soft = 1.25 * min(wide, 1.0);
		float away = VERTEX.x * (wide * 0.5 + VERTEX.y * soft);
		if (INSTANCE_CUSTOM.w < 0.0) {
			// Straight. INSTANCE_CUSTOM: how long, how strong it is at either end, minus its width.
			VERTEX = vec2(min(i, 1.0) + end * soft / INSTANCE_CUSTOM.x, away);
			COLOR.a *= i < 0.5 ? INSTANCE_CUSTOM.y : INSTANCE_CUSTOM.z;
		} else {
			// Curved round a point. INSTANCE_CUSTOM: the angle to either end (in two parts: it's kept in few digits), how far off, its width.
			float step = (INSTANCE_CUSTOM.x + INSTANCE_CUSTOM.y) / 6.0;
			float at = (i - 6.0) * step;
			float across = i < 0.5 ? at + step * 0.5 : i > 11.5 ? at - step * 0.5 : at;  // the ends are cut square
			float corner = i < 0.5 || i > 11.5 ? 1.0 : 1.0 / cos(step * 0.5);
			VERTEX = vec2(sin(at), cos(at)) + (end * soft * vec2(cos(across), -sin(across))
				- away * corner * vec2(sin(across), cos(across))) / INSTANCE_CUSTOM.z;
		}
		UV = vec2(0.0);
	} else if (UV.y > 9.0) {
		// A circle. INSTANCE_CUSTOM: half its width and height, how wide the line is (0: none; -1: none, but a soft edge),
		// points round (and 1000 when it's filled).
		float line = UV.y - 10.0;
		vec2 r = INSTANCE_CUSTOM.xy;
		float wide = narrower(INSTANCE_CUSTOM.z);
		float n = INSTANCE_CUSTOM.w;
		bool filled = n > 999.5;
		n -= filled ? 1000.0 : 0.0;
		bool edge = INSTANCE_CUSTOM.z < 0.0;
		if (line < 0.5 ? !filled : wide <= 0.0 && !edge) {
			VERTEX = vec2(0.0);
		} else if (edge) {
			float i = UV.x > n - 0.5 ? 0.0 : UV.x;
			VERTEX = vec2(cos(i * TAU / n), sin(i * TAU / n)) * (r + (line > 0.5 && line < 1.5 ? 1.25 : 0.0)) / r;
		} else {
			float i = UV.x > n - 0.5 ? 0.0 : UV.x;
			float turn = TAU / n;
			vec2 at = vec2(cos(i * turn), sin(i * turn));
			if (line > 0.5) {  // out from the middle of the corner, as far as keeps the line's width
				vec2 a = normalize((at - vec2(cos((i - 1.0) * turn), sin((i - 1.0) * turn))) * r);
				vec2 b = normalize((vec2(cos((i + 1.0) * turn), sin((i + 1.0) * turn)) - at) * r);
				vec2 corner = vec2(a.y + b.y, -a.x - b.x) / (1.0 + dot(a, b));
				corner *= min(1.0, 3.0 / length(corner));  // (no spikes)
				float away = wide * 0.5 + (line < 1.5 || line > 3.5 ? 1.25 * min(wide, 1.0) : 0.0);
				at += corner * (line < 2.5 ? away : -away) / r;
			}
			VERTEX = at;
		}
		UV = vec2(0.0);
	}
}
