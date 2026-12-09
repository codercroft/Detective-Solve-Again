extends Node
## Autoload singleton "GameData".
## Loads locations.json and every file in data/npcs/ at startup,
## checks them, and collects readable error messages instead of crashing.

const LOCATIONS_PATH := "res://data/locations.json"
const NPC_DIR := "res://data/npcs/"
const SECRETS_PATH := "res://data/secrets.json"

## Where the murder happened (a location id in locations.json).
const MURDER_LOCATION := "lab"

## The detective's room. Visiting it at night means sleeping. No NPC goes here.
const HOTEL_LOCATION := "hotel"

## The 16 time slots, in order.
const SLOT_IDS: Array[String] = [
	"thu_morning", "thu_noon", "thu_afternoon", "thu_evening", "thu_night",
	"fri_morning", "fri_noon", "fri_afternoon", "fri_evening", "fri_night",
	"sat_morning", "sat_noon", "sat_afternoon", "sat_evening", "sat_night",
	"sun_morning",
]

## Fields every NPC file must have, and the type each must be.
const NPC_REQUIRED := {
	"id": TYPE_STRING,
	"name": TYPE_STRING,
	"home": TYPE_STRING,
	"objects": TYPE_ARRAY,
	"routine": TYPE_DICTIONARY,
	"wednesday_alibi": TYPE_DICTIONARY,
	"cover_ups": TYPE_ARRAY,
	"dialogue": TYPE_DICTIONARY,
}

## Dialogue sections an NPC may have (besides "greetings", which is keyed by time of day).
const DIALOGUE_POOLS := ["idle", "victim", "where", "where_with", "who", "nobody"]
const TIMES_OF_DAY := ["morning", "noon", "afternoon", "evening", "night"]
const LINE_TAGS := ["innocent", "guilty", "both"]
## Placeholders an answer line must contain, or the fact gets lost.
## Sections of "about_evidence" (what an NPC says when asked about evidence).
const EVIDENCE_POOLS := ["object", "moved", "trace", "other", "secret"]
const REQUIRED_PLACEHOLDERS := {"where": ["{location}"], "where_with": ["{location}", "{names}"], "who": ["{names}"]}

var _locations: Dictionary = {}  # location id -> display name
var _location_data: Dictionary = {}  # location id -> {"pos": Vector2 (0-100 %), "color": Color}
var _location_spots: Dictionary = {}  # location id -> Array of {id, name, empty: Array}
var _npcs: Dictionary = {}       # npc id -> npc data
var _npc_files: Dictionary = {}  # npc id -> file name (for error messages)
var _secrets: Array = []         # validated secrets (see data/secrets.json)
var _errors: Array[String] = []


func _ready() -> void:
	reload()


## Re-reads all data files. Called automatically at startup.
func reload() -> void:
	_locations.clear()
	_location_data.clear()
	_location_spots.clear()
	_npcs.clear()
	_npc_files.clear()
	_secrets.clear()
	_errors.clear()
	_load_locations()
	_load_npcs()
	_load_secrets()
	for e in _errors:
		printerr("[GameData] ", e)
	print("[GameData] Loaded %d location(s), %d NPC(s), %d error(s)." % [_locations.size(), _npcs.size(), _errors.size()])


# ---------- Public helpers ----------

func get_npc(id: String) -> Dictionary:
	return _npcs.get(id, {})


func get_all_npcs() -> Array:
	return _npcs.values()


## Location id where this NPC is during the given slot ("" if unknown).
func where_is(npc_id: String, slot_id: String) -> String:
	var npc := get_npc(npc_id)
	if npc.is_empty():
		return ""
	return str(npc["routine"].get(slot_id, ""))


func has_location(id: String) -> bool:
	return _locations.has(id)


func get_location_name(id: String) -> String:
	return _locations.get(id, "(unknown: %s)" % id)


## All valid secrets from secrets.json (each a Dictionary).
func get_secrets() -> Array:
	return _secrets


## Search spots of a location: Array of {id, name, empty (flavour lines)}.
func get_search_spots(id: String) -> Array:
	return _location_spots.get(id, [])


