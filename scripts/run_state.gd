class_name RunState
extends RefCounted
## One playthrough ("run"). Holds who the culprits are, what time it is,
## which questions were asked, the evidence found, and the notebook notes.
## ALL game rules live here; the UI scripts just call these functions.

## The questions the player can ask (id -> button text).
const QUESTION_IDS: Array[String] = ["where", "who", "victim"]
const QUESTIONS := {
	"where": "Where were you Wednesday night?",
	"who": "Who did you see Wednesday night?",
	"victim": "What did you think of the victim?",
}
const DAY_NAMES := {"wed": "Wednesday", "thu": "Thursday", "fri": "Friday", "sat": "Saturday", "sun": "Sunday"}

## Searches the player gets per visit to a location.
const MAX_SEARCHES := 2
## Chance that a culprit is ALSO dealt a secret (an extra red herring on them).
const CULPRIT_SECRET_CHANCE := 0.3
const STATUSES: Array[String] = ["unknown", "suspicious", "cleared"]

## Traces at the crime scene are there from the start and fade after this slot.
const SCENE_TRACE_UNTIL := "fri_night"

var culprits: Array[String] = []  # NPC ids of the real culprits (1 or 2)
var slot_index := 0               # position in GameData.SLOT_IDS (0 = Thu morning)
var chosen_location := ""         # where the player went this slot ("" = not yet)
var asked := {}                   # "npc_id|question_id" (or "npc_id|ev:key") -> true
var over := false                 # true once the run has ended
var won := false
var end_reason := ""

## The notebook. Each note is a Dictionary:
##   day (e.g. "thu"), slot (e.g. "thu_morning"), location (location id or ""),
##   npcs (Array of NPC ids the note is about), text,
##   strength ("strong" = witnessed, "weak" = a trace, "" = neither),
##   secret (id of the red-herring secret it comes from, or "").
var notes: Array[Dictionary] = []

## Everything the player has logged (objects, traces, witnessed events). Each is a
## Dictionary: key, kind ("object"/"trace"/"event"), name, display_name, item,
## owner, fits (NPC ids it could point to), location, slot, strong, out_of_place,
## secret (id of the red-herring secret it comes from, or "").
var evidence: Array[Dictionary] = []

## Suspect board: NPC id -> "unknown" / "suspicious" / "cleared" (set by the player;
## the game never decides this for them).
var statuses := {}

## Searching: searches left this visit, and the flavour/result line of the last one.
var searches_left := 0
var last_search_text := ""

## Events the player just witnessed on arrival (the location view shows them).
var witnessed: Array[String] = []

var _searched_spots: Array[String] = []   # spots searched during this visit
var _slept_at_hotel := false      # chose "sleep at the hotel" this night slot
var _evidence_keys := {}          # key -> true, for evidence already logged
var _objects: Dictionary = {}     # object id -> {"owner", "name", "home"}
var _lab_traces: Array[Dictionary] = []  # this run's crime-scene traces
var _events: Array[Dictionary] = []      # this run's events: culprit cover-ups AND secrets' suspicious events
var _dealt: Array[Dictionary] = []       # the secrets dealt to innocent NPCs this run

## secret id -> explanation text, once the player has seen that secret's reveal.
## Notes and evidence from a revealed secret are shown as "explained".
var explanations: Dictionary = {}


func _init() -> void:
	_pick_culprits()
	_index_objects()
	_plan_evidence()
	_deal_secrets()
	var scene: String = GameData.get_location_name(GameData.MURDER_LOCATION).to_lower()
	_add_note("The lab director was murdered at the %s on Wednesday night. You have until Sunday noon to name the culprit(s)." % scene,
			[], GameData.MURDER_LOCATION, "wed_night")


# ---------- Time ----------

func current_slot_id() -> String:
	if slot_index >= GameData.SLOT_IDS.size():
		return ""
	return GameData.SLOT_IDS[slot_index]


## e.g. "Thu morning" (used on notes).
func slot_short(slot_id: String = "") -> String:
	var id := slot_id if slot_id != "" else current_slot_id()
	var parts := id.split("_")
	if parts.size() < 2:
		return id
	return "%s %s" % [parts[0].capitalize(), parts[1]]


## e.g. "Friday morning".
func slot_long() -> String:
	var parts := current_slot_id().split("_")
	if parts.size() < 2:
		return ""
	return "%s %s" % [DAY_NAMES.get(parts[0], parts[0]), parts[1]]


## e.g. "Thursday" ("" once the run is over).
func day_name() -> String:
	var parts := current_slot_id().split("_")
	return str(DAY_NAMES.get(parts[0], parts[0])) if parts.size() >= 2 else ""


