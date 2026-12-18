## 字幕合并功能自动测试（临时脚本，放 .temp/）
## 运行：godot --headless --path . --script res://.temp/test_subtitle.gd
extends SceneTree

var fails := 0
var checks := 0

func _init() -> void:
	var MP := preload("res://src/media_probe.gd")
	var SM := preload("res://src/subtitle_merge.gd")
	var DG := preload("res://src/ass_gen.gd")
	var dir := "D:/Creation/MyGame/bilibili-danmu2ass/.temp/mk_sub_test"

	print("== A. MKV 内嵌轨道探测 ==")
	var p: Dictionary = MP.probe(dir + "/test_video.mkv")
	ck(bool(p.get("ok", false)) and str(p.get("container", "")) == "mkv", "mkv probe ok/container")
	var subs: Array = []
	for t in p.get("tracks", []):
		if str(t.get("kind", "")) == "subtitle":
			subs.append(t)
	ck(subs.size() == 2, "检测到 2 条字幕轨（实际 %d）" % subs.size())
	var ass_track: Dictionary = {}
	var srt_track: Dictionary = {}
	for t in subs:
		if str(t.get("format", "")) == "ass":
			ass_track = t
		elif str(t.get("format", "")) == "srt":
			srt_track = t
	ck(str(ass_track.get("codec", "")) == "S_TEXT/ASS" and bool(ass_track.get("extractable", false)), "ASS 轨 codec/extractable")
	ck(str(ass_track.get("lang", "")) == "chi", "ASS 轨语言 chi")
	ck(str(srt_track.get("lang", "")) == "eng" and str(srt_track.get("name", "")) == "English", "SRT 轨 lang/name")

	print("== B. MKV 内嵌 ASS 轨提取 ==")
	var e1: Dictionary = MP.extract(dir + "/test_video.mkv", ass_track)
	ck(bool(e1.get("ok", false)) and str(e1.get("format", "")) == "ass", "ASS 轨提取 ok")
	var at := str(e1.get("ass_text", ""))
	ck(at.contains("[V4+ Styles]") and at.contains("Style: CN,Microsoft YaHei,60"), "CodecPrivate 头完整（样式保留）")
	var dlg_count := 0
	for ln in at.split("\n"):
		if ln.begins_with("Dialogue:"):
			dlg_count += 1
	ck(dlg_count == 3, "ASS 轨 3 条 Dialogue（实际 %d）" % dlg_count)
	ck(at.contains("{\\pos(960,900)\\fs70}"), "特效标签保留")

	print("== C. MKV 内嵌 SRT 轨提取 ==")
	var e2: Dictionary = MP.extract(dir + "/test_video.mkv", srt_track)
	ck(bool(e2.get("ok", false)) and str(e2.get("format", "")) == "srt", "SRT 轨提取 ok")
	var evs: Array = e2.get("events", [])
	ck(evs.size() == 3, "SRT 轨 3 事件（实际 %d）" % evs.size())
	if evs.size() >= 3:
		ck(absf(float(evs[0].start) - 0.0) < 0.3 and absf(float(evs[1].start) - 2.5) < 0.3 and absf(float(evs[2].start) - 5.0) < 0.3,
			"SRT 事件时间轴正确")
		ck(str(evs[1].text).contains("实体"), "SRT 文本内容正确")

	print("== D. MP4 tx3g 探测与提取 ==")
	var p4: Dictionary = MP.probe(dir + "/test_video.mp4")
	var subs4: Array = []
	for t in p4.get("tracks", []):
		if str(t.get("kind", "")) == "subtitle":
			subs4.append(t)
	ck(subs4.size() == 1 and str(subs4[0].get("codec", "")) == "mov_text" and bool(subs4[0].get("extractable", false)), "mp4 tx3g 轨探测")
	var e4: Dictionary = MP.extract(dir + "/test_video.mp4", subs4[0])
	ck(bool(e4.get("ok", false)) and (e4.get("events", []) as Array).size() == 3, "tx3g 提取 3 事件")

	print("== E. 外部 ASS 解析与坐标换算 ==")
	var pa: Dictionary = SM.parse_file(dir + "/sample.ass")
	ck(bool(pa.get("ok", false)) and str(pa.get("format", "")) == "ass", "外部 ass 解析 ok")
	ck(absf(float(pa.get("play_x", 0)) - 1280.0) < 0.01 and absf(float(pa.get("play_y", 0)) - 720.0) < 0.01, "PlayRes 1280x720")
	ck(int(pa.get("wrap", -1)) == 3, "WrapStyle 3")
	ck((pa.get("events", []) as Array).size() == 2, "2 条事件")
	var ps: Dictionary = SM.parse_file(dir + "/sample.srt")
	ck(bool(ps.get("ok", false)) and (ps.get("events", []) as Array).size() == 3, "外部 srt 解析 3 事件")
	var pv: Dictionary = SM.parse_file(dir + "/sample.vtt")
	ck(bool(pv.get("ok", false)) and (pv.get("events", []) as Array).size() == 2, "外部 vtt 解析 2 事件")

	print("== F. 合并：弹幕 + 外部 ASS（坐标换算）==")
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
	ck(m.contains("Style: Default,Arial,60"), "样式字号换算 40→60（实际：%s)" % _line_of(m, "Style: Default"))
	ck(m.contains("{\\pos(960,975)\\fs54}"), "行内标签换算 \\pos(640,650)→(960,975) \\fs36→54")
	ck(m.contains("Dialogue: 0,") and m.contains("Dialogue: 2,"), "字幕 Layer=0 弹幕 Layer=2")
	var dm_lines := 0
	for ln in m.split("\n"):
		if ln.begins_with("Dialogue:") and ln.contains("Danmaku,,"):
			dm_lines += 1
	ck(dm_lines == 2, "弹幕事件 2 条保留（实际 %d）" % dm_lines)

	print("== G. 合并：撞名样式处理 ==")
	var pin: Dictionary = SM.parse_ass_text(at)
	var mg2: Dictionary = SM.merge(gass, pin, {"mode": "original"})
	var m2 := str(mg2.ass)
	ck(m2.contains("Style: Danmaku_sub,"), "字幕撞名样式重命名为 Danmaku_sub")
	ck(m2.contains(",Danmaku_sub,") and m2.contains("{\\move(100,100,1800,100)}"), "撞名样式事件引用同步且标签保留")

	print("== H. 合并：SRT 原样式与自定义样式 ==")
	var ms: Dictionary = SM.merge(gass, ps, {"mode": "original"})
	var msass := str(ms.ass)
	ck(msass.contains("Style: Subtitle,Microsoft YaHei,55,&H00FFFFFF"), "SRT 默认白字黑边样式")
	ck(msass.contains("{\\i1}斜体{\\i0}") or (msass.contains("{\\i1}") and msass.contains("{\\i0}")), "HTML 斜体转 ASS 标签")
	ck(msass.contains("&实体 <测试>") or msass.contains("&amp;") == false, "HTML 实体已转换")
	var mc: Dictionary = SM.merge(gass, ps, {"mode": "custom", "font": "SimHei", "font_size": 66, "color": "#FFFF00"})
	var mcass := str(mc.ass)
	ck(mcass.contains("Style: Subtitle,SimHei,66,&H0000FFFF"), "SRT 自定义黄字黑体 66")

	print("== I. 统计 ==")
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

func _line_of(text: String, prefix: String) -> String:
	for ln in text.split("\n"):
		if ln.begins_with(prefix):
			return ln
	return ""
