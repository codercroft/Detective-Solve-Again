class_name RunState
extends RefCounted
## One playthrough ("run"). Holds who the culprits are, what time it is,
## which questions were asked, and the notebook notes.
## ALL game rules live here; the UI scripts just call these functions.

## The questions the player can ask (id -> button text).
const QUESTION_IDS: Array[String] = ["where", "who"]
const QUESTIONS := {
	"where": "Where were you Wednesday night?",
	"who": "Who did you see Wednesday night?",
}
const DAY_NAMES := {"wed": "Wednesday", "thu": "Thursday", "fri": "Friday", "sat": "Saturday", "sun": "Sunday"}

var culprits: Array[String] = []  # NPC ids of the real culprits (1 or 2)
var slot_index := 0               # position in GameData.SLOT_IDS (0 = Thu morning)
var chosen_location := ""         # where the player went this slot ("" = not yet)
var asked := {}                   # "npc_id|question_id" -> true
var over := false                 # true once the run has ended
var won := false
var end_reason := ""

## The notebook. Each note is a Dictionary:
##   day (e.g. "thu"), slot (e.g. "thu_morning"), location (location id or ""),
##   npcs (Array of NPC ids the note is about), text.
var notes: Array[Dictionary] = []

var _slept_at_hotel := false      # chose "sleep at the hotel" this night slot


func _init() -> void:
	_pick_culprits()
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


## Player picks a location for this slot. Notes who is there.
func go_to(location_id: String) -> void:
	if over or chosen_location != "":
		return
	chosen_location = location_id
	var present := npcs_at(location_id)
	var names: Array[String] = []
	for id in present:
		names.append(npc_name(id))
	var text := "Nobody here." if present.is_empty() else _join_names(names) + " present."
	_add_note(text, present, location_id)


## Player asks an NPC a question. Returns the answer ("" if not allowed).
func ask(npc_id: String, question_id: String) -> String:
	if over or chosen_location == "" or has_asked(npc_id, question_id):
		return ""
	if not npcs_at(chosen_location).has(npc_id):
		return ""
	asked[npc_id + "|" + question_id] = true
	var mentions: Array[String] = []  # other NPCs named in the answer
	var answer := _answer_where(npc_id, mentions) if question_id == "where" else _answer_who(npc_id, mentions)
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


# ---------- Looking things up ----------

## NPC ids who are at this location during the current slot.
func npcs_at(location_id: String) -> Array[String]:
	var result: Array[String] = []
	var slot := current_slot_id()
	if slot == "":
		return result
	for npc in GameData.get_all_npcs():
		if GameData.where_is(npc["id"], slot) == location_id:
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


# ---------- Private: notes ----------

# Adds a structured note. slot_override is only for notes outside the 16 slots.
func _add_note(text: String, npc_ids: Array, location_id: String, slot_override: String = "") -> void:
	var slot := slot_override if slot_override != "" else current_slot_id()
	notes.append({
		"day": slot.split("_")[0],
		"slot": slot,
		"location": location_id,
		"npcs": npc_ids.duplicate(),
		"text": text,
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
func _answer_where(npc_id: String, mentions: Array[String]) -> String:
	var place: String
	if is_culprit(npc_id):
		var lie := str(GameData.get_npc(culprits[0])["wednesday_alibi"]["lie"])
		place = GameData.get_location_name(lie).to_lower()
		var partner := _other_culprit(npc_id)
		if partner != "":
			mentions.append(partner)
			return "I was at the %s, with %s." % [place, npc_name(partner)]
	else:
		place = GameData.get_location_name(_truth_location(npc_id)).to_lower()
	return "I was at the %s." % place


# Q2. Innocents name who really shared their location. Culprits name only
# their accomplice (or nobody).
func _answer_who(npc_id: String, mentions: Array[String]) -> String:
	if is_culprit(npc_id):
		var partner := _other_culprit(npc_id)
		if partner == "":
			return "Nobody, really."
		mentions.append(partner)
		return "I saw %s." % npc_name(partner)
	var seen: Array[String] = []
	for npc in GameData.get_all_npcs():
		var other: String = npc["id"]
		if other != npc_id and _truth_location(other) == _truth_location(npc_id):
			seen.append(npc_name(other))
			mentions.append(other)
	if seen.is_empty():
		return "Nobody, it was quiet."
	return "I saw %s." % _join_names(seen)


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
