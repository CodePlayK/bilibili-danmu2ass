## 字幕合并功能自动测试（外部字幕文件合并；内嵌轨道已改为 PotPlayer 次字幕方案）
## 运行：godot --headless --path . --script res://tests/test_subtitle.gd
extends SceneTree

var fails := 0
var checks := 0

func _init() -> void:
	var SM := preload("res://src/subtitle_merge.gd")
	var DG := preload("res://src/ass_gen.gd")
	var dir := "D:/Creation/MyGame/bilibili-danmu2ass/.temp/mk_sub_test"

	print("== A. 外部字幕解析 ==")
	var pa: Dictionary = SM.parse_file(dir + "/sample.ass")
	ck(bool(pa.get("ok", false)) and str(pa.get("format", "")) == "ass", "外部 ass 解析 ok")
	ck(absf(float(pa.get("play_x", 0)) - 1280.0) < 0.01 and absf(float(pa.get("play_y", 0)) - 720.0) < 0.01, "PlayRes 1280x720")
	ck(int(pa.get("wrap", -1)) == 3, "WrapStyle 3")
	ck((pa.get("events", []) as Array).size() == 2, "2 条事件")
	var ps: Dictionary = SM.parse_file(dir + "/sample.srt")
	ck(bool(ps.get("ok", false)) and (ps.get("events", []) as Array).size() == 3, "外部 srt 解析 3 事件")
	var pv: Dictionary = SM.parse_file(dir + "/sample.vtt")
	ck(bool(pv.get("ok", false)) and (pv.get("events", []) as Array).size() == 2, "外部 vtt 解析 2 事件")
	var bad: Dictionary = SM.parse_file(dir + "/不存在.ass")
	ck(not bool(bad.get("ok", false)), "不存在文件返回失败")

	print("== B. 合并：弹幕 + 外部 ASS（坐标换算 1280x720 → 1920x1080）==")
	var danmaku := [
		{"t": 1.0, "mode": 1, "size": 25, "color": 16777215, "text": "测试弹幕甲"},
		{"t": 2.0, "mode": 5, "size": 25, "color": 16711680, "text": "顶部弹幕乙"},
	]
	var gen: Dictionary = DG.generate(danmaku, {"layer": 2, "q2": true})
	var gass := str(gen.ass)
	ck(gass.contains("Dialogue: 2,") and gass.contains("{\\q2"), "弹幕 Layer=2 且带 \\q2")
	var mg: Dictionary = SM.merge(gass, pa, {"mode": "original"})
	var m := str(mg.ass)
	ck(m.contains("PlayResX: 1920"), "合并后 PlayRes 1920")
	ck(m.contains("WrapStyle: 3"), "字幕 WrapStyle 保留")
	ck(m.contains("Style: Default,Arial,60"), "样式字号换算 40→60")
	ck(m.contains("{\\pos(960,975)\\fs54}"), "行内标签换算 \\pos(640,650)→(960,975) \\fs36→54")
	ck(m.contains("Dialogue: 0,") and m.contains("Dialogue: 2,"), "字幕 Layer=0 弹幕 Layer=2")
	var dm_lines := 0
	for ln in m.split("\n"):
		if ln.begins_with("Dialogue:") and ln.contains("Danmaku,,"):
			dm_lines += 1
	ck(dm_lines == 2, "弹幕事件 2 条保留（实际 %d）" % dm_lines)

	print("== C. 合并：撞名样式处理 ==")
	var same_name := "[Script Info]\nPlayResX: 1920\nPlayResY: 1080\n\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\nStyle: Danmaku,SimHei,40,&H0000FFFF,&H000000FF,&H00000000,&H00000000,-1,0,0,0,100,100,0,0,1,2,0,8,0,0,0,1\n\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 1,0:00:01.00,0:00:03.00,Danmaku,,0,0,0,,{\\move(100,100,1800,100)}撞名样式行\n"
	var pin: Dictionary = SM.parse_ass_text(same_name)
	var mg2: Dictionary = SM.merge(gass, pin, {"mode": "original"})
	var m2 := str(mg2.ass)
	ck(m2.contains("Style: Danmaku_sub,"), "字幕撞名样式重命名为 Danmaku_sub")
	ck(m2.contains(",Danmaku_sub,") and m2.contains("{\\move(100,100,1800,100)}"), "撞名样式事件引用同步且标签保留")

	print("== D. 合并：SRT 原样式与自定义样式 ==")
	var ms: Dictionary = SM.merge(gass, ps, {"mode": "original"})
	var msass := str(ms.ass)
	ck(msass.contains("Style: Subtitle,Microsoft YaHei,55,&H00FFFFFF"), "SRT 默认白字黑边样式")
	ck(msass.contains("{\\i1}斜体{\\i0}") or (msass.contains("{\\i1}") and msass.contains("{\\i0}")), "HTML 斜体转 ASS 标签")
	ck(not msass.contains("&amp;"), "HTML 实体已转换")
	var mc: Dictionary = SM.merge(gass, ps, {"mode": "custom", "font": "SimHei", "font_size": 66, "color": "#FFFF00"})
	var mcass := str(mc.ass)
	ck(mcass.contains("Style: Subtitle,SimHei,66,&H0000FFFF"), "SRT 自定义黄字黑体 66")
	var mvas: Dictionary = SM.merge(gass, pv, {"mode": "original"})
	# 弹幕 2 条 + 字幕 2 条 = 4 条 Dialogue
	ck((str(mvas.ass).split("Dialogue:", false).size() - 1) == 4, "VTT 合并后共 4 条 Dialogue（弹幕2+字幕2）")

	print("== E. 自定义样式覆盖 ASS ==")
	var mcc: Dictionary = SM.merge(gass, pa, {"mode": "custom", "font": "SimHei", "font_size": 66, "color": "#87CEEB"})
	var mccass := str(mcc.ass)
	ck(mccass.contains("Style: Default,SimHei,66,&H00EBCE87"), "ASS 自定义覆盖字体/字号/颜色")

	print("== F. 统计 ==")
	var st: Dictionary = mg.get("stats", {})
	ck(int(st.get("sub_events", 0)) == 2 and int(st.get("sub_styles", 0)) == 1, "merge 统计正确")

	print("RESULT: PASS %d / %d, FAIL %d" % [checks - fails, checks, fails])
	quit(1 if fails > 0 else 0)

func ck(cond: bool, name: String) -> void:
	checks += 1
	if cond:
		print("  PASS ", name)
	else:
		fails += 1
		print("  FAIL ", name)
