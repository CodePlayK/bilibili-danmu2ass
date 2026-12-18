## B 站 API 客户端（挂到场景树使用，请求基于 HTTPRequest）
## 职责：
##   1. HTTP GET（带 UA/Referer/可选 Cookie，支持短链跳转解析）
##   2. 解析视频/番剧信息，得到 cid 与时长
##   3. 按 6 分钟分段拉取 protobuf 弹幕并合并
extends Node

signal progress(msg: String) # api client

const UA := "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
const SEG_SECONDS := 360.0 # 弹幕按 6 分钟分段

const Proto := preload("res://src/proto.gd")

var cookie := ""

# ---------- HTTP ----------

func _headers() -> PackedStringArray:
	var h := PackedStringArray()
	h.append("User-Agent: " + UA)
	h.append("Referer: https://www.bilibili.com/")
	h.append("Origin: https://www.bilibili.com")
	h.append("Accept: application/json, text/plain, */*") # 缺少 Accept/Origin 会被 B 站风控 412 拦截
	if cookie.strip_edges() != "":
		h.append("Cookie: " + cookie.strip_edges())
	return h

## GET 请求；返回 {ok, err?, status?, body?, final_url?}
func http_get(url: String) -> Dictionary:
	var current := url
	var redirects := 0
	while redirects <= 5:
		var req := HTTPRequest.new()
		req.timeout = 20.0
		add_child(req)
		var err := req.request(current, _headers(), HTTPClient.METHOD_GET)
		if err != OK:
			req.queue_free()
			return {"ok": false, "err": "HTTP 请求创建失败（错误码 %d）" % err}
		var result: Array = await req.request_completed
		req.queue_free()
		if result[0] != HTTPRequest.RESULT_SUCCESS:
			return {"ok": false, "err": "网络错误（错误码 %d）" % result[0]}
		var code: int = result[1]
		if code == 301 or code == 302 or code == 303 or code == 307 or code == 308:
			var loc := _header_value(result[2], "location")
			if loc.is_empty():
				return {"ok": false, "err": "重定向响应缺少 Location"}
			if loc.begins_with("/"):
				var scheme_end := current.find("://") + 3
				var base := current.substr(0, current.find("/", scheme_end))
				loc = base + loc
			current = loc
			redirects += 1
			continue
		return {"ok": true, "status": code, "body": result[3], "final_url": current}
	return {"ok": false, "err": "重定向次数过多"}

## GET JSON 接口；返回 {ok, err?} 或 {ok:true, data:Dictionary}
func get_json(url: String) -> Dictionary:
	var r := await http_get(url)
	if not r.ok:
		return r
	var parsed = JSON.parse_string(r.body.get_string_from_utf8())
	if parsed == null or not (parsed is Dictionary):
		return {"ok": false, "err": "接口返回内容不是有效 JSON"}
	return {"ok": true, "data": parsed}

## 解析 b23.tv 短链：跟随跳转后从最终页面提取规范地址
## 返回 {ok, url}，url 为可再解析的完整链接或页面原文
func resolve_short(url: String) -> Dictionary:
	var r := await http_get(url)
	if not r.ok:
		return r
	var text: String = r.body.get_string_from_utf8()
	var final := ""
	var re := RegEx.new()
	if re.compile("rel=\"canonical\" href=\"([^\"]+)\"") == OK:
		var m := re.search(text)
		if m:
			final = m.get_string(1)
	if final.is_empty() and re.compile("property=\"og:url\" content=\"([^\"]+)\"") == OK:
		var m2 := re.search(text)
		if m2:
			final = m2.get_string(1)
	if final.is_empty():
		final = text # 兜底：直接在页面里找 BV/ep/ss
	return {"ok": true, "url": final}

# ---------- 解析目标（视频 / 番剧）----------

## 解析普通视频。bvid 与 aid 二选一；p 为分P序号（从 1 开始）
## 返回 {ok, kind:"video", title, part, page, page_count, cid, duration, ...}
func resolve_video(bvid: String = "", aid: int = 0, p: int = 1) -> Dictionary:
	var url := ""
	if bvid != "":
		url = "https://api.bilibili.com/x/web-interface/view?bvid=" + bvid
	else:
		url = "https://api.bilibili.com/x/web-interface/view?aid=%d" % aid
	var r := await get_json(url)
	if not r.ok:
		return r
	var data: Dictionary = r.data
	if int(data.get("code", -1)) != 0:
		return {"ok": false, "err": "B站接口错误：%s" % str(data.get("message", "未知"))}
	var v: Dictionary = data.get("data", {})
	var pages: Array = v.get("pages", [])
	if pages.is_empty():
		return {"ok": false, "err": "视频缺少分P数据"}
	if p < 1 or p > pages.size():
		return {"ok": false, "err": "该视频只有 %d 个分P，链接里的 p=%d 超出范围" % [pages.size(), p]}
	var page: Dictionary = pages[p - 1]
	var duration := float(page.get("duration", v.get("duration", 0)))
	return {
		"ok": true,
		"kind": "video",
		"bvid": str(v.get("bvid", bvid)),
		"aid": int(v.get("aid", aid)),
		"title": str(v.get("title", "")),
		"part": str(page.get("part", "")),
		"page": p,
		"page_count": pages.size(),
		"cid": int(page.get("cid", 0)),
		"duration": duration,
	}

