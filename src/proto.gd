## B 站弹幕 protobuf 最小解析器
## 接口：https://api.bilibili.com/x/v2/dm/web/seg.so?type=1&oid={cid}&segment_index={n}
## 结构（依据 2026-12 实测数据确认）：
##   DmSegMobileReply {
##     repeated DanmakuElem elems = 1;
##   }
##   DanmakuElem {
##     int64  id       = 1;  （不使用）
##     int32  progress = 2;  （出现时间，毫秒）
##     int32  mode     = 3;  （1-3滚动 4底部 5顶部 6逆向滚动 7+高级弹幕）
##     int32  fontsize = 4;  （18/25/36）
##     uint32 color    = 5;  （RGB 整数，16777215=白色）
##     string hash     = 6;  （发送者哈希，不使用）
##     string content  = 7;  （弹幕文本，UTF-8）
##   }

## 解析一个分段，返回弹幕数组 [{t, mode, size, color, text}, ...]（t 单位：秒）
static func parse_seg(data: PackedByteArray) -> Array:
	var elems: Array = []
	for f in _fields(data):
		if f.id == 1 and f.wire == 2:
			var d := _parse_elem(f.data)
			if not d.is_empty():
				elems.append(d)
	return elems

static func _parse_elem(b: PackedByteArray) -> Dictionary:
	var d := {}
	for f in _fields(b):
		match f.id:
			2: d["t"] = f.value / 1000.0
			3: d["mode"] = int(f.value)
			4: d["size"] = int(f.value)
			5: d["color"] = int(f.value)
			7: d["text"] = f.data.get_string_from_utf8()
	if d.has("text") and d.has("mode") and d.has("t") and not str(d["text"]).strip_edges().is_empty():
		return d
	return {}

## 通用 protobuf 字段遍历，返回 [{id, wire, value, data}, ...]
static func _fields(b: PackedByteArray) -> Array:
	var out: Array = []
	var i := 0
	while i < b.size():
		var r := _varint(b, i)
		var key: int = r[0]
		i = r[1]
		var id := key >> 3
		var wire := key & 7
		match wire:
			0: # varint
				r = _varint(b, i)
				out.append({"id": id, "wire": 0, "value": r[0], "data": PackedByteArray()})
				i = r[1]
			2: # length-delimited
				r = _varint(b, i)
				var n: int = r[0]
				i = r[1]
				if n < 0 or i + n > b.size():
					break # 数据不完整，防御性停止
				out.append({"id": id, "wire": 2, "value": 0, "data": b.slice(i, i + n)})
				i += n
			_:
				break # 未知 wire type，防御性停止
	return out

static func _varint(b: PackedByteArray, i: int) -> Array:
	var v := 0
	var shift := 0
	while i < b.size():
		var byte := b[i]
		i += 1
		v |= (byte & 0x7F) << shift
		if (byte & 0x80) == 0:
			break
		shift += 7
	return [v, i]
