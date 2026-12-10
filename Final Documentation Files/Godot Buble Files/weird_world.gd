extends Node3D

## Swaps parts of the normal world for their weird counterparts as the player's score climbs.
##
## Self-contained on purpose: it only READS `score` from the Game node, and no other script
## knows it exists. Delete this node from main.tscn and the game plays exactly as before.
##
## Models come from blender/bubbleBlowingWeird.blend, exported to art/bubbleBlowingWeird.glb
## with tools/export_glb.py. Names below are the Godot node names: Blender's "tree.001"
## becomes "tree_001". A weird node with a matching name in the normal model replaces it;
## a node that only exists in the weird model (the eyes) just appears.
##
## Testing: run the game with -- --play --weird-score=500 to start with that score's stages on.

const WEIRD_SCENE := preload("res://art/bubbleBlowingWeird.glb")

@export var cubicle: Node3D  ## the normal model; the weird one is lined up with it

## Score needed -> space-separated node names to swap. Edit these in the Inspector to re-pace.
@export var stages := {
	200: "hill3",
	400: "tree_001",
	700: "sidewalk",
	1100: "eyes eyes_001",
	1500: "eyes_002 eyes_003",
	1900: "eyes_004 eyes_005",
	2000: "eyes_006 eyes_007",
	2100: "eyes_008 eyes_009",
	2200: "eyes_010 eyes_011",
	2300: "eyes_012 eyes_013",
	2400: "eyes_014 eyes_015",
}

var weird: Node3D
var thresholds: Array = []
var next_stage := 0
var test_score := 0


func _ready() -> void:
	transform = cubicle.transform
	weird = WEIRD_SCENE.instantiate()
	add_child(weird)
	for child in weird.get_children():
		if child is Node3D:
			child.visible = false

	thresholds = stages.keys()
	thresholds.sort()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--weird-score="):
			test_score = arg.get_slice("=", 1).to_int()


func _process(_delta: float) -> void:
	var score: int = maxi(owner.score, test_score)
	while next_stage < thresholds.size() and score >= thresholds[next_stage]:
		_apply_stage(stages[thresholds[next_stage]])
		next_stage += 1
	if next_stage >= thresholds.size():
		set_process(false)   # everything's weird now; nothing left to watch


func _apply_stage(names: String) -> void:
	for node_name in names.split(" ", false):
		var weird_node := weird.get_node_or_null(NodePath(node_name)) as Node3D
		if weird_node == null:
			push_warning("weird_world: no \"%s\" in bubbleBlowingWeird.glb (renamed in Blender?)" % node_name)
			continue
		weird_node.visible = true
		var normal_node := cubicle.get_node_or_null(NodePath(node_name)) as Node3D
		if normal_node != null:
			normal_node.visible = false