func get_search_spot(location_id: String, spot_id: String) -> Dictionary:
	for spot in get_search_spots(location_id):
		if spot["id"] == spot_id:
			return spot
	return {}


## Map position as percent of the map (x 0-100, y 0-100).
func get_location_pos(id: String) -> Vector2:
	return _location_data.get(id, {}).get("pos", Vector2(50, 50))


func get_location_color(id: String) -> Color:
	return _location_data.get(id, {}).get("color", Color(0.6, 0.6, 0.6))


## Portrait colour from the NPC's "color" field (or a stable colour made from the id).
func get_npc_color(id: String) -> Color:
	var c = get_npc(id).get("color", "")
	if typeof(c) == TYPE_STRING and Color.html_is_valid(c):
		return Color.html(c)
	return Color.from_hsv(float(id.hash() % 360) / 360.0, 0.5, 0.75)


func get_all_location_ids() -> Array:
	return _locations.keys()


func get_errors() -> Array[String]:
	return _errors


# ---------- Loading ----------

func _load_locations() -> void:
	var data = _read_json(LOCATIONS_PATH)
	if data == null:
		return
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("locations")) != TYPE_ARRAY:
		_err("locations.json", "Expected an object with a \"locations\" list.")
		return
	for i in data["locations"].size():
		var loc = data["locations"][i]
		if typeof(loc) != TYPE_DICTIONARY or typeof(loc.get("id")) != TYPE_STRING or typeof(loc.get("name")) != TYPE_STRING:
			_err("locations.json", "Location #%d needs a text \"id\" and a text \"name\"." % (i + 1))
			continue
		if _locations.has(loc["id"]):
			_err("locations.json", "Location id \"%s\" appears more than once." % loc["id"])
			continue
		_locations[loc["id"]] = loc["name"]
		_location_data[loc["id"]] = _read_map_fields(loc)
		_location_spots[loc["id"]] = _read_spots(loc)
	if not _locations.has(MURDER_LOCATION):
		_err("locations.json", "Missing the murder-scene location \"%s\"." % MURDER_LOCATION)
	if not _locations.has(HOTEL_LOCATION):
		_err("locations.json", "Missing the hotel location \"%s\"." % HOTEL_LOCATION)


# Reads x, y (percent of the map) and color for one location; reports problems.
func _read_map_fields(loc: Dictionary) -> Dictionary:
	var pos := Vector2(50, 50)
	var color := Color(0.6, 0.6, 0.6)
	var x = loc.get("x")
	var y = loc.get("y")
	if (typeof(x) == TYPE_FLOAT or typeof(x) == TYPE_INT) and (typeof(y) == TYPE_FLOAT or typeof(y) == TYPE_INT):
		pos = Vector2(float(x), float(y))
	else:
		_err("locations.json", "Location \"%s\" needs numbers \"x\" and \"y\" (0-100, its place on the map)." % loc["id"])
	var c = loc.get("color")
	if typeof(c) == TYPE_STRING and Color.html_is_valid(c):
		color = Color.html(c)
	else:
		_err("locations.json", "Location \"%s\" needs a \"color\" like \"#c0504d\"." % loc["id"])
	return {"pos": pos, "color": color}


# Reads and checks a location's optional "search_spots" list.
func _read_spots(loc: Dictionary) -> Array:
	var spots: Array = []
	var raw = loc.get("search_spots", [])
	if typeof(raw) != TYPE_ARRAY:
		_err("locations.json", "Location \"%s\" \"search_spots\" must be a list." % loc["id"])
		return spots
	var ids := []
	for i in raw.size():
		var spot = raw[i]
		var where := "Location \"%s\" search_spots[%d]" % [loc["id"], i]
		if typeof(spot) != TYPE_DICTIONARY or typeof(spot.get("id")) != TYPE_STRING or typeof(spot.get("name")) != TYPE_STRING:
			_err("locations.json", "%s needs a text \"id\" and \"name\"." % where)
			continue
		if ids.has(spot["id"]):
			_err("locations.json", "%s: id \"%s\" is used twice." % [where, spot["id"]])
			continue
		var empty: Array = []
		if typeof(spot.get("empty")) == TYPE_ARRAY:
			for line in spot["empty"]:
				empty.append(str(line))
		if empty.is_empty():
			_err("locations.json", "%s needs \"empty\": a list of flavour lines for when nothing is found." % where)
			empty.append("Nothing here.")
		ids.append(spot["id"])
		spots.append({"id": spot["id"], "name": spot["name"], "empty": empty})
	return spots


