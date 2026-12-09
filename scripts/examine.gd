extends Control
## Pop-up that shows an object or trace up close: a placeholder picture and
## the details found on it. Examining is free. It only shows what RunState gives it.

signal closed

@onready var title_label: Label = %Title
@onready var art: ExamineArt = %Art
@onready var kind_label: Label = %KindLabel
@onready var details_label: Label = %DetailsLabel
@onready var close_button: Button = %CloseButton


func _ready() -> void:
	close_button.pressed.connect(func(): closed.emit())


## data comes from RunState.examine_data(): key, name, kind, owner, details.
func show_item(data: Dictionary) -> void:
	var kind := str(data["kind"])
	title_label.text = str(data["name"])
	kind_label.text = "Object" if kind == "object" else "Trace"
	var color := GameData.get_npc_color(str(data["owner"])) if kind == "object" else Color(0.5, 0.5, 0.55)
	art.setup(kind, color, str(data["key"]).hash())
	var lines := ""
	for text in data["details"]:
		lines += "- %s\n" % text
	details_label.text = lines.strip_edges() if lines != "" else "Nothing else stands out."