## e.g. "Morning" ("" once the run is over).
func part_name() -> String:
	var parts := current_slot_id().split("_")
	return parts[1].capitalize() if parts.size() >= 2 else ""


func is_night_slot() -> bool:
	return current_slot_id().ends_with("_night")


# ---------- Player actions ----------

## True if picking this location right now means "sleep at the hotel".
func is_sleep_choice(location_id: String) -> bool:
	return not over and chosen_location == "" and is_night_slot() and location_id == GameData.HOTEL_LOCATION


## Player picks a location for this slot. Notes who is there, and logs any
## cover-up the player happens to witness.
func go_to(location_id: String) -> void:
	if over or chosen_location != "":
		return
	chosen_location = location_id
	witnessed.clear()
	_reset_search()
	var present := npcs_at(location_id)
	var names: Array[String] = []
	for id in present:
		names.append(npc_name(id))
	var text := "Nobody here." if present.is_empty() else _join_names(names) + " present."
	_add_note(text, present, location_id)
	for e in _events:
		if e["slot_index"] == slot_index and e["location"] == location_id:
			_witness(e)
	for secret in _dealt:
		var reveal: Dictionary = secret["reveal"]
		if reveal["slot_index"] == slot_index and reveal["location"] == location_id:
			_reveal(secret)


## Player asks an NPC a question. Returns the answer ("" if not allowed).
func ask(npc_id: String, question_id: String) -> String:
	if over or chosen_location == "" or has_asked(npc_id, question_id):
		return ""
	if not npcs_at(chosen_location).has(npc_id):
		return ""
	asked[npc_id + "|" + question_id] = true
	var mentions: Array[String] = []  # other NPCs named in the answer
	var answer: String
	match question_id:
		"where":
			answer = _answer_where(npc_id, mentions)
		"who":
			answer = _answer_who(npc_id, mentions)
		_:
			answer = _say(npc_id, "victim", "I have nothing to say about the director.")
	var involved: Array[String] = [npc_id]
	for id in mentions:
		if not involved.has(id):
			involved.append(id)
	_add_note("%s: '%s'" % [npc_name(npc_id), answer], involved, chosen_location)
	return answer


## Night slot only: sleep at the hotel. The slot ends and you wake at the next
## morning slot as normal. Returns the wake-up message.
func sleep_at_hotel() -> String:
	if not is_sleep_choice(GameData.HOTEL_LOCATION):
		return ""
	chosen_location = GameData.HOTEL_LOCATION
	_slept_at_hotel = true
	_add_note("You sleep at the hotel.", [], GameData.HOTEL_LOCATION)
	return end_slot()


## Ends the slot and moves the clock. Returns a message if the night changed things.
func end_slot() -> String:
	if over:
		return ""
	var was_night := is_night_slot()
	var at_hotel := _slept_at_hotel
	var message := ""
	slot_index += 1
	chosen_location = ""
	witnessed.clear()
	_reset_search()
	_slept_at_hotel = false
	if was_night and slot_index < GameData.SLOT_IDS.size():
		if at_hotel:
			message = "You wake at the hotel. %s." % slot_long()
		else:
			# Out all night: you sleep through the next morning slot.
			message = "You slept in and missed %s." % slot_long()
			_add_note(message, [], "")
			slot_index += 1
	if slot_index >= GameData.SLOT_IDS.size():
		_finish(false, "Sunday noon passed and you never made an accusation.")
	return message


## Player accuses 1 or 2 NPCs. Wins only on an exact match. Returns true if won.
func accuse(ids: Array) -> bool:
	if over or ids.is_empty() or ids.size() > 2:
		return false
	var names: Array[String] = []
	var accused: Array[String] = []
	var correct := ids.size() == culprits.size()
	for id in ids:
		names.append(npc_name(id))
		accused.append(id)
		if not culprits.has(id):
			correct = false
	_add_note("You accused %s." % _join_names(names), accused, chosen_location)
	if correct:
		_finish(true, "You named exactly the right culprit(s).")
	else:
		_finish(false, "You accused the wrong person (or the wrong number of people).")
	return correct


func has_asked(npc_id: String, question_id: String) -> bool:
	return asked.has(npc_id + "|" + question_id)


# ---------- Evidence: what is here, logging it, asking about it ----------