func _load_npcs() -> void:
	var files := DirAccess.get_files_at(NPC_DIR)
	if files.is_empty():
		_err("data/npcs/", "No NPC files found (or the folder is missing).")
		return
	var sorted := Array(files)
	sorted.sort()
	for file_name in sorted:
		if not file_name.ends_with(".json"):
			continue
		var data = _read_json(NPC_DIR + file_name)
		if data == null:
			continue
		var problems := _validate_npc(data)
		for p in problems:
			_err(file_name, p)
		if problems.size() > 0:
			continue  # skip NPCs with problems
		if _npcs.has(data["id"]):
			_err(file_name, "NPC id \"%s\" is already used by another file." % data["id"])
			continue
		_npcs[data["id"]] = data
		_npc_files[data["id"]] = file_name
	_validate_cross_references()


## Returns a list of human-readable problems (empty = file is fine).
func _validate_npc(data) -> Array[String]:
	var p: Array[String] = []
	if typeof(data) != TYPE_DICTIONARY:
		p.append("The file must contain a single JSON object { ... }.")
		return p

	for field in NPC_REQUIRED:
		if not data.has(field):
			p.append("Missing required field \"%s\"." % field)
		elif typeof(data[field]) != NPC_REQUIRED[field]:
			p.append("Field \"%s\" has the wrong kind of value (expected %s)." % [field, _type_word(NPC_REQUIRED[field])])
	if p.size() > 0:
		return p  # can't check deeper if the basics are wrong

	_check_location(p, data["home"], "\"home\"")
	if data["home"] == HOTEL_LOCATION:
		p.append("\"home\" can't be the hotel (it's the detective's room).")
	if data.has("color") and not (typeof(data["color"]) == TYPE_STRING and Color.html_is_valid(data["color"])):
		p.append("\"color\" must be a colour like \"#d9534f\".")

	if data["objects"].is_empty():
		p.append("\"objects\" is empty; each NPC needs at least 1 object.")
	for i in data["objects"].size():
		var o = data["objects"][i]
		var label := "objects[%d]" % i
		if typeof(o) != TYPE_DICTIONARY:
			p.append("%s must be an object with id, name, home." % label)
			continue
		for f in ["id", "name", "home"]:
			if typeof(o.get(f)) != TYPE_STRING:
				p.append("%s is missing text field \"%s\"." % [label, f])
		if typeof(o.get("home")) == TYPE_STRING:
			_check_location(p, o["home"], label + " \"home\"")
		if o.has("details"):
			_validate_details(o["details"], label, p)

	for slot in SLOT_IDS:
		if not data["routine"].has(slot):
			p.append("\"routine\" is missing slot \"%s\"." % slot)
		else:
			_check_location(p, data["routine"][slot], "routine \"%s\"" % slot)
			if data["routine"][slot] == HOTEL_LOCATION:
				p.append("routine \"%s\" can't be the hotel (NPCs never go there)." % slot)
	for slot in data["routine"]:
		if not SLOT_IDS.has(slot):
			p.append("\"routine\" has an unknown slot \"%s\" (typo?)." % slot)

	for key in ["true", "lie"]:
		if not data["wednesday_alibi"].has(key):
			p.append("\"wednesday_alibi\" is missing \"%s\"." % key)
		else:
			_check_location(p, data["wednesday_alibi"][key], "wednesday_alibi \"%s\"" % key)
	_validate_dialogue(data["dialogue"], p)
	_validate_evidence_fields(data, p)
	# Alibi sanity: only culprits were at the murder scene, and a lie must differ from the truth.
	var alibi: Dictionary = data["wednesday_alibi"]
	if alibi.get("true") == MURDER_LOCATION:
		p.append("wednesday_alibi \"true\" can't be \"%s\" (the murder scene - only culprits were there)." % MURDER_LOCATION)
	if alibi.get("lie") == MURDER_LOCATION:
		p.append("wednesday_alibi \"lie\" can't be \"%s\" (that would be the truth for a culprit)." % MURDER_LOCATION)
	if alibi.has("true") and alibi.get("true") == alibi.get("lie"):
		p.append("wednesday_alibi \"true\" and \"lie\" are the same place; the lie must be different.")
	return p


