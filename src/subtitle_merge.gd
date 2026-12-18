## 字幕解析与合并（ASS / SSA / SRT / VTT → 与弹幕合并为单一 ASS）
##
## parse_file(path) -> {"ok", "err", "format": "ass"|"srt", play_x, play_y, wrap,
##                      style_fmt, style_lines, events, count}
##   ass:  events = [{layer, start, end, style, name, mL, mR, mV, effect, text}]（原始字符串）
##   srt:  events = [{start, end, text}]（秒）
##
## merge(danmaku_ass, sub, cfg) -> {"ass": 合并后的完整 ASS 文本, "stats": {...}}
##   cfg = {"mode": "original"|"custom", "font": String, "font_size": float, "color": "#RRGGBB"}
extends RefCounted

const TARGET_W := 1920.0
const TARGET_H := 1080.0
const DANMAKU_STYLE := "Danmaku"
const SRT_STYLE := "Subtitle"

const STYLE_FORMAT_LINE := "Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding"

# ================= 解析 =================

static func parse_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "err": "字幕文件不存在"}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "err": "无法打开字幕文件"}
	var text := f.get_as_text()
	f.close()
	var ext := path.get_extension().to_lower()
	if ext == "ass" or ext == "ssa":
		return parse_ass_text(text)
	if ext == "srt" or ext == "vtt":
		return {"ok": true, "format": "srt", "events": parse_srt_text(text), "count": 0}
	return {"ok": false, "err": "不支持的字幕格式（支持 .ass / .ssa / .srt / .vtt）"}

static func parse_ass_text(text: String) -> Dictionary:
	var play_x := 384.0 # VSFilter 传统默认
	var play_y := 288.0
	var wrap := -1
	var style_fmt := STYLE_FORMAT_LINE
	var style_lines: Array[String] = []
	var events: Array = []
	var section := ""
	for raw in text.split("\n"):
		var line := raw.trim_suffix("\r")
		var head := line.strip_edges()
		if head.begins_with("[") and head.ends_with("]"):
			section = head
			continue
		if section == "[Script Info]":
			if head.begins_with("PlayResX:"):
				play_x = _to_f(head.get_slice(":", 1))
			elif head.begins_with("PlayResY:"):
				play_y = _to_f(head.get_slice(":", 1))
			elif head.begins_with("WrapStyle:"):
				wrap = int(_to_f(head.get_slice(":", 1)))
		elif section.to_lower().contains("[v4"):
			if head.begins_with("Format:"):
				style_fmt = head.substr(7).strip_edges()
			elif head.begins_with("Style:"):
				style_lines.append(head.substr(6).strip_edges(true, false))
		elif section == "[Events]":
			if head.begins_with("Dialogue:"):
				var body := head.substr(9).strip_edges(true, false)
				var parts := body.split(",", true, 9)
				if parts.size() == 10:
					events.append({
						"layer": int(_to_f(parts[0])),
						"start": parts[1].strip_edges(),
						"end": parts[2].strip_edges(),
						"style": parts[3].strip_edges(),
						"name": parts[4],
						"mL": parts[5].strip_edges(),
						"mR": parts[6].strip_edges(),
						"mV": parts[7].strip_edges(),
						"effect": parts[8],
						"text": parts[9],
					})
	return {
		"ok": true, "format": "ass",
		"play_x": play_x, "play_y": play_y, "wrap": wrap,
		"style_fmt": style_fmt, "style_lines": style_lines,
		"events": events, "count": events.size(),
	}

## SRT / VTT 文本 → 事件列表 [{start, end, text}]（text 保留换行）
static func parse_srt_text(text: String) -> Array:
	var t := text.replace("\r\n", "\n").replace("\r", "\n").trim_prefix("\ufeff")
	var events: Array = []
	for block in t.split("\n\n"):
		var lines := block.split("\n")
		var time_idx := -1
		for i in lines.size():
			if lines[i].contains("-->"):
				time_idx = i
				break
		if time_idx < 0:
			continue
		var times := lines[time_idx].split("-->")
		if times.size() < 2:
			continue
		var start := _cue_t(times[0])
		var end := _cue_t(times[1])
		var text_lines := []
		for i in range(time_idx + 1, lines.size()):
			text_lines.append(lines[i])
		var body := "\n".join(text_lines).strip_edges(false, true)
		if body != "" and end > start:
			events.append({"start": start, "end": end, "text": body})
	return events

