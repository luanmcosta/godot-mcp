@tool
extends "res://addons/godot_mcp/testing/mcp_test_case.gd"

func test_addition():
	assert_eq(2 + 2, 4)

func test_vector():
	assert_almost(Vector2(1, 1).length(), 1.4142, 0.001)

func test_scene_has_player():
	assert_not_null(editor_root.get_node_or_null("Player"), "Player node")

func test_async():
	await Engine.get_main_loop().process_frame
	assert_true(true)