# Checks scene_traces, cover_ups and about_evidence of one NPC.
func _validate_evidence_fields(data: Dictionary, p: Array[String]) -> void:
	if data.has("scene_traces"):
		if typeof(data["scene_traces"]) != TYPE_ARRAY:
			p.append("\"scene_traces\" must be a list.")
		else:
			for i in data["scene_traces"].size():
				var t = data["scene_traces"][i]
				var where := "scene_traces[%d]" % i
				if typeof(t) != TYPE_DICTIONARY:
					p.append("%s must be an object with id, text, fits." % where)
					continue
				for f in ["id", "text"]:
					if typeof(t.get(f)) != TYPE_STRING:
						p.append("%s is missing text field \"%s\"." % [where, f])
				if typeof(t.get("fits")) != TYPE_ARRAY or t["fits"].is_empty():
					p.append("%s needs \"fits\": a list of NPC ids this trace could point to." % where)
				if t.has("spot"):
					_check_spot(t["spot"], MURDER_LOCATION, where, p)
				if t.has("details"):
					_validate_details(t["details"], where, p)

	for i in data["cover_ups"].size():
		var c = data["cover_ups"][i]
		var where := "cover_ups[%d]" % i
		if typeof(c) != TYPE_DICTIONARY:
			p.append("%s must be an object." % where)
			continue
		_validate_event(c, where, p)

	if data.has("about_evidence"):
		var section = data["about_evidence"]
		if typeof(section) != TYPE_DICTIONARY:
			p.append("\"about_evidence\" must be an object.")
			return
		for key in section:
			if EVIDENCE_POOLS.has(key):
				_validate_lines(section[key], "about_evidence \"%s\"" % key, [], p)
			else:
				p.append("about_evidence has an unknown section \"%s\" (use object, moved, trace, other, secret)." % key)


# Checks an event written like a cover-up (also used for a secret's "suspicious" part).
func _validate_event(c: Dictionary, where: String, p: Array[String]) -> void:
	if not SLOT_IDS.has(c.get("slot")):
		p.append("%s needs a valid \"slot\" (e.g. \"fri_night\")." % where)
	_check_location(p, c.get("location"), where + " \"location\"")
	for f in ["seen", "trace"]:
		if typeof(c.get(f)) != TYPE_STRING:
			p.append("%s is missing text field \"%s\"." % [where, f])
	if not (typeof(c.get("trace_lasts")) in [TYPE_INT, TYPE_FLOAT]) or float(c.get("trace_lasts", 0)) < 1.0:
		p.append("%s needs \"trace_lasts\" (a number of slots, 1 or more)." % where)
	if c.has("moves_object"):
		var m = c["moves_object"]
		if typeof(m) != TYPE_DICTIONARY or typeof(m.get("object")) != TYPE_STRING:
			p.append("%s \"moves_object\" needs {\"object\": id, \"to\": location}." % where)
		else:
			_check_location(p, m.get("to"), where + " moves_object \"to\"")
	if c.has("spot"):
		_check_spot(c["spot"], str(c.get("location", "")), where, p)
	if c.has("details"):
		_validate_details(c["details"], where, p)


# A "spot" must be one of the location's search_spots.
func _check_spot(spot, location_id: String, where: String, p: Array[String]) -> void:
	for candidate in get_search_spots(location_id):
		if candidate["id"] == spot:
			return
	p.append("%s \"spot\" \"%s\" is not a search spot of location \"%s\"." % [where, spot, location_id])