## Objects and traces the player can see at the current location right now.
## Each item: key, kind ("object"/"trace"), name, owner, fits, location,
## out_of_place, known (already in the notebook).
func items_here() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	var loc := chosen_location
	if over or loc == "":
		return items
	# Objects (wherever they are right now).
	for oid in _objects:
		if object_location(oid) == loc:
			var obj: Dictionary = _objects[oid]
			var out := str(obj["home"]) != loc
			var owner := str(obj["owner"])
			var spot := _mover_spot(oid) if out else ""
			if spot != "" and not _searched_spots.has(spot):
				continue  # hidden in a search spot
			items.append(_make_item("obj:%s@%s" % [oid, loc], "object", str(obj["name"]), owner, [owner], loc, out,
					_mover_secret(oid) if out else "", spot, obj["details"]))
	# Crime-scene traces: there from the start, gone after SCENE_TRACE_UNTIL.
	if loc == GameData.MURDER_LOCATION and slot_index <= GameData.SLOT_IDS.find(SCENE_TRACE_UNTIL):
		for t in _lab_traces:
			var spot := str(t.get("spot", ""))
			if spot != "" and not _searched_spots.has(spot):
				continue
			items.append(_make_item("trace:%s:%s" % [t["npc"], t["id"]], "trace", str(t["text"]), str(t["npc"]), t["fits"], loc, false,
					str(t.get("secret", "")), spot, t.get("details", [])))
	# Traces left behind by a cover-up, for a few slots after it happened.
	for c in _events:
		if c["location"] == loc and slot_index > c["slot_index"] and slot_index <= c["slot_index"] + c["lasts"]:
			var spot := str(c["spot"])
			if spot != "" and not _searched_spots.has(spot):
				continue
			items.append(_make_item(str(c["key"]) + ":trace", "trace", str(c["trace"]), str(c["npc"]), c["fits"], loc, false,
					str(c["secret"]), spot, c["details"]))
	return items


## Where an object is right now (its home, unless a cover-up has moved it).
func object_location(object_id: String) -> String:
	if not _objects.has(object_id):
		return ""
	var loc := str(_objects[object_id]["home"])
	for c in _events:
		var moves: Dictionary = c["moves"]
		if not moves.is_empty() and moves["object"] == object_id and slot_index >= c["slot_index"]:
			loc = str(moves["to"])
	return loc


## Player clicks an object / trace to write it down. Returns true if newly logged.
func log_item(key: String) -> bool:
	if over or chosen_location == "" or _evidence_keys.has(key):
		return false
	for item in items_here():
		if item["key"] != key:
			continue
		var place := _the_place(chosen_location)
		var text: String
		var strength := ""
		var display := str(item["name"])
		var about: Array = item["fits"]
		if item["kind"] == "object":
			if item["out_of_place"]:
				var home := _the_place(str(_objects[_object_id_of(key)]["home"]))
				text = "Out of place: %s, found in %s. It belongs at %s." % [item["name"], place, home]
				display = "%s (found in %s)" % [item["name"], place]
			else:
				text = "Noted: %s (%s)." % [item["name"], place]
		else:
			text = "Trace at %s: %s." % [place, str(item["name"]).to_lower()]
			strength = "weak"
		_add_evidence(item, display, str(item["name"]).to_lower(), false)
		_add_note(text, about, chosen_location, "", strength, str(item["secret"]))
		return true
	return false


## Player searches one of the location's spots. Uses one of the searches for this
## visit. Items hidden there appear (click them to write them down); an empty spot
## gives a flavour line and logs nothing. Returns that line ("" if not allowed).
func search_spot(spot_id: String) -> String:
	if over or chosen_location == "" or searches_left <= 0 or _searched_spots.has(spot_id):
		return ""
	var spot := GameData.get_search_spot(chosen_location, spot_id)
	if spot.is_empty():
		return ""
	searches_left -= 1
	_searched_spots.append(spot_id)
	var found := false
	for item in items_here():
		if item["spot"] == spot_id:
			found = true
	if found:
		last_search_text = "You search %s and find something!" % spot["name"]
	else:
		var lines: Array = spot["empty"]
		last_search_text = "%s: %s" % [str(spot["name"]).capitalize(), str(lines.pick_random())]
	return last_search_text


func has_searched(spot_id: String) -> bool:
	return _searched_spots.has(spot_id)


## Examine something already in the notebook (free, any time). The first time,
## each of its details is written down, narrows what it could point to, and
## becomes its own "Ask about..." choice. Returns what to show ({} if not examinable).
func examine(key: String) -> Dictionary:
	var ev := _find_evidence(key)
	if ev.is_empty() or (ev["kind"] != "object" and ev["kind"] != "trace"):
		return {}
	for d in ev["details"]:
		if not ev["details_seen"].has(str(d["id"])):
			_reveal_detail(ev, d)
	return examine_data(key)


## What the Examine panel shows: name, kind, owner colour source, details seen so far.
func examine_data(key: String) -> Dictionary:
	var ev := _find_evidence(key)
	if ev.is_empty():
		return {}
	var texts: Array[String] = []
	for d in ev["details"]:
		if ev["details_seen"].has(str(d["id"])):
			texts.append(str(d["text"]))
	return {"key": key, "name": str(ev["display_name"]), "kind": str(ev["kind"]), "owner": str(ev["owner"]), "details": texts}