# ================= 合并 =================

## 把弹幕 ASS 与字幕合并；弹幕层置于字幕之上（Layer = 字幕最大层 + 1）
static func merge(danmaku_ass: String, sub: Dictionary, cfg: Dictionary) -> Dictionary:
	var out_styles: Array[String] = []
	var out_events: Array[String] = []
	var wrap_style := 0
	var max_layer := -1
	var sx := 1.0
	var sy := 1.0

	if str(sub.get("format", "srt")) == "ass":
		sx = TARGET_W / maxf(1.0, float(sub.get("play_x", 384.0)))
		sy = TARGET_H / maxf(1.0, float(sub.get("play_y", 288.0)))
		wrap_style = int(sub.get("wrap", -1)) if int(sub.get("wrap", -1)) >= 0 else 0
		# 样式重名处理：字幕样式撞名弹幕样式时重命名
		var renamed := {}
		for sline in sub.get("style_lines", []):
			var fields := str(sline).split(",", true)
			var old_name := fields[0].strip_edges() if fields.size() > 0 else ""
			var new_name := old_name
			if old_name == DANMAKU_STYLE:
				new_name = DANMAKU_STYLE + "_sub"
				renamed[old_name] = new_name
			out_styles.append(_scale_style_line(str(sline), str(sub.get("style_fmt", STYLE_FORMAT_LINE)), sx, sy, cfg, new_name))
		for e in sub.get("events", []):
			if renamed.has(str(e.style)):
				e.style = renamed[str(e.style)]
			out_events.append(_sub_dialogue_line(e, sx, sy))
			max_layer = maxi(max_layer, int(e.layer))
	else:
		out_styles.append(_srt_style_line(cfg))
		for e in sub.get("events", []):
			out_events.append(_srt_dialogue_line(e, SRT_STYLE))
			max_layer = maxi(max_layer, 0)

	# 弹幕部分：从生成的文本中拆出样式行与事件行（Layer 已由生成器按 cfg 写好）
	var dm_style := ""
	var dm_events: Array[String] = []
	for ln in danmaku_ass.split("\n"):
		if ln.begins_with("Style: " + DANMAKU_STYLE):
			dm_style = ln
		elif ln.begins_with("Dialogue:"):
			dm_events.append(ln)

	var ass := "[Script Info]\n"
	ass += "; 由 bilibili-danmu2ass 生成 —— B站弹幕 + 字幕合并\n"
	ass += "ScriptType: v4.00+\n"
	ass += "PlayResX: %d\nPlayResY: %d\n" % [int(TARGET_W), int(TARGET_H)]
	ass += "ScaledBorderAndShadow: yes\n"
	ass += "WrapStyle: %d\n\n" % wrap_style
	ass += "[V4+ Styles]\nFormat: " + STYLE_FORMAT_LINE + "\n"
	ass += dm_style + "\n"
	if not out_styles.is_empty():
		for sl in out_styles:
			ass += "Style: " + sl.strip_edges(true, false) + "\n"
	ass += "\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
	if not out_events.is_empty():
		ass += "\n".join(out_events) + "\n"
	ass += "\n".join(dm_events) + "\n"
	return {"ass": ass, "stats": {"sub_events": out_events.size(), "sub_styles": out_styles.size()}}

# ================= ASS 字幕换算 =================