# Details (shown when the item is examined): [{ "id", "text", "fits" (optional) }].
func _validate_details(details, where: String, p: Array[String]) -> void:
	if typeof(details) != TYPE_ARRAY:
		p.append("%s \"details\" must be a list." % where)
		return
	var ids := []
	for i in details.size():
		var d = details[i]
		var label := "%s details[%d]" % [where, i]
		if typeof(d) != TYPE_DICTIONARY or typeof(d.get("id")) != TYPE_STRING or typeof(d.get("text")) != TYPE_STRING:
			p.append("%s needs a text \"id\" and \"text\"." % label)
			continue
		if ids.has(d["id"]):
			p.append("%s: id \"%s\" is used twice." % [label, d["id"]])
		ids.append(d["id"])
		if d.has("fits") and typeof(d["fits"]) != TYPE_ARRAY:
			p.append("%s \"fits\" must be a list of NPC ids." % label)


# Checks that touch several NPCs (run after every file is loaded).
func _validate_cross_references() -> void:
	var object_owner := {}
	for id in _npcs:
		for obj in _npcs[id]["objects"]:
			if typeof(obj) == TYPE_DICTIONARY and typeof(obj.get("id")) == TYPE_STRING:
				if object_owner.has(obj["id"]):
					_err(_npc_files[id], "Object id \"%s\" is also used by \"%s\"; object ids must be unique." % [obj["id"], object_owner[obj["id"]]])
				else:
					object_owner[obj["id"]] = id
	for id in _npcs:
		var npc: Dictionary = _npcs[id]
		var fits_lists: Array = []
		for t in npc.get("scene_traces", []):
			fits_lists.append(["scene_traces", t.get("fits", [])])
		for c in npc["cover_ups"]:
			fits_lists.append(["cover_ups", c.get("fits", [])])
			var m = c.get("moves_object")
			if typeof(m) == TYPE_DICTIONARY and not object_owner.has(m.get("object")):
				_err(_npc_files[id], "cover_ups moves_object uses unknown object \"%s\"." % m.get("object"))
		for entry in fits_lists:
			for npc_id in entry[1]:
				if not _npcs.has(npc_id):
					_err(_npc_files[id], "%s \"fits\" lists unknown NPC \"%s\"." % [entry[0], npc_id])
		# A detail that narrows things down must include the owner (it can't point at the wrong person).
		var with_details: Array = []
		for obj in npc["objects"]:
			with_details.append(["object \"%s\"" % obj.get("id"), obj.get("details", [])])
		for t in npc.get("scene_traces", []):
			with_details.append(["scene_trace \"%s\"" % t.get("id"), t.get("details", [])])
		for c in npc["cover_ups"]:
			with_details.append(["a cover-up at %s" % c.get("slot"), c.get("details", [])])
		for entry in with_details:
			_check_detail_fits(entry[1], id, entry[0], _npc_files[id])


# Detail "fits" must name known NPCs and include the owner.
func _check_detail_fits(details, owner: String, label: String, file_name: String) -> void:
	if typeof(details) != TYPE_ARRAY:
		return
	for d in details:
		if typeof(d) != TYPE_DICTIONARY or not d.has("fits") or typeof(d["fits"]) != TYPE_ARRAY:
			continue
		for npc_id in d["fits"]:
			if not _npcs.has(npc_id):
				_err(file_name, "%s detail \"%s\" lists unknown NPC \"%s\"." % [label, d.get("id"), npc_id])
		if not d["fits"].has(owner):
			_err(file_name, "%s detail \"%s\" must include \"%s\" in its fits." % [label, d.get("id"), owner])