## True if the notebook entry can be examined.
func can_examine(ev: Dictionary) -> bool:
	return ev["kind"] == "object" or ev["kind"] == "trace"


# ---------- Suspect board ----------

func get_status(npc_id: String) -> String:
	return str(statuses.get(npc_id, "unknown"))


func set_status(npc_id: String, status: String) -> void:
	if STATUSES.has(status):
		statuses[npc_id] = status


## NPCs not marked Cleared by the player.
func suspects_remaining() -> int:
	var count := 0
	for npc in GameData.get_all_npcs():
		if get_status(npc["id"]) != "cleared":
			count += 1
	return count


## Titles of this NPC's secrets the player has uncovered (saw the reveal of).
func uncovered_secrets(npc_id: String) -> Array[String]:
	var titles: Array[String] = []
	for secret in _dealt:
		if secret["holder"] == npc_id and explanations.has(secret["id"]):
			titles.append(str(secret["title"]))
	return titles


## Evidence the player could ask this NPC about (not asked yet).
func evidence_options(npc_id: String) -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	for ev in evidence:
		if not asked.has(npc_id + "|ev:" + str(ev["key"])):
			options.append(ev)
	return options


## Player asks an NPC about a piece of evidence. Returns the answer ("" if not allowed).
func ask_about(npc_id: String, evidence_key: String) -> String:
	if over or chosen_location == "" or not npcs_at(chosen_location).has(npc_id):
		return ""
	var ask_key := npc_id + "|ev:" + evidence_key
	if asked.has(ask_key):
		return ""
	var ev := _find_evidence(evidence_key)
	if ev.is_empty():
		return ""
	asked[ask_key] = true
	var owner := str(ev["owner"])
	var fits: Array = ev["fits"]
	var fills := {"{item}": str(ev["item"])}
	var pool := "other"
	if ev["kind"] == "object" and owner == npc_id:
		# Their own object. If it's out of place they must explain it.
		pool = "moved" if ev["out_of_place"] else "object"
	elif ev["kind"] != "object" and (owner == npc_id or fits.has(npc_id)):
		pool = "trace"  # something that could point to them
	var secret_id := str(ev["secret"])
	if secret_id != "" and _holds_secret(npc_id, secret_id):
		pool = "secret"  # it's THEIR secret: nervous and evasive
	if pool == "other":
		fills["{owner}"] = _first_name(_pointed_at(npc_id, ev))
	var fallbacks := {
		"object": "Yes, that's mine.", "moved": "I must have left it there.",
		"trace": "I've never seen that before.", "other": "Looks like {owner}'s to me.",
		"secret": "I'd rather not talk about that.",
	}
	var answer := _say(npc_id, pool, str(fallbacks[pool]), fills, "about_evidence")
	var involved: Array[String] = [npc_id]
	for id in fits:
		if not involved.has(id):
			involved.append(id)
	_add_note("%s (about %s): '%s'" % [npc_name(npc_id), ev["name"], answer], involved, chosen_location, "", "", secret_id)
	return answer


# ---------- Looking things up ----------

## Where an NPC is during a slot (default: now). A culprit carrying out their
## cover-up is at the cover-up location instead of their usual routine.
func npc_location(npc_id: String, slot_id: String = "") -> String:
	var slot := slot_id if slot_id != "" else current_slot_id()
	var idx := GameData.SLOT_IDS.find(slot)
	for c in _events:
		if c["npc"] == npc_id and c["slot_index"] == idx:
			return str(c["location"])
	# A secret's reveal and "unusual place" slots (red herrings).
	for secret in _dealt:
		if secret["holder"] != npc_id:
			continue
		var reveal: Dictionary = secret["reveal"]
		if reveal["slot_index"] == idx:
			return str(reveal["location"])
		for o in secret["overrides"]:
			if o["slot_index"] == idx:
				return str(o["location"])
	return GameData.where_is(npc_id, slot)


## NPC ids who are at this location during the current slot.
func npcs_at(location_id: String) -> Array[String]:
	var result: Array[String] = []
	if current_slot_id() == "":
		return result
	for npc in GameData.get_all_npcs():
		if npc_location(npc["id"]) == location_id:
			result.append(npc["id"])
	return result


func npc_name(npc_id: String) -> String:
	return str(GameData.get_npc(npc_id).get("name", npc_id))


func is_culprit(npc_id: String) -> bool:
	return culprits.has(npc_id)


func culprit_names() -> PackedStringArray:
	var names := PackedStringArray()
	for id in culprits:
		names.append(npc_name(id))
	return names


## The reason a secret is harmless, once its reveal has been seen ("" until then).
func explanation_for(secret_id: String) -> String:
	return str(explanations.get(secret_id, ""))