## 解析番剧。ep/ss 至少给一个；want_ep 用于 ss 链接携带 ep 参数时指定单集
## 返回 {ok, kind:"bangumi", season_title, ep_title, index, ep, ep_count, cid, duration}
func resolve_bangumi(ep: int = 0, ss: int = 0, want_ep: int = 0) -> Dictionary:
	var url := ""
	if ep > 0:
		url = "https://api.bilibili.com/pgc/view/web/season?ep_id=%d" % ep
	elif ss > 0:
		url = "https://api.bilibili.com/pgc/view/web/season?season_id=%d" % ss
	else:
		return {"ok": false, "err": "缺少 ep / ss 参数"}
	var r := await get_json(url)
	if not r.ok:
		return r
	var data: Dictionary = r.data
	if int(data.get("code", -1)) != 0:
		var hint := ""
		if int(data.get("code", 0)) == -404:
			hint = "（可能是付费/限地区内容，或需要登录 Cookie）"
		return {"ok": false, "err": "B站接口错误：%s %s" % [str(data.get("message", "未知")), hint]}
	var season: Dictionary = data.get("result", {})
	if season.is_empty():
		season = data.get("data", {})
	var episodes: Array = season.get("episodes", [])
	if episodes.is_empty():
		return {"ok": false, "err": "该番剧没有可用剧集"}

	var chosen := {}
	if want_ep > 0 or ep > 0:
		var target := want_ep if want_ep > 0 else ep
		for e in episodes:
			if int(e.get("id", 0)) == target:
				chosen = e
				break
		if chosen.is_empty():
			return {"ok": false, "err": "该番剧里没有找到 ep%d" % target}
	else:
		chosen = episodes[0]

	var duration := float(chosen.get("duration", 0))
	if duration > 100000.0:
		duration /= 1000.0 # 部分接口返回毫秒，自动纠正
	return {
		"ok": true,
		"kind": "bangumi",
		"season_title": str(season.get("title", "")),
		"ep_title": str(chosen.get("long_title", "")),
		"index": str(chosen.get("title", "")),
		"ep": int(chosen.get("id", 0)),
		"ep_count": episodes.size(),
		"cid": int(chosen.get("cid", 0)),
		"duration": duration,
	}

# ---------- 弹幕拉取 ----------

## 按分段拉取全部弹幕，返回 {ok, err?} 或 {ok:true, danmaku:Array, seg_count:int}
func fetch_danmaku(cid: int, duration: float) -> Dictionary:
	if cid <= 0:
		return {"ok": false, "err": "cid 无效，无法拉取弹幕"}
	var seg_count := maxi(1, ceili(duration / SEG_SECONDS)) if duration > 0.0 else 1
	var all: Array = []
	var fail_count := 0
	for seg in range(1, seg_count + 1):
		var url := "https://api.bilibili.com/x/v2/dm/web/seg.so?type=1&oid=%d&segment_index=%d" % [cid, seg]
		var r := await http_get(url)
		if not r.ok:
			fail_count += 1
			progress.emit("第 %d/%d 段拉取失败（%s），已跳过" % [seg, seg_count, str(r.get("err", ""))])
			continue # 失败不中断，继续拉后面的分段
		var body: PackedByteArray = r.body
		if body.size() == 0:
			continue # 该段没有弹幕，继续后面的分段
		all.append_array(Proto.parse_seg(body))
		progress.emit("弹幕拉取中…第 %d/%d 段（累计 %d 条）" % [seg, seg_count, all.size()])
	if fail_count == seg_count:
		return {"ok": false, "err": "全部 %d 个分段均拉取失败" % seg_count}
	all.sort_custom(func(a, b): return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	return {"ok": true, "danmaku": all, "seg_count": seg_count}

static func _header_value(headers: PackedStringArray, key: String) -> String:
	for h in headers:
		if h.to_lower().begins_with(key + ":"):
			return h.substr(key.length() + 1).strip_edges()
	return ""