# Checks the "dialogue" section: known sections, lines with text + tag, placeholders.
func _validate_dialogue(dialogue: Dictionary, p: Array[String]) -> void:
	for key in dialogue:
		if key == "greetings":
			if typeof(dialogue[key]) != TYPE_DICTIONARY:
				p.append("dialogue \"greetings\" must be an object keyed by time of day.")
				continue
			for time in dialogue[key]:
				if not TIMES_OF_DAY.has(time):
					p.append("dialogue greetings has unknown time of day \"%s\" (use morning, noon, afternoon, evening, night)." % time)
				else:
					_validate_lines(dialogue[key][time], "dialogue greetings \"%s\"" % time, [], p)
		elif DIALOGUE_POOLS.has(key):
			_validate_lines(dialogue[key], "dialogue \"%s\"" % key, REQUIRED_PLACEHOLDERS.get(key, []), p)
		else:
			p.append("dialogue has an unknown section \"%s\" (typo?)." % key)


func _validate_lines(lines, label: String, placeholders: Array, p: Array[String]) -> void:
	if typeof(lines) != TYPE_ARRAY:
		p.append("%s must be a list of lines." % label)
		return
	for i in lines.size():
		var line = lines[i]
		var where := "%s, line %d" % [label, i + 1]
		if typeof(line) != TYPE_DICTIONARY or typeof(line.get("text")) != TYPE_STRING:
			p.append("%s needs a \"text\"." % where)
			continue
		if not LINE_TAGS.has(line.get("tag")):
			p.append("%s needs \"tag\": \"innocent\", \"guilty\" or \"both\"." % where)
		for token in placeholders:
			if not str(line["text"]).contains(token):
				p.append("%s must include %s." % [where, token])


func _check_location(problems: Array[String], value, where: String) -> void:
	if typeof(value) != TYPE_STRING:
		problems.append("%s must be a location id (text)." % where)
	elif not _locations.has(value):
		problems.append("%s uses unknown location \"%s\" (not in locations.json)." % [where, value])


# ---------- Utilities ----------

## Returns parsed JSON, or null (after recording an error) if it can't be read.
func _read_json(path: String):
	var short := path.get_file()
	if not FileAccess.file_exists(path):
		_err(short, "File not found at %s." % path)
		return null
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	var result := json.parse(text)
	if result != OK:
		_err(short, "Not valid JSON - line %d: %s" % [json.get_error_line(), json.get_error_message()])
		return null
	return json.data


func _err(file_name: String, message: String) -> void:
	_errors.append("%s: %s" % [file_name, message])


func _type_word(t: int) -> String:
	match t:
		TYPE_STRING: return "text"
		TYPE_ARRAY: return "a list [ ]"
		TYPE_DICTIONARY: return "an object { }"
	return "another type"


# ---------- Secrets (red herrings) ----------

func _load_secrets() -> void:
	var data = _read_json(SECRETS_PATH)
	if data == null:
		return
	if typeof(data) != TYPE_DICTIONARY or typeof(data.get("secrets")) != TYPE_ARRAY:
		_err("secrets.json", "Expected an object with a \"secrets\" list.")
		return
	var seen_ids := {}
	for i in data["secrets"].size():
		var secret = data["secrets"][i]
		var label := "Secret #%d" % (i + 1)
		if typeof(secret) == TYPE_DICTIONARY and typeof(secret.get("id")) == TYPE_STRING:
			label = "Secret \"%s\"" % secret["id"]
		var problems := _validate_secret(secret)
		for problem in problems:
			_err("secrets.json", "%s: %s" % [label, problem])
		if problems.size() > 0:
			continue
		if seen_ids.has(secret["id"]):
			_err("secrets.json", "%s: id is used more than once." % label)
			continue
		seen_ids[secret["id"]] = true
		_secrets.append(secret)
	# Every NPC needs at least one, or they can never be a red herring.
	for npc_id in _npcs:
		var has_one := false
		for secret in _secrets:
			if secret["holder"] == npc_id:
				has_one = true
		if not has_one:
			_err("secrets.json", "NPC \"%s\" has no secret, so they can never be a red herring." % npc_id)