## Testing aid (F1): culprits, lab traces, cover-ups and each innocent's secret.
func debug_summary() -> String:
	var text := "Culprits: " + ", ".join(culprit_names())
	for t in _lab_traces:
		text += "\nLab trace%s: \"%s\" fits %s" % [" (secret)" if t.get("secret", "") != "" else "", t["text"], _csv(t["fits"])]
	for c in _events:
		if c["secret"] == "":
			text += "\nCover-up: %s at %s, %s (trace lasts %d)" % [npc_name(c["npc"]), c["location"], GameData.SLOT_IDS[c["slot_index"]], c["lasts"]]
	for secret in _dealt:
		var sus: Dictionary = secret["suspicious"]
		var rev: Dictionary = secret["reveal"]
		text += "\nSecret%s: %s - %s (shady: %s at %s; reveal: %s at %s)" % [" (on a culprit)" if is_culprit(secret["holder"]) else "", npc_name(secret["holder"]), secret["title"],
				GameData.SLOT_IDS[sus["slot_index"]], sus["location"], GameData.SLOT_IDS[rev["slot_index"]], rev["location"]]
	return text


# ---------- Private: evidence ----------

# Remember every object in the NPC files (id -> owner, name, home).
func _index_objects() -> void:
	for npc in GameData.get_all_npcs():
		for obj in npc["objects"]:
			_objects[str(obj["id"])] = {
				"owner": npc["id"], "name": str(obj["name"]), "home": str(obj["home"]),
				"details": obj.get("details", []),
			}


# At the start of a run: each culprit leaves one trace at the lab, and one of
# their cover-ups is chosen to happen.
func _plan_evidence() -> void:
	for npc_id in culprits:
		var npc := GameData.get_npc(npc_id)
		var traces = npc.get("scene_traces", [])
		if typeof(traces) == TYPE_ARRAY and not traces.is_empty():
			var t: Dictionary = traces.pick_random()
			_lab_traces.append({
				"npc": npc_id, "id": str(t.get("id", "trace")), "text": str(t.get("text", "")),
				"fits": _fits_of(npc_id, t.get("fits", [])), "secret": "",
				"spot": str(t.get("spot", "")), "details": t.get("details", []),
			})
		var options = npc.get("cover_ups", [])
		if typeof(options) != TYPE_ARRAY or options.is_empty():
			continue
		var index: int = randi() % options.size()
		var event := _make_event(npc_id, "cover:%s:%d" % [npc_id, index], options[index], "")
		if event["slot_index"] >= 0:
			_events.append(event)


# Turns a cover-up (or a secret's "suspicious" part) from the JSON into a run event.
func _make_event(npc_id: String, key: String, c: Dictionary, secret_id: String) -> Dictionary:
	var moves = c.get("moves_object", {})
	return {
		"npc": npc_id, "key": key, "slot_index": GameData.SLOT_IDS.find(str(c.get("slot", ""))),
		"location": str(c.get("location", "")), "seen": str(c.get("seen", "")),
		"trace": str(c.get("trace", "")), "lasts": int(c.get("trace_lasts", 1)),
		"fits": _fits_of(npc_id, c.get("fits", [])),
		"moves": moves if typeof(moves) == TYPE_DICTIONARY else {},
		"secret": secret_id, "spot": str(c.get("spot", "")), "details": c.get("details", []),
	}


# Each innocent NPC gets one random secret from their own pool. A culprit gets one
# too with a 30% chance. Fairness: re-deal if a secret's shady event or reveal lands
# on the same slot AND place as a culprit's cover-up, or if a culprit's own secret
# would use a slot their cover-up already uses.
func _deal_secrets() -> void:
	var by_holder := {}
	for secret in GameData.get_secrets():
		var holder := str(secret["holder"])
		if not by_holder.has(holder):
			by_holder[holder] = []
		by_holder[holder].append(secret)
	var chosen: Array = []
	for attempt in 40:
		chosen = []
		for npc in GameData.get_all_npcs():
			var id: String = npc["id"]
			if by_holder.has(id) and (not is_culprit(id) or randf() < CULPRIT_SECRET_CHANCE):
				chosen.append(by_holder[id].pick_random())
		if _secrets_clash_free(chosen):
			break
	for secret in chosen:
		_apply_secret(secret)


func _secrets_clash_free(chosen: Array) -> bool:
	for secret in chosen:
		for part in [secret["suspicious"], secret["reveal"]]:
			var slot := GameData.SLOT_IDS.find(str(part["slot"]))
			for e in _events:
				if e["secret"] == "" and e["slot_index"] == slot and e["location"] == part["location"]:
					return false
		# A holder can't be in two places in one slot.
		var slots: Array = [secret["suspicious"]["slot"], secret["reveal"]["slot"]]
		for o in secret["overrides"]:
			slots.append(o["slot"])
		for e in _events:
			if e["secret"] == "" and e["npc"] == secret["holder"] and slots.has(GameData.SLOT_IDS[e["slot_index"]]):
				return false
	return true


