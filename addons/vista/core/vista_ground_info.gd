@tool
class_name VistaGroundInfo
extends SubViewport
## Works out, on the graphics card and once each time the land changes, what the ground
## shader used to work out from the height map for every pixel of every frame: the slope
## of the ground and the lie of the land round each spot (shaders/ground_info.gdshader).
## The ground shader then reads one texel where it read seven.

var _rect: ColorRect
var _mat: ShaderMaterial


func _init() -> void:
	transparent_bg = true
	use_hdr_2d = true
	disable_3d = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://addons/vista/shaders/ground_info.gdshader")
	_rect = ColorRect.new()
	_rect.material = _mat
	add_child(_rect)


## Draws the information for this height map (call again whenever it changes).
func draw(heightmap: Texture2D, n: int, map_size: float) -> void:
	if size != Vector2i(n, n):
		size = Vector2i(n, n)
	_rect.position = Vector2.ZERO
	_rect.size = Vector2(n, n)
	_mat.set_shader_parameter("heightmap", heightmap)
	_mat.set_shader_parameter("hm_res", float(n))
	_mat.set_shader_parameter("map_size", map_size)
	render_target_update_mode = SubViewport.UPDATE_ONCE