func _validate_secret(secret) -> Array[String]:
	var p: Array[String] = []
	if typeof(secret) != TYPE_DICTIONARY:
		p.append("must be an object { ... }.")
		return p
	for f in ["id", "holder", "title"]:
		if typeof(secret.get(f)) != TYPE_STRING:
			p.append("missing text field \"%s\"." % f)
	if typeof(secret.get("holder")) == TYPE_STRING and not _npcs.has(secret["holder"]):
		p.append("\"holder\" \"%s\" is not a loaded NPC." % secret["holder"])
	var slots_used: Array = []  # a holder can't be in two places in one slot

	if typeof(secret.get("overrides")) != TYPE_ARRAY:
		p.append("\"overrides\" must be a list of { \"slot\", \"location\" }.")
	else:
		for i in secret["overrides"].size():
			var o = secret["overrides"][i]
			var where := "overrides[%d]" % i
			if typeof(o) != TYPE_DICTIONARY or not SLOT_IDS.has(o.get("slot")):
				p.append("%s needs a valid \"slot\"." % where)
				continue
			_check_location(p, o.get("location"), where + " \"location\"")
			slots_used.append(o["slot"])

	if typeof(secret.get("suspicious")) != TYPE_DICTIONARY:
		p.append("missing \"suspicious\" (an event written like a cover-up).")
	else:
		var event: Dictionary = secret["suspicious"]
		_validate_event(event, "suspicious", p)
		slots_used.append(event.get("slot"))
		var move = event.get("moves_object")
		if typeof(move) == TYPE_DICTIONARY and not _object_ids().has(move.get("object")):
			p.append("suspicious moves_object uses unknown object \"%s\"." % move.get("object"))
		_check_fits(event.get("fits", []), "suspicious", p)
		if typeof(event.get("details")) == TYPE_ARRAY:
			for d in event["details"]:
				if typeof(d) == TYPE_DICTIONARY and d.has("fits"):
					_check_fits(d["fits"], "suspicious detail \"%s\"" % d.get("id"), p)

	if typeof(secret.get("reveal")) != TYPE_DICTIONARY:
		p.append("missing \"reveal\" (where watching shows the innocent explanation).")
	else:
		var reveal: Dictionary = secret["reveal"]
		if not SLOT_IDS.has(reveal.get("slot")):
			p.append("reveal needs a valid \"slot\".")
		elif SLOT_IDS.find(reveal["slot"]) >= SLOT_IDS.find("sun_morning"):
			p.append("reveal slot \"%s\" is too late; it must happen before Sunday morning." % reveal["slot"])
		_check_location(p, reveal.get("location"), "reveal \"location\"")
		for f in ["seen", "explanation"]:
			if typeof(reveal.get(f)) != TYPE_STRING:
				p.append("reveal is missing text field \"%s\"." % f)
		slots_used.append(reveal.get("slot"))

	for slot in slots_used:
		if slots_used.count(slot) > 1:
			p.append("slot \"%s\" is used twice (overrides, suspicious and reveal need different slots)." % slot)
			break

	if secret.has("scene_trace"):
		var t = secret["scene_trace"]
		if typeof(t) != TYPE_DICTIONARY or typeof(t.get("id")) != TYPE_STRING or typeof(t.get("text")) != TYPE_STRING:
			p.append("scene_trace needs { \"id\", \"text\", \"fits\" }.")
		else:
			_check_fits(t.get("fits", []), "scene_trace", p)
			if t.has("spot"):
				_check_spot(t["spot"], MURDER_LOCATION, "scene_trace", p)
			if t.has("details"):
				_validate_details(t["details"], "scene_trace", p)
	return p


func _check_fits(fits, label: String, p: Array[String]) -> void:
	if typeof(fits) != TYPE_ARRAY:
		p.append("%s \"fits\" must be a list of NPC ids." % label)
		return
	for id in fits:
		if not _npcs.has(id):
			p.append("%s \"fits\" lists unknown NPC \"%s\"." % [label, id])


func _object_ids() -> Array:
	var ids: Array = []
	for npc in _npcs.values():
		for obj in npc["objects"]:
			if typeof(obj) == TYPE_DICTIONARY:
				ids.append(obj.get("id"))
	return ids
