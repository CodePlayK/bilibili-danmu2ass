## B 站链接解析器（纯静态工具）
## 支持的输入形式：
##   https://www.bilibili.com/video/BVxxxx/?p=2     （普通视频，p 指定分P）
##   https://www.bilibili.com/video/av1234/?p=3     （av 号）
##   https://b23.tv/xxxxx                           （短链，需先 HTTP 解析跳转）
##   https://www.bilibili.com/bangumi/play/ep123456 （番剧单集）
##   https://www.bilibili.com/bangumi/play/ss654321 （番剧整季）
##   纯 BV 号 / av1234 / ep123456 / ss654321        （裸 ID）

const RE_BV := "BV[0-9A-Za-z]{10}"
const RE_AV := "(?i)av(\\d+)"
const RE_EP := "(?i)ep(\\d+)"
const RE_SS := "(?i)ss(\\d+)"
const RE_P := "(?i)[?&]p=(\\d+)"
const RE_URL := "https?://\\S+"

## 返回 {ok, err?, kind, ...}
## kind: "short"（b23.tv 短链，携带 url 待跳转解析）/ "video"（普通视频）/ "bangumi"（番剧）
static func parse(text: String) -> Dictionary:
	var t := text.strip_edges()
	if t.is_empty():
		return _err("请输入 B 站视频链接或 ID")

	if t.contains("b23.tv"):
		var m := _search(t, RE_URL)
		return {"ok": true, "kind": "short", "url": m if m != "" else "https://" + t}

	var bvid := _search(t, RE_BV)
	if bvid != "":
		return {"ok": true, "kind": "video", "bvid": bvid, "p": _get_int(t, RE_P, 1)}

	var av := _search(t, RE_AV)
	if av != "":
		return {"ok": true, "kind": "video", "aid": av.to_int(), "p": _get_int(t, RE_P, 1)}

	var ep := _search(t, RE_EP)
	if ep != "":
		return {"ok": true, "kind": "bangumi", "ep": ep.to_int(), "ss": 0, "ep_param": 0}

	var ss := _search(t, RE_SS)
	if ss != "":
		return {"ok": true, "kind": "bangumi", "ss": ss.to_int(), "ep": 0,
				"ep_param": _get_int(t, RE_EP, 0)}

	return _err("未识别到 BV 号 / av 号 / ep 号 / ss 号")

static func _err(msg: String) -> Dictionary:
	return {"ok": false, "err": msg}

static func _search(text: String, pattern: String) -> String:
	var re := RegEx.new()
	if re.compile(pattern) != OK:
		return ""
	var m := re.search(text)
	return m.get_string() if m != null else ""

static func _get_int(text: String, pattern: String, default: int) -> int:
	var re := RegEx.new()
	if re.compile(pattern) != OK:
		return default
	var m := re.search(text)
	if m == null or m.get_group_count() < 1:
		return default
	return m.get_string(1).to_int()