## 样式行：坐标换算到 1920x1080；custom 模式下覆盖字体/字号/颜色
static func _scale_style_line(sline: String, fmt: String, sx: float, sy: float, cfg: Dictionary, new_name: String) -> String:
	var fields := sline.split(",", true)
	var names := fmt.split(",")
	var idx := {}
	for i in names.size():
		idx[names[i].strip_edges()] = i
	var custom: bool = cfg.get("mode", "original") == "custom"
	var need_scale := absf(sx - 1.0) > 0.001 or absf(sy - 1.0) > 0.001
	_ensure(fields, idx.get("Fontname", -1))
	_ensure(fields, idx.get("Fontsize", -1))
	_ensure(fields, idx.get("PrimaryColour", -1))
	_ensure(fields, idx.get("OutlineColour", -1))
	_ensure(fields, idx.get("Outline", -1))
	_ensure(fields, idx.get("MarginL", -1))
	_ensure(fields, idx.get("MarginR", -1))
	_ensure(fields, idx.get("MarginV", -1))
	if custom:
		if idx.has("Fontname"):
			fields[idx["Fontname"]] = str(cfg.get("font", "Microsoft YaHei"))
		if idx.has("Fontsize"):
			fields[idx["Fontsize"]] = str(int(roundf(float(cfg.get("font_size", 55.0)))))
		if idx.has("PrimaryColour"):
			fields[idx["PrimaryColour"]] = _hex_to_ass(str(cfg.get("color", "#FFFFFF")))
		if idx.has("OutlineColour"):
			fields[idx["OutlineColour"]] = "&H00000000"
		if idx.has("Outline"):
			fields[idx["Outline"]] = "2"
	elif need_scale:
		if idx.has("Fontsize"):
			fields[idx["Fontsize"]] = _num(_to_f(fields[idx["Fontsize"]]) * sy)
		if idx.has("MarginL"):
			fields[idx["MarginL"]] = _num(_to_f(fields[idx["MarginL"]]) * sx)
		if idx.has("MarginR"):
			fields[idx["MarginR"]] = _num(_to_f(fields[idx["MarginR"]]) * sx)
		if idx.has("MarginV"):
			fields[idx["MarginV"]] = _num(_to_f(fields[idx["MarginV"]]) * sy)
		if idx.has("Outline"):
			fields[idx["Outline"]] = _num(_to_f(fields[idx["Outline"]]) * sy)
	if new_name != "" and fields.size() > 0:
		fields[0] = new_name
	return ",".join(fields)

## Dialogue 行：边距与行内标签换算
static func _sub_dialogue_line(e: Dictionary, sx: float, sy: float) -> String:
	var text := str(e.get("text", ""))
	var need_scale := absf(sx - 1.0) > 0.001 or absf(sy - 1.0) > 0.001
	if need_scale:
		text = _scale_tags(text, sx, sy)
	var ml := str(e.get("mL", "0"))
	var mr := str(e.get("mR", "0"))
	var mv := str(e.get("mV", "0"))
	if need_scale:
		ml = _num(_to_f(ml) * sx)
		mr = _num(_to_f(mr) * sx)
		mv = _num(_to_f(mv) * sy)
	return "Dialogue: %d,%s,%s,%s,%s,%s,%s,%s,%s,%s" % [
		int(e.get("layer", 0)), str(e.get("start", "0:00:00.00")), str(e.get("end", "0:00:00.00")),
		str(e.get("style", "Default")), str(e.get("name", "")), ml, mr, mv,
		str(e.get("effect", "")), text]

## 行内标签换算：\fs \bord \shad \fsp \pos \move \clip
static func _scale_tags(text: String, sx: float, sy: float) -> String:
	var t := text
	t = _rx_transform(t, "\\\\fs(-?\\d+(?:\\.\\d+)?)", func(m): return "\\fs" + _num(m.get_string(1).to_float() * sy))
	t = _rx_transform(t, "\\\\(bord|shad)(-?\\d+(?:\\.\\d+)?)", func(m): return "\\" + m.get_string(1) + _num(m.get_string(2).to_float() * sy))
	t = _rx_transform(t, "\\\\fsp(-?\\d+(?:\\.\\d+)?)", func(m): return "\\fsp" + _num(m.get_string(1).to_float() * sy))
	t = _rx_transform(t, "\\\\pos\\((-?\\d+(?:\\.\\d+)?),(-?\\d+(?:\\.\\d+)?)\\)",
		func(m): return "\\pos(%s,%s)" % [_num(m.get_string(1).to_float() * sx), _num(m.get_string(2).to_float() * sy)])
	t = _rx_transform(t, "\\\\move\\((-?\\d+(?:\\.\\d+)?),(-?\\d+(?:\\.\\d+)?),(-?\\d+(?:\\.\\d+)?),(-?\\d+(?:\\.\\d+)?)(?:,\\d+(?:\\.\\d+)?(?:,\\d+(?:\\.\\d+)?)?)?\\)",
		func(m): return "\\move(%s,%s,%s,%s)" % [
			_num(m.get_string(1).to_float() * sx), _num(m.get_string(2).to_float() * sy),
			_num(m.get_string(3).to_float() * sx), _num(m.get_string(4).to_float() * sy)])
	t = _rx_transform(t, "\\\\clip\\((-?\\d+(?:\\.\\d+)?),(-?\\d+(?:\\.\\d+)?),(-?\\d+(?:\\.\\d+)?),(-?\\d+(?:\\.\\d+)?)\\)",
		func(m): return "\\clip(%s,%s,%s,%s)" % [
			_num(m.get_string(1).to_float() * sx), _num(m.get_string(2).to_float() * sy),
			_num(m.get_string(3).to_float() * sx), _num(m.get_string(4).to_float() * sy)])
	return t

