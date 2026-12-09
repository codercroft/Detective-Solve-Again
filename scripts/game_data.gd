extends Node
## Autoload singleton "GameData".
## Loads locations.json and every file in data/npcs/ at startup,
## checks them, and collects readable error messages instead of crashing.

const LOCATIONS_PATH := "res://data/locations.json"
const NPC_DIR := "res://data/npcs/"

## Where the murder happened (a location id in locations.json).
const MURDER_LOCATION := "lab"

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
	"dialogue": TYPE_ARRAY,
}

var _locations: Dictionary = {}  # location id -> display name
var _npcs: Dictionary = {}       # npc id -> npc data
var _errors: Array[String] = []


func _ready() -> void:
	reload()


## Re-reads all data files. Called automatically at startup.
func reload() -> void:
	_locations.clear()
	_npcs.clear()
	_errors.clear()
	_load_locations()
	_load_npcs()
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
	if not _locations.has(MURDER_LOCATION):
		_err("locations.json", "Missing the murder-scene location \"%s\"." % MURDER_LOCATION)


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

	for slot in SLOT_IDS:
		if not data["routine"].has(slot):
			p.append("\"routine\" is missing slot \"%s\"." % slot)
		else:
			_check_location(p, data["routine"][slot], "routine \"%s\"" % slot)
	for slot in data["routine"]:
		if not SLOT_IDS.has(slot):
			p.append("\"routine\" has an unknown slot \"%s\" (typo?)." % slot)

	for key in ["true", "lie"]:
		if not data["wednesday_alibi"].has(key):
			p.append("\"wednesday_alibi\" is missing \"%s\"." % key)
		else:
			_check_location(p, data["wednesday_alibi"][key], "wednesday_alibi \"%s\"" % key)
	# Alibi sanity: only culprits were at the murder scene, and a lie must differ from the truth.
	var alibi: Dictionary = data["wednesday_alibi"]
	if alibi.get("true") == MURDER_LOCATION:
		p.append("wednesday_alibi \"true\" can't be \"%s\" (the murder scene - only culprits were there)." % MURDER_LOCATION)
	if alibi.get("lie") == MURDER_LOCATION:
		p.append("wednesday_alibi \"lie\" can't be \"%s\" (that would be the truth for a culprit)." % MURDER_LOCATION)
	if alibi.has("true") and alibi.get("true") == alibi.get("lie"):
		p.append("wednesday_alibi \"true\" and \"lie\" are the same place; the lie must be different.")
	return p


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
