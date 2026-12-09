extends Control
## Pop-up where the player ticks 1 or 2 suspects and confirms the accusation.
## It only reports the choice; game.gd hands it to RunState.

signal accused(ids: Array)
signal cancelled

@onready var list: VBoxContainer = %List
@onready var confirm_button: Button = %ConfirmButton
@onready var cancel_button: Button = %CancelButton

var _boxes: Array[CheckBox] = []


func _ready() -> void:
	cancel_button.pressed.connect(func(): cancelled.emit())
	confirm_button.pressed.connect(_on_confirm)


## Fills the list with one tick-box per NPC (with the player's suspect-board status;
## Cleared ones are greyed but can still be picked). Call after adding to the tree.
func setup(npcs: Array, statuses: Dictionary = {}) -> void:
	for npc in npcs:
		var box := CheckBox.new()
		var status := str(statuses.get(npc["id"], "unknown"))
		box.text = str(npc["name"]) + ("" if status == "unknown" else "  (%s)" % status.capitalize())
		if status == "cleared":
			box.modulate = Color(1, 1, 1, 0.45)  # greyed out, but still selectable
		box.set_meta("npc_id", str(npc["id"]))
		box.toggled.connect(_on_toggled)
		list.add_child(box)
		_boxes.append(box)


# At most 2 ticks allowed; Accuse only works with 1 or 2 ticked.
func _on_toggled(_pressed: bool) -> void:
	var count := _selected().size()
	for box in _boxes:
		box.disabled = count >= 2 and not box.button_pressed
	confirm_button.disabled = count < 1 or count > 2


func _selected() -> Array:
	var ids: Array = []
	for box in _boxes:
		if box.button_pressed:
			ids.append(box.get_meta("npc_id"))
	return ids


func _on_confirm() -> void:
	accused.emit(_selected())
