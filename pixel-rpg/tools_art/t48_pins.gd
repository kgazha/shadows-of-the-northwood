extends SceneTree
## t48 (30.11): съёмка GOLDEN-MINI-PINS — канон _canon/_fnv 1:1 из qa_pg.gd.
const MD := preload("res://scripts/mini_dungeon.gd")
static func _canon(v: Variant) -> String:
	match typeof(v):
		TYPE_DICTIONARY:
			var keys: Array = (v as Dictionary).keys()
			keys.sort()
			var parts: Array = []
			for k in keys:
				parts.append("%s:%s" % [_canon(k), _canon((v as Dictionary)[k])])
			return "{" + ",".join(PackedStringArray(parts)) + "}"
		TYPE_ARRAY:
			var parts2: Array = []
			for e in (v as Array):
				parts2.append(_canon(e))
			return "[" + ",".join(PackedStringArray(parts2)) + "]"
		TYPE_STRING:
			return "\"%s\"" % String(v)
		_:
			return str(v)
static func _fnv(s: String) -> int:
	var h := -3750763034362895579
	for b in s.to_utf8_buffer():
		h ^= int(b)
		h *= 1099511628211
	return h
func _init() -> void:
	for biom in MD.BIOMES:
		var vals: Array = []
		for i in 8:
			vals.append(_fnv(_canon(MD.generate(97531 + i * 7919, String(biom)))))
		print("%s: %s" % [biom, str(vals)])
	quit()
