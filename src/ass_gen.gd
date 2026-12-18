## 弹幕 → ASS 字幕生成器（danmaku2ass 算法）
## 滚动弹幕用 \move（恒定速度从右向左），顶部/底部用 \pos 固定，
## 通道（行）防重叠策略与 B 站在线播放器一致；高级弹幕（mode>=7）跳过。
##
## 可调参数（cfg 键）：
##   font          弹幕字体（默认 Microsoft YaHei）
##   font_size     1080p 基准字号（默认 40，≈B 站网页端标准字号）
##   opacity       不透明度 0.1~1.0（默认 1.0）
##   speed_mult    滚动速度倍率（默认 1.0 = 与 B 站一致，越大越快）
##   scroll_area   滚动弹幕占屏幕高度比例（默认 0.75）
##   fix_duration  顶部/底部弹幕停留秒数（默认 5.0）
##   show_scroll / show_top / show_bottom  三类弹幕开关
##   layer        弹幕所在 ASS Layer（合并字幕时置于字幕之上，默认 0）
##   q2           true 时给每条弹幕加 \q2 禁止自动换行（合并字幕时保护通道布局）

const PLAY_W := 1920.0
const PLAY_H := 1080.0
const BASE_CROSS_SECONDS := 8.0 # 基准：纯空白屏幕飞完一屏用时（B 站近似值）
const ROW_GAP := 0.4 # 同通道相邻弹幕的最小间距（按基准字号的比例）
const FIX_GAP := 0.4 # 固定弹幕上/下屏后让位的等待间隔（秒）
const MAX_DELAY := 6.0 # 通道占满时的最大排队延迟（秒），模拟 B 站弹幕队列超时

