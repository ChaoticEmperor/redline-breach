extends Label
## The ?fps=1 overlay: frame rate now and the lowest in the last 5 s, physics bodies and blood blobs on
## the floor, the view's size and scale, and (on the web) how long the page took to show the game.

var main
var load_ms := -1.0
var _low := 999.0
var _low_t := 0.0


func _ready() -> void:
	add_theme_font_size_override("font_size", 18)
	add_theme_color_override("font_color", Color("9cff3a"))
	add_theme_color_override("font_outline_color", Color.BLACK)
	add_theme_constant_override("outline_size", 5)
	if OS.has_feature("web"):
		load_ms = float(JavaScriptBridge.eval("performance.now()", true))


func _process(delta: float) -> void:
	var fps := Engine.get_frames_per_second()
	_low_t += delta
	if _low_t > 5.0:
		_low_t = 0.0
		_low = 999.0
	if _low_t > 1.0: # skip the first second after a reset
		_low = minf(_low, fps)
	var bodies: int = main.get_tree().get_nodes_in_group("bodies").size()
	var blobs: int = main.decals.blobs.size() if main.decals else 0
	var win := get_viewport().get_visible_rect().size
	position = Vector2(win.x - 330.0, 10.0)
	text = "FPS %d  (low %d)\nbodies %d  blood %d\nview %dx%d art px  x%d\n%s" % [fps, _low if _low < 999.0 else fps,
			bodies, blobs, int(main.view.size.x), int(main.view.size.y), main.view_scale,
			("load %.1f s" % (load_ms / 1000.0)) if load_ms >= 0.0 else ""]
