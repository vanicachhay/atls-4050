@tool
extends Node3D

const DUCK := preload("res://art/office/classic_roblox_rubber_duckie.glb")


func _ready() -> void:
	Shapes.place_prop(self, DUCK.instantiate(), "DuckModel", Vector3.ZERO, 0.22, PI + 0.20)