## 输入弹幕数组 [{t, mode, size, color, text}, ...]
## 返回 {ass:String, used:int, dropped_scroll:int, dropped_fix:int, advanced:int, colorful:int}
static func generate(danmaku: Array, cfg: Dictionary) -> Dictionary:
	var font := str(cfg.get("font", "Microsoft YaHei")).strip_edges()
	if font.is_empty():
		font = "Microsoft YaHei"
	var font_size := clampf(float(cfg.get("font_size", 40)), 10.0, 100.0)
	var opacity := clampf(float(cfg.get("opacity", 1.0)), 0.05, 1.0)
	var speed_mult := maxf(0.1, float(cfg.get("speed_mult", 1.0)))
	var scroll_area := clampf(float(cfg.get("scroll_area", 0.75)), 0.1, 1.0)
	var fix_duration := maxf(1.0, float(cfg.get("fix_duration", 5.0)))
	var show_scroll: bool = cfg.get("show_scroll", true)
	var show_top: bool = cfg.get("show_top", true)
	var show_bottom: bool = cfg.get("show_bottom", true)
	var layer := int(cfg.get("layer", 0))
	var add_q2: bool = cfg.get("q2", false)

	var alpha := int(roundf((1.0 - opacity) * 255.0))
	var row_h := font_size * 1.25

	var scroll_rows := maxi(1, int(PLAY_H * scroll_area / row_h))
	var fix_rows := maxi(1, int(PLAY_H * 0.5 / row_h))
	var scroll_ready: Array[float] = []
	var top_ready: Array[float] = []
	var bottom_ready: Array[float] = []
	_fill_neg(scroll_ready, scroll_rows)
	_fill_neg(top_ready, fix_rows)
	_fill_neg(bottom_ready, fix_rows)

	var stats := {"used": 0, "dropped_scroll": 0, "dropped_fix": 0, "advanced": 0, "colorful": 0, "delayed": 0}
	var events: Array[String] = []

	for d in danmaku:
		var mode := int(d.get("mode", 1))
		if mode >= 7:
			stats.advanced += 1
			continue
		var text := _escape(str(d.get("text", "")))
		if text.strip_edges() == "":
			continue
		var t := float(d.get("t", 0.0))
		var color := int(d.get("color", 16777215))
		if color != 16777215:
			stats.colorful += 1
		var fs := font_size * clampf(float(int(d.get("size", 25))) / 25.0, 0.5, 2.0)
		var width := _text_width(text, fs)
		var prefix := _tag_prefix(alpha, fs, color, font_size)
		if add_q2:
			prefix = "\\q2" + prefix

		match mode:
			1, 2, 3:
				# 滚动（2/3 网页端也按滚动处理）
				if not show_scroll:
					continue
				var speed := PLAY_W / BASE_CROSS_SECONDS * speed_mult
				var dur := (PLAY_W + width) / speed
				var start_t := t
				var ch := _find_channel(scroll_ready, t)
				if ch < 0:
					# 通道全忙：排队等最早空闲的通道（B 站同款队列），超时才丢弃
					ch = _earliest_channel(scroll_ready)
					start_t = scroll_ready[ch]
					if start_t - t > MAX_DELAY:
						stats.dropped_scroll += 1
						continue
					stats.delayed += 1
				scroll_ready[ch] = start_t + (width + font_size * ROW_GAP) / speed
				var y := ch * row_h + maxf(0.0, (row_h - fs) * 0.5)
				events.append(_line(start_t, dur, "%s\\an7\\move(%.0f,%.0f,%.0f,%.0f)"
					% [prefix, PLAY_W, y, -width, y], text, layer))
			6:
				# 逆向滚动（从左向右）
				if not show_scroll:
					continue
				var speed2 := PLAY_W / BASE_CROSS_SECONDS * speed_mult
				var dur2 := (PLAY_W + width) / speed2
				var start_t2 := t
				var ch2 := _find_channel(scroll_ready, t)
				if ch2 < 0:
					ch2 = _earliest_channel(scroll_ready)
					start_t2 = scroll_ready[ch2]
					if start_t2 - t > MAX_DELAY:
						stats.dropped_scroll += 1
						continue
					stats.delayed += 1
				scroll_ready[ch2] = start_t2 + (width + font_size * ROW_GAP) / speed2
				var y2 := ch2 * row_h + maxf(0.0, (row_h - fs) * 0.5)
				events.append(_line(start_t2, dur2, "%s\\an7\\move(%.0f,%.0f,%.0f,%.0f)"
					% [prefix, -width, y2, PLAY_W, y2], text, layer))
			5:
				# 顶部固定
				if not show_top:
					continue
				var start_t3 := t
				var ch3 := _find_channel(top_ready, t)
				if ch3 < 0:
					ch3 = _earliest_channel(top_ready)
					start_t3 = top_ready[ch3]
					if start_t3 - t > MAX_DELAY:
						stats.dropped_fix += 1
						continue
					stats.delayed += 1
				top_ready[ch3] = start_t3 + fix_duration + FIX_GAP
				var y3 := ch3 * row_h + maxf(0.0, (row_h - fs) * 0.5)
				events.append(_line(start_t3, fix_duration, "%s\\an8\\pos(%.0f,%.0f)"
					% [prefix, PLAY_W * 0.5, y3], text, layer))
			4:
				# 底部固定
				if not show_bottom:
					continue
				var start_t4 := t
				var ch4 := _find_channel(bottom_ready, t)
				if ch4 < 0:
					ch4 = _earliest_channel(bottom_ready)
					start_t4 = bottom_ready[ch4]
					if start_t4 - t > MAX_DELAY:
						stats.dropped_fix += 1
						continue
					stats.delayed += 1
				bottom_ready[ch4] = start_t4 + fix_duration + FIX_GAP
				var y4 := PLAY_H - ch4 * row_h - row_h * 0.1
				events.append(_line(start_t4, fix_duration, "%s\\an2\\pos(%.0f,%.0f)"
					% [prefix, PLAY_W * 0.5, y4], text, layer))
			_:
				# 未知模式按滚动兜底
				if show_scroll:
					var speed3 := PLAY_W / BASE_CROSS_SECONDS * speed_mult
					var dur3 := (PLAY_W + width) / speed3
					var start_t5 := t
					var ch5 := _find_channel(scroll_ready, t)
					if ch5 < 0:
						ch5 = _earliest_channel(scroll_ready)
						start_t5 = scroll_ready[ch5]
						if start_t5 - t > MAX_DELAY:
							stats.dropped_scroll += 1
							continue
						stats.delayed += 1
					scroll_ready[ch5] = start_t5 + (width + font_size * ROW_GAP) / speed3
					var y5 := ch5 * row_h + maxf(0.0, (row_h - fs) * 0.5)
					events.append(_line(start_t5, dur3, "%s\\an7\\move(%.0f,%.0f,%.0f,%.0f)"
						% [prefix, PLAY_W, y5, -width, y5], text, layer))

	stats.used = events.size()
	var header := _header(font, int(roundf(font_size)))
	return {"ass": header + "\n".join(events) + "\n", "stats": stats, "layer": layer}