static func _rx_transform(text: String, pattern: String, cb: Callable) -> String:
	var re := RegEx.new()
	if re.compile(pattern) != OK:
		return text
	var out := ""
	var pos := 0
	for m in re.search_all(text):
		out += text.substr(pos, m.get_start() - pos)
		out += str(cb.call(m))
		pos = m.get_end()
	out += text.substr(pos)
	return out

# ================= SRT → ASS =================

static func _srt_style_line(cfg: Dictionary) -> String:
	var custom: bool = cfg.get("mode", "original") == "custom"
	var font := str(cfg.get("font", "Microsoft YaHei")) if custom else "Microsoft YaHei"
	var size := int(roundf(float(cfg.get("font_size", 55.0)))) if custom else 55
	var color := str(cfg.get("color", "#FFFFFF")) if custom else "#FFFFFF"
	return "%s,%s,%d,%s,&H00FFFFFF,&H00FFFFFF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,0,2,30,30,30,1" % [
		SRT_STYLE, font, size, _hex_to_ass(color)]

static func _srt_dialogue_line(e: Dictionary, style_name: String) -> String:
	return "Dialogue: 0,%s,%s,%s,,0,0,0,,%s" % [
		_fmt_t(float(e.get("start", 0.0))), _fmt_t(float(e.get("end", 0.0))),
		style_name, _srt_text_to_ass(str(e.get("text", "")))]

static func _srt_text_to_ass(text: String) -> String:
	var t := text.replace("\r\n", "\n").replace("\r", "\n")
	t = t.replace("{", "（").replace("}", "）") # 先转义花括号，防止误当 ASS 标签
	t = t.replace("<i>", "{\\i1}").replace("</i>", "{\\i0}")
	t = t.replace("<b>", "{\\b1}").replace("</b>", "{\\b0}")
	t = t.replace("<u>", "{\\u1}").replace("</u>", "{\\u0}")
	var re := RegEx.new()
	if re.compile("<[^>]*>") == OK:
		t = re.sub(t, "", true)
	for pair in [["&amp;", "&"], ["&lt;", "<"], ["&gt;", ">"], ["&nbsp;", " "], ["&quot;", "\""], ["&apos;", "'"]]:
		t = t.replace(pair[0], pair[1])
	return t.replace("\n", "\\N")

# ================= 小工具 =================

static func _ensure(fields: PackedStringArray, i: int) -> void:
	if i >= 0:
		while fields.size() <= i:
			fields.append("0")

static func _num(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	return "%.2f" % v

static func _to_f(s) -> float:
	return float(str(s).strip_edges())

static func _fmt_t(sec: float) -> String:
	if sec < 0.0:
		sec = 0.0
	var total_ms := int(roundf(sec * 1000.0))
	var h := total_ms / 3600000
	var m := (total_ms % 3600000) / 60000
	var s := (total_ms % 60000) / 1000
	var cs := (total_ms % 1000) / 10
	return "%d:%02d:%02d.%02d" % [h, m, s, cs]

## ASS 时间 "h:mm:ss.cs" → 秒
static func _ass_t(s: String) -> float:
	var parts := s.strip_edges().split(":")
	if parts.size() != 3:
		return 0.0
	return float(parts[0]) * 3600.0 + float(parts[1]) * 60.0 + float(parts[2])

## SRT/VTT 时间 "00:01:02,500" / "01:02.500" → 秒
static func _cue_t(s: String) -> float:
	var t := s.strip_edges().replace(",", ".")
	var parts := t.split(":")
	var sec := 0.0
	if parts.size() == 3:
		sec = float(parts[0]) * 3600.0 + float(parts[1]) * 60.0 + float(parts[2])
	elif parts.size() == 2:
		sec = float(parts[0]) * 60.0 + float(parts[1])
	return sec

static func _hex_to_ass(hex: String) -> String:
	var c := Color.from_string(hex, Color.WHITE)
	return "&H00%02X%02X%02X" % [int(roundf(c.b * 255.0)), int(roundf(c.g * 255.0)), int(roundf(c.r * 255.0))]