# Turns a chosen secret into this run's events, presence overrides and lab trace.
func _apply_secret(secret: Dictionary) -> void:
	var holder := str(secret["holder"])
	var id := str(secret["id"])
	var event := _make_event(holder, "secret:" + id, secret["suspicious"], id)
	_events.append(event)
	var overrides: Array = []
	for o in secret["overrides"]:
		overrides.append({"slot_index": GameData.SLOT_IDS.find(str(o["slot"])), "location": str(o["location"])})
	var reveal: Dictionary = secret["reveal"]
	_dealt.append({
		"id": id, "holder": holder, "title": str(secret["title"]), "overrides": overrides,
		"suspicious": {"slot_index": event["slot_index"], "location": event["location"]},
		"reveal": {
			"slot_index": GameData.SLOT_IDS.find(str(reveal["slot"])), "location": str(reveal["location"]),
			"seen": str(reveal["seen"]), "explanation": str(reveal["explanation"]),
		},
	})
	var t = secret.get("scene_trace")
	if typeof(t) == TYPE_DICTIONARY:
		_lab_traces.append({
			"npc": holder, "id": str(t["id"]), "text": str(t["text"]),
			"fits": _fits_of(holder, t.get("fits", [])), "secret": id,
			"spot": str(t.get("spot", "")), "details": t.get("details", []),
		})


func _holds_secret(npc_id: String, secret_id: String) -> bool:
	for secret in _dealt:
		if secret["holder"] == npc_id and secret["id"] == secret_id:
			return true
	return false


func _reset_search() -> void:
	searches_left = MAX_SEARCHES
	_searched_spots.clear()
	last_search_text = ""


# The search spot an out-of-place object is hidden in (only if it was moved within
# the event's own location and that event names a spot). "" = in plain sight.
func _mover_spot(object_id: String) -> String:
	var result := ""
	for c in _events:
		var moves: Dictionary = c["moves"]
		if not moves.is_empty() and moves["object"] == object_id and slot_index >= c["slot_index"]:
			result = str(c["spot"]) if moves["to"] == c["location"] else ""
	return result


# Writes down one detail of an examined item: a note, a narrowed "could point to"
# list, and a new askable evidence entry of its own.
func _reveal_detail(ev: Dictionary, d: Dictionary) -> void:
	ev["details_seen"].append(str(d["id"]))
	var narrowed: Array[String] = []
	var detail_fits = d.get("fits")
	if typeof(detail_fits) == TYPE_ARRAY:
		for id in ev["fits"]:
			if detail_fits.has(id):
				narrowed.append(id)
		if narrowed.is_empty():
			narrowed = _fits_of(str(ev["owner"]), detail_fits)
		ev["fits"] = _ids(narrowed)
	else:
		narrowed = _ids(ev["fits"])
	var key := "detail:%s:%s" % [ev["key"], d["id"]]
	_evidence_keys[key] = true
	evidence.append({
		"key": key, "kind": "detail", "name": str(d["text"]), "display_name": "Detail: " + str(d["text"]),
		"item": str(d["text"]).to_lower(), "owner": ev["owner"], "fits": narrowed, "location": ev["location"],
		"slot": current_slot_id(), "strong": false, "out_of_place": false,
		"secret": ev["secret"], "details": [], "details_seen": [], "parent": ev["key"],
	})
	_add_note("Examined %s: %s" % [str(ev["name"]).to_lower(), d["text"]], narrowed, str(ev["location"]), "", "", str(ev["secret"]))


# The secret (if any) responsible for an object being out of place right now.
func _mover_secret(object_id: String) -> String:
	var result := ""
	for c in _events:
		var moves: Dictionary = c["moves"]
		if not moves.is_empty() and moves["object"] == object_id and slot_index >= c["slot_index"]:
			result = str(c["secret"])
	return result


# NPC ids a trace could point to: always the owner, plus any other known NPCs listed.
func _fits_of(owner: String, raw) -> Array[String]:
	var ids: Array[String] = [owner]
	if typeof(raw) == TYPE_ARRAY:
		for id in raw:
			if not ids.has(str(id)) and not GameData.get_npc(str(id)).is_empty():
				ids.append(str(id))
	return ids


func _make_item(key: String, kind: String, item_name: String, owner: String, fits: Array, location: String, out_of_place: bool, secret: String = "", spot: String = "", details: Array = []) -> Dictionary:
	return {
		"key": key, "kind": kind, "name": item_name, "owner": owner, "fits": fits,
		"location": location, "out_of_place": out_of_place, "known": _evidence_keys.has(key),
		"secret": secret, "spot": spot, "details": details,
	}


