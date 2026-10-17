@tool
extends RefCounted
## Base class for tests run by the MCP `run_tests` tool.
##
## Usage — create res://tests/test_player.gd:
##   @tool
##   extends "res://addons/godot_mcp/testing/mcp_test_case.gd"
##   func test_speed():
##       var p = load("res://scripts/player.gd").new()
##       assert_eq(p.speed, 200.0, "default speed")
##       p.free()
##
## Optional hooks: before_all(), after_all(), before_each(), after_each(). Tests may `await`.

var _failures: Array = []
var _assertions := 0
var editor_root: Node # edited scene root (set by the runner)


func _fail(msg: String) -> void:
	_failures.append(msg)


func assert_true(cond, msg: String = "") -> void:
	_assertions += 1
	if not cond:
		_fail("Expected true. " + msg)


func assert_false(cond, msg: String = "") -> void:
	_assertions += 1
	if cond:
		_fail("Expected false. " + msg)


func assert_eq(actual, expected, msg: String = "") -> void:
	_assertions += 1
	if typeof(actual) != typeof(expected) and not (typeof(actual) in [TYPE_INT, TYPE_FLOAT] and typeof(expected) in [TYPE_INT, TYPE_FLOAT]):
		_fail("Expected %s (%s) but got %s (%s). %s" % [expected, type_string(typeof(expected)), actual, type_string(typeof(actual)), msg])
	elif actual != expected:
		_fail("Expected %s but got %s. %s" % [expected, actual, msg])


func assert_ne(actual, not_expected, msg: String = "") -> void:
	_assertions += 1
	if typeof(actual) == typeof(not_expected) and actual == not_expected:
		_fail("Expected anything but %s. %s" % [not_expected, msg])


func assert_almost(actual, expected, tolerance: float = 0.001, msg: String = "") -> void:
	_assertions += 1
	var ok := false
	if typeof(actual) in [TYPE_FLOAT, TYPE_INT]:
		ok = absf(actual - expected) <= tolerance
	elif actual is Vector2 or actual is Vector3:
		ok = actual.distance_to(expected) <= tolerance
	if not ok:
		_fail("Expected ~%s (±%s) but got %s. %s" % [expected, tolerance, actual, msg])


func assert_null(v, msg: String = "") -> void:
	_assertions += 1
	if v != null:
		_fail("Expected null but got %s. %s" % [v, msg])


func assert_not_null(v, msg: String = "") -> void:
	_assertions += 1
	if v == null:
		_fail("Expected non-null. " + msg)


func assert_has(container, item, msg: String = "") -> void:
	_assertions += 1
	if not container.has(item):
		_fail("Expected %s to contain %s. %s" % [container, item, msg])


func fail(msg: String) -> void:
	_assertions += 1
	_fail(msg)
