extends RefCounted

## Write a 1.11 SCN from the original metadata and the editor's current layers.
static func write_scn(path: String, origin: String, side: int, data: Dictionary, cells: Dictionary) -> bool:
	if not FileAccess.file_exists(origin):
		return false
	var meta = JSON.parse_string(FileAccess.get_file_as_string(origin))
	if not meta is Dictionary or int(meta.size) > 4000000:
		return false
	var raw := Marshalls.base64_to_raw(meta.body).decompress(int(meta.size), FileAccess.COMPRESSION_DEFLATE)
	var start := int(meta.start)
	var offset := start + side * side * 3 + 132
	if start < 8 or offset + 4 > raw.size() or raw.decode_u32(start - 8) != side:
		return false
	var count := raw.decode_u32(offset)
	if offset + 4 + 23 * count > raw.size():
		return false
	for i in side * side:
		raw[start + 3 * i] = int(data.terrain[i])
		raw[start + 3 * i + 1] = int(data.height[i])
	var pending := cells.duplicate(true)
	var records := PackedByteArray()
	var pos := offset + 4
	for j in count:
		var i := int(raw.decode_float(pos + 4)) * side + int(raw.decode_float(pos))
		var kind := raw.decode_u16(pos + 16)
		if pending.has(i) and pending[i].has(kind):
			pending[i].erase(kind)
			records.append_array(raw.slice(pos, pos + 23))
		pos += 23
	var next_id := raw.decode_u32(0)
	for i in pending:
		for kind in pending[i]:
			var rec := PackedByteArray()
			rec.resize(23)
			rec.encode_float(0, i % side + 0.5)
			rec.encode_float(4, i / side + 0.5)
			rec.encode_u32(12, next_id)
			rec.encode_u16(16, kind)
			rec[18] = 2
			next_id += 1
			records.append_array(rec)
	# Match the same playable lists as the importer. Keep each object's
	# original id, facing and fractional position when moving it by whole tiles.
	var cursor := pos
	var owner := 0
	for slot in 8:
		if owner >= data.players.size():
			break
		if cursor + 4 > raw.size():
			return false
		var amount := raw.decode_u32(cursor)
		cursor += 4
		if cursor + amount * 23 > raw.size():
			return false
		var positions := []
		var playable := false
		for j in amount:
			var x := raw.decode_float(cursor)
			var y := raw.decode_float(cursor + 4)
			if x >= 0 and y >= 0 and x < side and y < side:
				positions.append(cursor)
				if raw.decode_u16(cursor + 16) in [83, 109]:
					playable = true
			cursor += 23
		if not playable:
			continue
		var group: Array = data.players[owner]
		if group.size() != positions.size():
			return false
		for j in group.size():
			var p := int(positions[j])
			if raw.decode_u16(p + 16) != int(group[j][0]):
				return false
			for axis in 2:
				var previous := raw.decode_float(p + axis * 4)
				raw.encode_float(p + axis * 4, int(group[j][axis + 1]) + (previous - floorf(previous)))
		owner += 1
	if owner != data.players.size():
		return false
	raw.encode_u32(0, next_id)
	raw.encode_u32(offset, records.size() / 23)
	var body := raw.slice(0, offset + 4)
	body.append_array(records)
	body.append_array(raw.slice(pos))
	# Classic SCN embeds the raw DEFLATE payload without zlib framing.
	var compressed := body.compress(FileAccess.COMPRESSION_DEFLATE)
	if compressed.size() < 7 or FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return false
	file.store_buffer(Marshalls.base64_to_raw(meta.header))
	file.store_buffer(compressed.slice(2, compressed.size() - 4))
	file.close()
	return true