# The player sees a cover-up happen: a strong note plus an evidence entry.
func _witness(c: Dictionary) -> void:
	var text := str(c["seen"])
	witnessed.append(text)
	var place := _the_place(str(c["location"]))
	var item := _make_item(str(c["key"]) + ":event", "event", "Saw %s at %s" % [_first_name(c["npc"]), place],
			str(c["npc"]), [c["npc"]], str(c["location"]), false, str(c["secret"]))
	_add_evidence(item, str(item["name"]), "what you saw", true)
	_add_note("You witness it: " + text, [c["npc"]], str(c["location"]), "", "strong", str(c["secret"]))


# The player sees a secret's reveal: the innocent explanation. Everything that
# came from that secret is now shown as "explained" in the notebook.
func _reveal(secret: Dictionary) -> void:
	var reveal: Dictionary = secret["reveal"]
	var holder := str(secret["holder"])
	var location := str(reveal["location"])
	explanations[secret["id"]] = reveal["explanation"]
	witnessed.append("%s (%s)" % [reveal["seen"], reveal["explanation"]])
	var item := _make_item("secret:%s:reveal" % secret["id"], "event",
			"Saw %s at %s (explained)" % [_first_name(holder), _the_place(location)], holder, [holder], location, false)
	_add_evidence(item, str(item["name"]), "what you saw", true)
	_add_note("You see the truth: %s %s" % [reveal["seen"], reveal["explanation"]], [holder], location, "", "strong")


func _add_evidence(item: Dictionary, display_name: String, item_text: String, strong: bool) -> void:
	_evidence_keys[item["key"]] = true
	evidence.append({
		"key": item["key"], "kind": item["kind"], "name": item["name"], "display_name": display_name,
		"item": item_text, "owner": item["owner"], "fits": item["fits"], "location": item["location"],
		"slot": current_slot_id(), "strong": strong, "out_of_place": item["out_of_place"],
		"secret": item["secret"], "details": item["details"], "details_seen": [], "parent": "",
	})


func _find_evidence(key: String) -> Dictionary:
	for ev in evidence:
		if ev["key"] == key:
			return ev
	return {}


# "obj:apron@laneway" -> "apron"
func _object_id_of(key: String) -> String:
	return key.trim_prefix("obj:").get_slice("@", 0)


# Who an NPC says a thing "looks like it belongs to": objects and events point at
# the owner; for a trace, one of the NPCs it fits (other than the person asked).
func _pointed_at(asked_npc: String, ev: Dictionary) -> String:
	if ev["kind"] != "trace" and ev["kind"] != "detail":
		return str(ev["owner"])
	var candidates: Array[String] = []
	for id in ev["fits"]:
		if id != asked_npc:
			candidates.append(id)
	return str(candidates.pick_random()) if not candidates.is_empty() else str(ev["owner"])


# A fresh typed copy of a list of NPC ids.
func _ids(raw: Array) -> Array[String]:
	var ids: Array[String] = []
	for id in raw:
		ids.append(str(id))
	return ids


func _first_name(npc_id: String) -> String:
	return npc_name(npc_id).get_slice(" ", 0)


func _csv(ids: Array) -> String:
	var out := ""
	for i in ids.size():
		out += (", " if i > 0 else "") + npc_name(str(ids[i]))
	return out


# ---------- Private: notes ----------

# Adds a structured note. slot_override is only for notes outside the 16 slots.
func _add_note(text: String, npc_ids: Array, location_id: String, slot_override: String = "", strength: String = "", secret: String = "") -> void:
	var slot := slot_override if slot_override != "" else current_slot_id()
	notes.append({
		"day": slot.split("_")[0],
		"slot": slot,
		"location": location_id,
		"npcs": npc_ids.duplicate(),
		"text": text,
		"strength": strength,
		"secret": secret,
	})


# ---------- Private: rules ----------

# 50/50 one or two culprits, chosen at random from the loaded NPCs.
func _pick_culprits() -> void:
	var ids: Array[String] = []
	for npc in GameData.get_all_npcs():
		ids.append(npc["id"])
	ids.shuffle()
	var count := 1 if randf() < 0.5 else 2
	count = mini(count, ids.size())
	culprits.clear()
	for i in count:
		culprits.append(ids[i])


# Where this NPC REALLY was on Wednesday night.
func _truth_location(npc_id: String) -> String:
	if is_culprit(npc_id):
		return GameData.MURDER_LOCATION
	return str(GameData.get_npc(npc_id)["wednesday_alibi"]["true"])