# ---------- 内部实现 ----------

static func _header(font: String, font_size: int) -> String:
	return """[Script Info]
; 由 bilibili-danmu2ass 生成 —— B 站弹幕转 PotPlayer 弹幕字幕
ScriptType: v4.00+
PlayResX: 1920
PlayResY: 1080
ScaledBorderAndShadow: yes
WrapStyle: 2

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Danmaku,%s,%d,&H00FFFFFF,&H00FFFFFF,&H96000000,&H00000000,0,0,0,0,100,100,0,0,1,1.2,0,7,0,0,0,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
""" % [font, font_size]

static func _line(start: float, dur: float, tags: String, text: String, layer: int = 0) -> String:
	return "Dialogue: %d,%s,%s,Danmaku,,0,0,0,,{%s}%s" % [
		layer, _ass_time(start), _ass_time(start + dur), tags, text]

## 透明度 + 字号 + 颜色标签（白色弹幕不带颜色标签）
static func _tag_prefix(alpha: int, fs: float, color: int, base_fs: float) -> String:
	var tags := ""
	if alpha > 0:
		tags += "\\alpha&H%02X&" % alpha
	if color != 16777215:
		tags += _ass_color(color)
	var fs_int := int(roundf(fs))
	if absf(fs - base_fs) > 0.5: # 与样式默认字号不同才写 \fs
		tags += "\\fs%d" % fs_int
	return tags

static func _ass_color(c: int) -> String:
	var r := (c >> 16) & 0xFF
	var g := (c >> 8) & 0xFF
	var b := c & 0xFF
	return "\\c&H%02X%02X%02X&" % [b, g, r]

static func _ass_time(sec: float) -> String:
	if sec < 0.0:
		sec = 0.0
	var total_ms := int(roundf(sec * 1000.0))
	var h := total_ms / 3600000
	var m := (total_ms % 3600000) / 60000
	var s := (total_ms % 60000) / 1000
	var cs := (total_ms % 1000) / 10
	return "%d:%02d:%02d.%02d" % [h, m, s, cs]

## 估算文本渲染宽度（中日韩全宽按 1 字号，其余按半宽）
static func _text_width(text: String, fs: float) -> float:
	var w := 0.0
	for chn in text:
		w += fs if chn.unicode_at(0) > 0x2E80 else fs * 0.5
	return w

static func _find_channel(ready: Array[float], t: float) -> int:
	for i in ready.size():
		if t >= ready[i]:
			return i
	return -1 # 全部通道占用中

static func _earliest_channel(ready: Array[float]) -> int:
	var idx := 0
	for i in ready.size():
		if ready[i] < ready[idx]:
			idx = i
	return idx

static func _fill_neg(arr: Array[float], n: int) -> void:
	arr.resize(n)
	for i in n:
		arr[i] = -1.0

static func _escape(text: String) -> String:
	return text.replace("{", "（").replace("}", "）").replace("\r", "").replace("\n", " ")