func _other_culprit(npc_id: String) -> String:
	for id in culprits:
		if id != npc_id:
			return id
	return ""


# Q1. Innocents tell the truth. Culprits give the fake alibi.
# With two culprits both use the FIRST culprit's lie and say they were together.
# Any NPC named in the answer is added to `mentions`.
# The wording is picked from the NPC's dialogue data (see _say).
func _answer_where(npc_id: String, mentions: Array[String]) -> String:
	if not is_culprit(npc_id):
		return _say(npc_id, "where", "I was at {location}.", {"{location}": _the_place(_truth_location(npc_id))})
	var lie := str(GameData.get_npc(culprits[0])["wednesday_alibi"]["lie"])
	var partner := _other_culprit(npc_id)
	if partner == "":
		return _say(npc_id, "where", "I was at {location}.", {"{location}": _the_place(lie)})
	mentions.append(partner)
	return _say(npc_id, "where_with", "I was at {location}, with {names}.",
			{"{location}": _the_place(lie), "{names}": npc_name(partner)})


# Q2. Innocents name who really shared their location. Culprits name only
# their accomplice (or nobody).
func _answer_who(npc_id: String, mentions: Array[String]) -> String:
	if is_culprit(npc_id):
		var partner := _other_culprit(npc_id)
		if partner == "":
			return _say(npc_id, "nobody", "Nobody, really.")
		mentions.append(partner)
		return _say(npc_id, "who", "I saw {names}.", {"{names}": npc_name(partner)})
	var seen: Array[String] = []
	for npc in GameData.get_all_npcs():
		var other: String = npc["id"]
		if other != npc_id and _truth_location(other) == _truth_location(npc_id):
			seen.append(npc_name(other))
			mentions.append(other)
	if seen.is_empty():
		return _say(npc_id, "nobody", "Nobody, it was quiet.")
	return _say(npc_id, "who", "I saw {names}.", {"{names}": _join_names(seen)})


# ---------- Private: dialogue wording ----------

# "the bar", "the butcher shop" ... (what {location} turns into)
func _the_place(location_id: String) -> String:
	return "the " + GameData.get_location_name(location_id).to_lower()


# The NPC's dialogue section (empty if they have none).
func _dialogue(npc_id: String) -> Dictionary:
	var d = GameData.get_npc(npc_id).get("dialogue", {})
	return d if typeof(d) == TYPE_DICTIONARY else {}


# One random line from the NPC's pool (e.g. "where" in "dialogue"), with the
# {placeholders} in `fills` replaced. Falls back to `fallback` if the pool is empty.
func _say(npc_id: String, pool: String, fallback: String, fills: Dictionary = {}, section: String = "dialogue") -> String:
	var data = GameData.get_npc(npc_id).get(section, {})
	var lines = data.get(pool, []) if typeof(data) == TYPE_DICTIONARY else []
	var line := _pick_line(npc_id, lines, fallback)
	for token in fills:
		line = line.replace(str(token), str(fills[token]))
	return line


# Picks a random line the NPC may say: tag "both", or the tag matching whether
# they're a culprit ("guilty") or not ("innocent"). `exclude` avoids repeating a line.
func _pick_line(npc_id: String, pool, fallback: String, exclude: String = "") -> String:
	if typeof(pool) != TYPE_ARRAY:
		return fallback
	var tag := "guilty" if is_culprit(npc_id) else "innocent"
	var choices: Array[String] = []
	for entry in pool:
		if typeof(entry) == TYPE_DICTIONARY and entry.has("text"):
			var entry_tag := str(entry.get("tag", "both"))
			if entry_tag == "both" or entry_tag == tag:
				choices.append(str(entry["text"]))
	if choices.is_empty():
		return fallback
	if exclude != "" and choices.size() > 1:
		choices.erase(exclude)
	return str(choices.pick_random())


## Greeting when you arrive (depends on the time of day). "" if the NPC has none.
func greeting_for(npc_id: String) -> String:
	var parts := current_slot_id().split("_")
	var greetings = _dialogue(npc_id).get("greetings", {})
	if parts.size() < 2 or typeof(greetings) != TYPE_DICTIONARY:
		return ""
	return _pick_line(npc_id, greetings.get(parts[1], []), "")


## A line they mutter while you're there. "" if none.
func idle_line(npc_id: String, exclude: String = "") -> String:
	return _pick_line(npc_id, _dialogue(npc_id).get("idle", []), "", exclude)


func _finish(did_win: bool, reason: String) -> void:
	over = true
	won = did_win
	end_reason = reason


# Turns names into "A", "A and B" or "A, B and C".
func _join_names(names: Array[String]) -> String:
	var out := ""
	for i in names.size():
		if i > 0:
			out += " and " if i == names.size() - 1 else ", "
		out += names[i]
	return out
