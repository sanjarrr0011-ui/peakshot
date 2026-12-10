class_name PeakPlayer
extends Actor
## Local player: snappy mouse look, seven weapons (AWM / Scout / Glock /
## Deagle / SMG / Shotgun / knife) and view-model feedback.

var mouse_sensitivity := 0.0022

var _pitch := 0.0
var _mouse_rel := Vector2.ZERO
const Touch := preload("res://peapshot/touch_controls.gd")
var _viewmodel: Node3D
var _awm_root: Node3D
var _knife_root: Node3D
var _glock_root: Node3D
var _deagle_root: Node3D
var _smg_root: Node3D
var _shotgun_root: Node3D
var _scout_root: Node3D
var _ak_root: Node3D
var _m4_root: Node3D
var _nade_root: Node3D
var _wood_mat: StandardMaterial3D
var _shake := 0.0
var _throw_req := -1
var _body_mat: StandardMaterial3D
var _accent_mat: StandardMaterial3D
var _dark_mat: StandardMaterial3D
var _glass_mat: StandardMaterial3D
var _hand_mat: StandardMaterial3D
var _recoil := 0.0
var _bob_t := 0.0
var _vm_base := Vector3.ZERO   # sway origin; each weapon sets its own position


func _ready() -> void:
	super._ready()
	display_name = "You"
	if camera != null:
		camera.current = true
		_build_viewmodel()
		apply_skin(Meta.skin_index)
	if not Touch.wanted():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	weapon_changed.connect(_on_weapon_changed)
	zoom_changed.connect(_on_zoom_changed)
	_on_weapon_changed(weapon_name(), ammo, reserve, weapon == W_KNIFE)
	_on_zoom_changed(zoom_level)


func _build_viewmodel() -> void:
	_viewmodel = Node3D.new()
	_viewmodel.position = _vm_base
	_viewmodel.scale = Vector3(0.58, 0.58, 0.58)
	camera.add_child(_viewmodel)

	# Materials: polymer body, machined metal, matte dark grips, scope glass.
	_body_mat = StandardMaterial3D.new()
	_body_mat.roughness = 0.6
	_body_mat.metallic = 0.15
	_accent_mat = StandardMaterial3D.new()
	_accent_mat.roughness = 0.28
	_accent_mat.metallic = 0.95
	_dark_mat = StandardMaterial3D.new()
	_dark_mat.albedo_color = Color(0.055, 0.058, 0.065)
	_dark_mat.roughness = 0.75
	_dark_mat.metallic = 0.2
	_glass_mat = StandardMaterial3D.new()
	_glass_mat.albedo_color = Color(0.04, 0.10, 0.2)
	_glass_mat.roughness = 0.05
	_glass_mat.metallic = 0.4
	_glass_mat.emission_enabled = true
	_glass_mat.emission = Color(0.2, 0.55, 0.95)
	_glass_mat.emission_energy_multiplier = 0.7
	_hand_mat = StandardMaterial3D.new()
	_hand_mat.albedo_color = Color(0.10, 0.11, 0.13)
	_hand_mat.roughness = 0.85

	_build_awm()
	_build_scout()
	_build_glock()
	_build_deagle()
	_build_smg()
	_build_shotgun()
	_build_knife()
	_build_ak()
	_build_m4()
	_nade_root = Node3D.new()
	_nade_root.position = Vector3(0.28, -0.26, -0.42)
	_viewmodel.add_child(_nade_root)
	var nade_mat := StandardMaterial3D.new()
	nade_mat.albedo_color = Color(0.25, 0.32, 0.18)
	nade_mat.roughness = 0.5
	var ball := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.055
	sph.height = 0.13
	ball.mesh = sph
	ball.material_override = nade_mat
	_nade_root.add_child(ball)
	_box(_nade_root, Vector3(0.025, 0.04, 0.025), Vector3(0.0, 0.075, 0.0), _accent_mat)
	_box(_nade_root, Vector3(0.012, 0.07, 0.02), Vector3(0.03, 0.05, 0.0), _accent_mat, Vector3(0.0, 0.0, -0.5))
	_box(_nade_root, Vector3(0.085, 0.09, 0.11), Vector3(0.01, -0.06, 0.03), _hand_mat)


func _build_awm() -> void:
	_awm_root = Node3D.new()
	_awm_root.scale = Vector3(1.1, 1.1, 1.1)
	_awm_root.position = Vector3(0.30, -0.24, -0.76)   # sit the long rifle in front
	_awm_root.rotation_degrees = Vector3(0.0, 9.0, 0.0)  # cant it so its length shows
	_viewmodel.add_child(_awm_root)

	# Receiver + top rail.
	_box(_awm_root, Vector3(0.072, 0.10, 0.46), Vector3(0.0, 0.0, 0.06), _body_mat)
	_box(_awm_root, Vector3(0.032, 0.018, 0.44), Vector3(0.0, 0.062, 0.05), _dark_mat)
	# Handguard under the barrel.
	_box(_awm_root, Vector3(0.058, 0.062, 0.30), Vector3(0.0, -0.006, -0.30), _body_mat)
	# Long barrel + muzzle brake + tip.
	_cyl(_awm_root, 0.018, 0.52, Vector3(0.0, 0.006, -0.62), _accent_mat)
	_cyl(_awm_root, 0.030, 0.10, Vector3(0.0, 0.006, -0.93), _accent_mat)
	_cyl(_awm_root, 0.021, 0.035, Vector3(0.0, 0.006, -1.00), _dark_mat)
	# Black scope (with accent rings): tube, objective + sunshade + lens, eyepiece, turrets.
	_cyl(_awm_root, 0.028, 0.46, Vector3(0.0, 0.118, 0.0), _dark_mat)
	_cyl(_awm_root, 0.046, 0.15, Vector3(0.0, 0.118, -0.28), _dark_mat)
	_cyl(_awm_root, 0.048, 0.022, Vector3(0.0, 0.118, -0.352), _accent_mat)
	_cyl(_awm_root, 0.049, 0.10, Vector3(0.0, 0.118, -0.385), _dark_mat)
	_cyl(_awm_root, 0.043, 0.02, Vector3(0.0, 0.118, -0.44), _glass_mat)
	_cyl(_awm_root, 0.036, 0.11, Vector3(0.0, 0.118, 0.24), _dark_mat)
	_cyl(_awm_root, 0.031, 0.02, Vector3(0.0, 0.118, 0.30), _glass_mat)
	_cyl(_awm_root, 0.020, 0.05, Vector3(0.0, 0.164, 0.0), _accent_mat, 1)
	_cyl(_awm_root, 0.020, 0.05, Vector3(0.042, 0.118, 0.0), _accent_mat, 0)
	_box(_awm_root, Vector3(0.032, 0.06, 0.03), Vector3(0.0, 0.075, -0.14), _dark_mat)
	_box(_awm_root, Vector3(0.032, 0.06, 0.03), Vector3(0.0, 0.075, 0.13), _dark_mat)
	# Bolt handle (right side).
	_cyl(_awm_root, 0.009, 0.14, Vector3(0.07, 0.022, 0.21), _accent_mat, 0)
	_cyl(_awm_root, 0.013, 0.035, Vector3(0.10, 0.022, 0.21), _dark_mat, 1)
	# Stock: cheek riser, thumbhole cut look, butt + spacer.
	_box(_awm_root, Vector3(0.058, 0.095, 0.26), Vector3(0.0, -0.008, 0.42), _body_mat)
	_box(_awm_root, Vector3(0.050, 0.050, 0.18), Vector3(0.0, 0.042, 0.44), _body_mat)
	_box(_awm_root, Vector3(0.062, 0.15, 0.055), Vector3(0.0, -0.015, 0.56), _dark_mat)
	_box(_awm_root, Vector3(0.064, 0.11, 0.03), Vector3(0.0, -0.015, 0.60), _accent_mat)
	# Grip (angled), trigger guard, magazine.
	_box(_awm_root, Vector3(0.032, 0.14, 0.062), Vector3(0.0, -0.115, 0.15), _dark_mat, Vector3(0.30, 0.0, 0.0))
	_box(_awm_root, Vector3(0.052, 0.012, 0.062), Vector3(0.0, -0.082, 0.05), _dark_mat)
	_box(_awm_root, Vector3(0.048, 0.15, 0.10), Vector3(0.0, -0.115, 0.02), _dark_mat)
	# Bipod, folded under the barrel.
	_box(_awm_root, Vector3(0.012, 0.012, 0.18), Vector3(-0.035, -0.038, -0.34), _dark_mat, Vector3(0.0, 0.0, 0.45))
	_box(_awm_root, Vector3(0.012, 0.012, 0.18), Vector3(0.035, -0.038, -0.34), _dark_mat, Vector3(0.0, 0.0, -0.45))
	# Hands.
	_box(_awm_root, Vector3(0.078, 0.088, 0.105), Vector3(0.004, -0.105, 0.16), _hand_mat)
	_box(_awm_root, Vector3(0.078, 0.088, 0.115), Vector3(-0.032, -0.02, -0.34), _hand_mat)


func _build_glock() -> void:
	_glock_root = Node3D.new()
	_glock_root.position = Vector3(0.335, -0.275, -0.33)
	_viewmodel.add_child(_glock_root)
	# Slide (metal), frame (polymer), angled grip, trigger guard.
	_box(_glock_root, Vector3(0.04, 0.052, 0.24), Vector3(0.0, 0.032, -0.03), _accent_mat)
	_box(_glock_root, Vector3(0.036, 0.045, 0.16), Vector3(0.0, -0.010, 0.02), _dark_mat)
	_box(_glock_root, Vector3(0.038, 0.14, 0.072), Vector3(0.0, -0.095, 0.06), _dark_mat, Vector3(0.14, 0.0, 0.0))
	_box(_glock_root, Vector3(0.042, 0.011, 0.055), Vector3(0.0, -0.042, -0.01), _dark_mat)
	_box(_glock_root, Vector3(0.034, 0.028, 0.05), Vector3(0.0, -0.168, 0.065), _accent_mat)
	# Sights + muzzle.
	_box(_glock_root, Vector3(0.018, 0.012, 0.018), Vector3(0.0, 0.066, 0.075), _dark_mat)
	_box(_glock_root, Vector3(0.010, 0.012, 0.016), Vector3(0.0, 0.066, -0.14), _dark_mat)
	_cyl(_glock_root, 0.009, 0.05, Vector3(0.0, 0.032, -0.16), _accent_mat)
	# Hands.
	_box(_glock_root, Vector3(0.07, 0.08, 0.095), Vector3(0.0, -0.075, 0.10), _hand_mat)
	_box(_glock_root, Vector3(0.065, 0.075, 0.09), Vector3(-0.028, -0.055, 0.03), _hand_mat)


func _build_knife() -> void:
	_knife_root = Node3D.new()
	_knife_root.position = Vector3(0.30, -0.24, -0.40)
	_viewmodel.add_child(_knife_root)
	# Handle, pommel, guard.
	_box(_knife_root, Vector3(0.03, 0.038, 0.15), Vector3(0.0, -0.02, 0.07), _dark_mat)
	_box(_knife_root, Vector3(0.036, 0.03, 0.02), Vector3(0.0, -0.015, 0.155), _accent_mat)
	_box(_knife_root, Vector3(0.022, 0.055, 0.028), Vector3(0.0, 0.0, -0.02), _dark_mat)
	# Blade + clip point.
	_box(_knife_root, Vector3(0.007, 0.07, 0.30), Vector3(0.0, 0.022, -0.18), _accent_mat)
	_box(_knife_root, Vector3(0.007, 0.05, 0.12), Vector3(0.0, 0.055, -0.33), _accent_mat)
	# Hand.
	_box(_knife_root, Vector3(0.07, 0.075, 0.10), Vector3(0.0, -0.045, 0.075), _hand_mat)


func _build_deagle() -> void:
	_deagle_root = Node3D.new()
	_deagle_root.position = Vector3(0.335, -0.28, -0.36)
	_viewmodel.add_child(_deagle_root)
	# Heavy but still pistol-sized: tall squared slide, short ported barrel.
	_box(_deagle_root, Vector3(0.05, 0.066, 0.26), Vector3(0.0, 0.036, -0.01), _accent_mat)
	_box(_deagle_root, Vector3(0.046, 0.05, 0.18), Vector3(0.0, -0.012, 0.03), _dark_mat)
	_box(_deagle_root, Vector3(0.03, 0.03, 0.10), Vector3(0.0, 0.05, -0.14), _accent_mat)     # ported barrel
	_cyl(_deagle_root, 0.016, 0.05, Vector3(0.0, 0.036, -0.15), _dark_mat)                   # muzzle
	_box(_deagle_root, Vector3(0.044, 0.15, 0.08), Vector3(0.0, -0.10, 0.07), _dark_mat, Vector3(0.12, 0.0, 0.0))
	_box(_deagle_root, Vector3(0.048, 0.012, 0.06), Vector3(0.0, -0.045, -0.005), _dark_mat)  # trigger guard
	_box(_deagle_root, Vector3(0.022, 0.014, 0.02), Vector3(0.0, 0.076, 0.10), _dark_mat)     # rear sight
	_box(_deagle_root, Vector3(0.012, 0.014, 0.02), Vector3(0.0, 0.078, -0.12), _dark_mat)    # front sight
	_box(_deagle_root, Vector3(0.075, 0.085, 0.10), Vector3(0.0, -0.075, 0.105), _hand_mat)
	_box(_deagle_root, Vector3(0.07, 0.08, 0.095), Vector3(-0.03, -0.05, 0.03), _hand_mat)


func _build_smg() -> void:
	_smg_root = Node3D.new()
	_smg_root.position = Vector3(0.30, -0.245, -0.50)
	_viewmodel.add_child(_smg_root)
	# Compact receiver, folding stock, long magazine, short barrel + shroud.
	_box(_smg_root, Vector3(0.06, 0.082, 0.32), Vector3(0.0, 0.0, 0.0), _body_mat)
	_box(_smg_root, Vector3(0.03, 0.05, 0.22), Vector3(0.0, -0.008, 0.30), _dark_mat)          # stock
	_box(_smg_root, Vector3(0.034, 0.06, 0.03), Vector3(0.0, 0.03, 0.30), _accent_mat)         # stock hinge
	_cyl(_smg_root, 0.014, 0.22, Vector3(0.0, 0.024, -0.28), _accent_mat)                      # barrel
	_cyl(_smg_root, 0.026, 0.13, Vector3(0.0, 0.024, -0.22), _dark_mat)                        # shroud
	_cyl(_smg_root, 0.021, 0.05, Vector3(0.0, 0.024, -0.42), _dark_mat)                        # muzzle
	_box(_smg_root, Vector3(0.042, 0.16, 0.07), Vector3(0.0, -0.15, -0.02), _accent_mat)       # long mag
	_box(_smg_root, Vector3(0.032, 0.115, 0.06), Vector3(0.0, -0.10, 0.10), _dark_mat, Vector3(0.22, 0.0, 0.0))
	_box(_smg_root, Vector3(0.03, 0.03, 0.13), Vector3(0.0, 0.062, 0.02), _dark_mat)           # top rail
	_box(_smg_root, Vector3(0.014, 0.02, 0.014), Vector3(0.0, 0.082, 0.07), _dark_mat)         # rear sight
	_box(_smg_root, Vector3(0.01, 0.024, 0.014), Vector3(0.0, 0.085, -0.10), _dark_mat)        # front sight
	_box(_smg_root, Vector3(0.072, 0.082, 0.10), Vector3(0.0, -0.085, 0.11), _hand_mat)
	_box(_smg_root, Vector3(0.072, 0.082, 0.11), Vector3(-0.03, -0.06, -0.14), _hand_mat)


func _build_shotgun() -> void:
	_shotgun_root = Node3D.new()
	_shotgun_root.position = Vector3(0.30, -0.245, -0.64)
	_viewmodel.add_child(_shotgun_root)
	# Receiver, wooden pump grip, long barrel over an under-barrel tube, stock.
	_box(_shotgun_root, Vector3(0.06, 0.092, 0.40), Vector3(0.0, -0.008, 0.05), _body_mat)
	_cyl(_shotgun_root, 0.024, 0.62, Vector3(0.0, 0.032, -0.46), _accent_mat)                  # barrel
	_cyl(_shotgun_root, 0.02, 0.46, Vector3(0.0, -0.02, -0.40), _dark_mat)                     # tube mag
	_box(_shotgun_root, Vector3(0.052, 0.055, 0.17), Vector3(0.0, -0.028, -0.30), _dark_mat)   # pump grip
	_box(_shotgun_root, Vector3(0.056, 0.08, 0.24), Vector3(0.0, -0.02, 0.34), _body_mat)      # stock
	_box(_shotgun_root, Vector3(0.06, 0.12, 0.045), Vector3(0.0, -0.03, 0.49), _dark_mat)      # recoil pad
	_box(_shotgun_root, Vector3(0.034, 0.12, 0.06), Vector3(0.0, -0.105, 0.10), _dark_mat, Vector3(0.26, 0.0, 0.0))
	_box(_shotgun_root, Vector3(0.012, 0.022, 0.014), Vector3(0.0, 0.062, -0.72), _accent_mat)  # bead sight
	_box(_shotgun_root, Vector3(0.074, 0.086, 0.11), Vector3(0.0, -0.09, 0.15), _hand_mat)
	_box(_shotgun_root, Vector3(0.078, 0.09, 0.14), Vector3(-0.03, -0.05, -0.30), _hand_mat)


func _build_scout() -> void:
	_scout_root = Node3D.new()
	_scout_root.position = Vector3(0.30, -0.245, -0.68)
	_scout_root.rotation_degrees = Vector3(0.0, 6.0, 0.0)
	_viewmodel.add_child(_scout_root)
	# Slim bolt-action: receiver, tapered barrel, small scope, mag, stock.
	_box(_scout_root, Vector3(0.058, 0.082, 0.36), Vector3(0.0, 0.0, 0.05), _body_mat)
	_box(_scout_root, Vector3(0.05, 0.05, 0.30), Vector3(0.0, 0.02, -0.30), _body_mat)          # forend
	_cyl(_scout_root, 0.015, 0.54, Vector3(0.0, 0.004, -0.54), _accent_mat)                    # barrel
	_cyl(_scout_root, 0.019, 0.06, Vector3(0.0, 0.004, -0.83), _dark_mat)                      # muzzle
	# Compact scope.
	_cyl(_scout_root, 0.026, 0.30, Vector3(0.0, 0.092, -0.02), _dark_mat)
	_cyl(_scout_root, 0.036, 0.11, Vector3(0.0, 0.092, -0.21), _dark_mat)
	_cyl(_scout_root, 0.03, 0.02, Vector3(0.0, 0.092, -0.27), _glass_mat)
	_cyl(_scout_root, 0.032, 0.10, Vector3(0.0, 0.092, 0.16), _dark_mat)
	_cyl(_scout_root, 0.026, 0.02, Vector3(0.0, 0.092, 0.22), _glass_mat)
	_cyl(_scout_root, 0.016, 0.045, Vector3(0.0, 0.128, -0.02), _accent_mat, 1)                 # turret
	_box(_scout_root, Vector3(0.03, 0.05, 0.03), Vector3(0.0, 0.062, -0.06), _dark_mat)        # scope ring
	_box(_scout_root, Vector3(0.03, 0.05, 0.03), Vector3(0.0, 0.062, 0.10), _dark_mat)         # scope ring
	_cyl(_scout_root, 0.008, 0.12, Vector3(0.058, 0.02, 0.16), _accent_mat, 0)                 # bolt handle
	_box(_scout_root, Vector3(0.045, 0.13, 0.09), Vector3(0.0, -0.10, 0.02), _dark_mat)        # mag
	_box(_scout_root, Vector3(0.03, 0.11, 0.05), Vector3(0.0, -0.10, 0.14), _dark_mat, Vector3(0.3, 0.0, 0.0))
	_box(_scout_root, Vector3(0.058, 0.075, 0.22), Vector3(0.0, -0.01, 0.36), _body_mat)       # stock
	_box(_scout_root, Vector3(0.062, 0.10, 0.04), Vector3(0.0, -0.015, 0.50), _dark_mat)
	_box(_scout_root, Vector3(0.07, 0.08, 0.105), Vector3(0.0, -0.08, 0.16), _hand_mat)
	_box(_scout_root, Vector3(0.07, 0.08, 0.12), Vector3(-0.03, -0.03, -0.30), _hand_mat)


func _build_ak() -> void:
	_wood_mat = StandardMaterial3D.new()
	_wood_mat.albedo_color = Color(0.36, 0.19, 0.08)
	_wood_mat.roughness = 0.55
	_ak_root = Node3D.new()
	_ak_root.position = Vector3(0.30, -0.25, -0.62)
	_ak_root.rotation_degrees = Vector3(0.0, 5.0, 0.0)
	_viewmodel.add_child(_ak_root)
	# Stamped receiver + dust cover, wooden handguard and stock, curved mag.
	_box(_ak_root, Vector3(0.062, 0.085, 0.38), Vector3(0.0, 0.0, 0.04), _dark_mat)
	_box(_ak_root, Vector3(0.054, 0.03, 0.34), Vector3(0.0, 0.055, 0.05), _accent_mat)          # dust cover
	_box(_ak_root, Vector3(0.06, 0.06, 0.22), Vector3(0.0, -0.005, -0.27), _wood_mat)          # lower handguard
	_box(_ak_root, Vector3(0.045, 0.03, 0.18), Vector3(0.0, 0.045, -0.26), _wood_mat)          # upper handguard
	_cyl(_ak_root, 0.015, 0.40, Vector3(0.0, 0.012, -0.50), _dark_mat)                         # barrel
	_cyl(_ak_root, 0.012, 0.28, Vector3(0.0, 0.058, -0.38), _dark_mat)                         # gas tube
	_box(_ak_root, Vector3(0.012, 0.05, 0.02), Vector3(0.0, 0.048, -0.62), _dark_mat)          # front sight
	_cyl(_ak_root, 0.02, 0.06, Vector3(0.0, 0.012, -0.72), _accent_mat)                        # muzzle brake
	_box(_ak_root, Vector3(0.03, 0.03, 0.06), Vector3(0.0, 0.075, -0.08), _dark_mat)           # rear sight
	_box(_ak_root, Vector3(0.04, 0.17, 0.07), Vector3(0.0, -0.13, -0.06), _accent_mat, Vector3(-0.35, 0.0, 0.0))   # curved mag
	_box(_ak_root, Vector3(0.04, 0.09, 0.065), Vector3(0.0, -0.22, -0.12), _accent_mat, Vector3(-0.65, 0.0, 0.0))
	_box(_ak_root, Vector3(0.032, 0.12, 0.055), Vector3(0.0, -0.10, 0.13), _dark_mat, Vector3(0.3, 0.0, 0.0))     # grip
	_box(_ak_root, Vector3(0.05, 0.08, 0.26), Vector3(0.0, -0.025, 0.36), _wood_mat, Vector3(0.12, 0.0, 0.0))     # stock
	_box(_ak_root, Vector3(0.052, 0.11, 0.03), Vector3(0.0, -0.05, 0.49), _dark_mat)          # butt plate
	_box(_ak_root, Vector3(0.074, 0.084, 0.105), Vector3(0.0, -0.09, 0.15), _hand_mat)
	_box(_ak_root, Vector3(0.08, 0.088, 0.13), Vector3(-0.03, -0.03, -0.28), _hand_mat)


func _build_m4() -> void:
	_m4_root = Node3D.new()
	_m4_root.position = Vector3(0.30, -0.25, -0.60)
	_m4_root.rotation_degrees = Vector3(0.0, 5.0, 0.0)
	_viewmodel.add_child(_m4_root)
	# Flat-top receiver with rail, quad-rail handguard, straight mag, carry handle sight, tube stock.
	_box(_m4_root, Vector3(0.058, 0.09, 0.34), Vector3(0.0, 0.0, 0.04), _body_mat)
	_box(_m4_root, Vector3(0.03, 0.018, 0.50), Vector3(0.0, 0.056, -0.04), _dark_mat)          # top rail
	_box(_m4_root, Vector3(0.066, 0.07, 0.26), Vector3(0.0, 0.008, -0.27), _dark_mat)          # handguard
	_cyl(_m4_root, 0.014, 0.34, Vector3(0.0, 0.012, -0.52), _accent_mat)                       # barrel
	_cyl(_m4_root, 0.024, 0.09, Vector3(0.0, 0.012, -0.72), _dark_mat)                         # suppressor-ish flash hider
	_box(_m4_root, Vector3(0.03, 0.05, 0.03), Vector3(0.0, 0.085, -0.34), _dark_mat)           # front sight
	_box(_m4_root, Vector3(0.036, 0.04, 0.08), Vector3(0.0, 0.085, 0.06), _accent_mat)         # red-dot body
	_cyl(_m4_root, 0.016, 0.01, Vector3(0.0, 0.092, 0.02), _glass_mat)
	_box(_m4_root, Vector3(0.036, 0.17, 0.065), Vector3(0.0, -0.13, -0.05), _dark_mat, Vector3(-0.12, 0.0, 0.0))  # mag
	_box(_m4_root, Vector3(0.032, 0.12, 0.055), Vector3(0.0, -0.10, 0.13), _dark_mat, Vector3(0.3, 0.0, 0.0))     # grip
	_cyl(_m4_root, 0.02, 0.20, Vector3(0.0, 0.0, 0.32), _dark_mat)                             # buffer tube
	_box(_m4_root, Vector3(0.05, 0.11, 0.14), Vector3(0.0, -0.03, 0.40), _body_mat)            # stock
	_box(_m4_root, Vector3(0.074, 0.084, 0.105), Vector3(0.0, -0.09, 0.15), _hand_mat)
	_box(_m4_root, Vector3(0.08, 0.088, 0.13), Vector3(-0.03, -0.035, -0.28), _hand_mat)


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, axis: int = 2) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = radius
	m.bottom_radius = radius
	m.height = height
	m.radial_segments = 20
	mi.mesh = m
	mi.position = pos
	match axis:
		0:
			mi.rotation.z = PI * 0.5
		2:
			mi.rotation.x = PI * 0.5
	mi.material_override = mat
	parent.add_child(mi)
	return mi


## Recolours the weapon to the selected skin (from the main menu).
func apply_skin(index: int) -> void:
	if _body_mat == null or _accent_mat == null:
		return
	var skin := SkinData.get_skin(index)
	# Body stays dark gunmetal (only lightly tinged by the skin) so it never
	# looks like a toy; the skin's colour drives the metal parts.
	_body_mat.albedo_color = Color(0.07, 0.075, 0.09).lerp(skin["body"], float(skin.get("mix", 0.35)))
	var accent: Color = skin["accent"]
	_accent_mat.albedo_color = accent
	_accent_mat.metallic = float(skin.get("metal", 0.95))
	var glow: float = float(skin["glow"])
	_accent_mat.emission_enabled = glow > 0.0
	_accent_mat.emission = accent
	_accent_mat.emission_energy_multiplier = glow


func _on_weapon_changed(_w_name: String, _a: int, _r: int, _is_melee: bool) -> void:
	var roots := {
		W_AWM: _awm_root, W_KNIFE: _knife_root, W_GLOCK: _glock_root,
		W_DEAGLE: _deagle_root, W_SMG: _smg_root, W_SHOTGUN: _shotgun_root, W_SCOUT: _scout_root,
		W_RIFLE: _ak_root, W_CARBINE: _m4_root, W_NADE: _nade_root,
	}
	for w in roots:
		var root: Node3D = roots[w]
		if root != null:
			root.visible = weapon == w


var _last_weapon := W_KNIFE
var _cam_recoil := 0.0
var _cam_flinch := 0.0
var _lmb_just_pressed := false
var _rmb_just_pressed := false
var _lmb_down := false
var _rmb_as_lmb := false   # macOS turns Ctrl+click into a right click: treat it as a left click


func _on_zoom_changed(level: int) -> void:
	if _viewmodel != null:
		_viewmodel.visible = level == 0


func _input(event: InputEvent) -> void:
	# Touch screens: fingers drive the on-screen controls, not the fake mouse clicks.
	if event.device == InputEvent.DEVICE_ID_EMULATION and Touch.active() != null:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_rel += (event as InputEventMouseMotion).relative
	# ESC / click-to-capture are handled by match.gd. A click that only grabs the
	# mouse back must not also shoot.
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

	# Direct mouse button events for responsive shooting & scoping
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var ctrl := mb.ctrl_pressed or Input.is_physical_key_pressed(KEY_CTRL)
		if not mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT or (mb.button_index == MOUSE_BUTTON_RIGHT and _rmb_as_lmb):
				_lmb_down = false
				_rmb_as_lmb = false
		elif captured:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_lmb_just_pressed = true
				_lmb_down = true
			elif mb.button_index == MOUSE_BUTTON_RIGHT and ctrl:
				_lmb_just_pressed = true
				_lmb_down = true
				_rmb_as_lmb = true
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_rmb_just_pressed = true
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_cycle_slot(1)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_cycle_slot(-1)

	# Radio: Z opens it, then 1-5 sends a command (and does not switch weapons).
	if event is InputEventKey and event.pressed and not event.echo:
		var root := get_tree().current_scene
		var hud_node: Node = root.get_node_or_null("HUD") if root != null else null
		var kc: int = (event as InputEventKey).physical_keycode
		if kc == KEY_Z and hud_node != null:
			hud_node.show_radio(not hud_node.is_radio_open())
			return
		if hud_node != null and hud_node.is_radio_open():
			if kc >= KEY_1 and kc <= KEY_5:
				hud_node.show_radio(false)
				if root.has_method("radio"):
					root.radio(kc - KEY_1, self)
			return
	# CS slots: 1 primary, 2 pistol, 3 knife, 4 grenades (press again to switch grenade).
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: equip(primary())
			KEY_2: equip(secondary())
			KEY_3: equip(W_KNIFE)
			KEY_4: equip(W_NADE)
			KEY_B: _toggle_buy()
			KEY_Q: equip(_last_weapon)
			KEY_G: _throw_req = Nade.HE
			KEY_F: _throw_req = Nade.FLASH
			KEY_V: _throw_req = Nade.SMOKE


## Touch look is applied every rendered frame (not in the physics step), so the
## view follows the finger smoothly even when the frame rate is uneven.
func _process(_delta: float) -> void:
	var tc := Touch.active()
	if tc == null or camera == null or not alive:
		return
	var l: Vector2 = tc.take_look()
	if l == Vector2.ZERO:
		return
	var sens := mouse_sensitivity * float(Meta.sensitivity) * zoom_sensitivity_scale()
	rotation.y -= l.x * sens
	_pitch = clampf(_pitch - l.y * sens, -1.5, 1.5)
	camera.rotation.x = clampf(_pitch + _punch.x * view_frac() + _cam_flinch, -1.55, 1.55)


func _slots() -> Array[int]:
	var out: Array[int] = []
	for w: int in [primary(), secondary(), W_KNIFE, W_NADE]:
		if w >= 0 and owns(w):
			out.append(w)
	return out


func _cycle_slot(step: int) -> void:
	var slots := _slots()
	var i := slots.find(weapon)
	equip(slots[(i + step + slots.size()) % slots.size()])


func _toggle_buy() -> void:
	var root := get_tree().current_scene
	if root != null and root.has_method("toggle_buy_menu"):
		root.toggle_buy_menu()


func _physics_process(delta: float) -> void:
	var tc := Touch.active()
	if tc != null and alive:
		if tc.just("slot1"): equip(primary())
		if tc.just("slot2"): equip(secondary())
		if tc.just("slot3"): equip(W_KNIFE)
		if tc.just("slot4"): equip(W_NADE)
		if tc.just("weapon"): _cycle_slot(1)
		if tc.just("nade"): equip(W_NADE)
		if tc.just("buy"): _toggle_buy()
		if tc.just("reload") and can_reload(): start_reload()
	if tc != null and tc.just("pause"):
		var root := get_tree().current_scene
		if root != null and root.has_method("_pause"):
			root._pause()
	super._physics_process(delta)
	_throw_req = -1
	_lmb_just_pressed = false
	_rmb_just_pressed = false


func _update_aim(delta: float) -> void:
	var sens := mouse_sensitivity * float(Meta.sensitivity) * zoom_sensitivity_scale()
	rotation.y -= _mouse_rel.x * sens
	_pitch = clampf(_pitch - _mouse_rel.y * sens, -1.5, 1.5)
	_mouse_rel = Vector2.ZERO

	# Camera recoil recovery
	_cam_recoil = maxf(_cam_recoil - delta * 5.0, 0.0)
	_cam_flinch = maxf(_cam_flinch - delta * 5.0, 0.0)

	if camera != null:
		# Aim punch from shooting (see Actor._punch) tilts the real view, and since
		# bullets follow the camera the spray pattern is something you can learn and pull down.
		# Rifles: the view only moves by part of the punch (view_frac), the bullets by all of it.
		var vf := view_frac()
		camera.rotation.x = clampf(_pitch + _punch.x * vf + _cam_flinch, -1.55, 1.55)
		camera.rotation.y = _punch.y * vf
		# Screen shake from your own shots and from getting hit.
		_shake = maxf(_shake - delta * 4.0, 0.0)
		var amp := _shake * _shake * (0.3 if Touch.active() != null else 1.0)
		camera.h_offset = randf_range(-1.0, 1.0) * amp * 0.03
		camera.v_offset = randf_range(-1.0, 1.0) * amp * 0.03
		camera.rotation.z = randf_range(-1.0, 1.0) * amp * 0.02 if alive else camera.rotation.z

	# View-model sway & recoil recovery
	_recoil = maxf(_recoil - delta * 6.5, 0.0)
	if _viewmodel != null and _viewmodel.visible:
		_bob_t += delta * (velocity.length() / BASE_SPEED + 0.8)
		var sway := Vector3(sin(_bob_t * 2.2) * 0.005, absf(sin(_bob_t * 4.4)) * 0.004, 0.0)
		_viewmodel.position = sway + Vector3(0.0, 0.0, _recoil)


func fire() -> void:
	super.fire()
	var root := get_tree().current_scene
	if root != null and root.has_node("HUD"):
		root.get_node("HUD").trigger_shot_bloom()

	# View-model kick (the weapon model jerks back); camera recoil is the aim punch.
	match weapon:
		W_AWM: _recoil = 0.14
		W_DEAGLE: _recoil = 0.08
		W_SHOTGUN: _recoil = 0.10
		W_SCOUT: _recoil = 0.09
		W_SMG: _recoil = 0.03
		W_GLOCK: _recoil = 0.04
		W_KNIFE: _recoil = -0.06
		W_RIFLE: _recoil = 0.05
		W_CARBINE: _recoil = 0.04
	match weapon:
		W_AWM: _shake = 1.0
		W_SHOTGUN: _shake = 0.9
		W_DEAGLE, W_SCOUT: _shake = 0.65
		W_RIFLE: _shake = maxf(_shake, 0.5)
		W_CARBINE: _shake = maxf(_shake, 0.42)
		W_SMG: _shake = maxf(_shake, 0.35)
		W_GLOCK: _shake = 0.3


func equip(w: int) -> void:
	if w != weapon:
		_last_weapon = weapon
	super.equip(w)


func _on_damaged(is_head: bool, from_pos: Vector3) -> void:
	_cam_flinch = randf_range(0.04, 0.07) if is_head else randf_range(0.02, 0.035)
	_shake = maxf(_shake, 0.9 if is_head else 0.6)
	var root := get_tree().current_scene
	if root != null and root.has_node("HUD"):
		var hud: Node = root.get_node("HUD")
		hud.flash_damage()
		# Direction indicator: angle of the shooter relative to where we look (0 = ahead).
		var local: Vector3 = global_transform.basis.inverse() * (from_pos - global_position)
		if Vector2(local.x, local.z).length() > 0.1:
			hud.show_damage_dir(atan2(local.x, -local.z))


func _move_input() -> Vector2:
	var v := Vector2.ZERO
	var tc := Touch.active()
	if tc != null:
		v += tc.move
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT) or Input.is_action_pressed("move_right"): v.x += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT) or Input.is_action_pressed("move_left"): v.x -= 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP) or Input.is_action_pressed("move_forward"): v.y += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN) or Input.is_action_pressed("move_back"): v.y -= 1.0
	return v


func _want_jump() -> bool:
	var tc := Touch.active()
	if tc != null and tc.just("jump"):
		return true
	return Input.is_physical_key_pressed(KEY_SPACE) or Input.is_action_pressed("jump")


func _want_crouch() -> bool:
	var tc := Touch.active()
	if tc != null and tc.crouch_on:
		return true
	return Input.is_physical_key_pressed(KEY_CTRL) or Input.is_physical_key_pressed(KEY_C) or Input.is_action_pressed("crouch")


func _want_walk() -> bool:
	# CS: Shift = walk (quiet, accurate).
	return Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_action_pressed("walk")


func _want_scope_toggle() -> bool:
	var tc := Touch.active()
	return _rmb_just_pressed or (tc != null and tc.just("scope"))


var _has_focus := true


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_has_focus = false
		cancel_aim()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_has_focus = true


func _want_fire() -> bool:
	var tc := Touch.active()
	if tc != null:
		var auto := weapon == W_KNIFE or weapon == W_SMG or weapon == W_RIFLE or weapon == W_CARBINE
		return tc.fire_held if auto else tc.just("fire")
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not _has_focus:
		return false
	if weapon == W_KNIFE or weapon == W_SMG or weapon == W_RIFLE or weapon == W_CARBINE:
		return _lmb_down or Input.is_action_pressed("shoot")
	return _lmb_just_pressed or Input.is_action_just_pressed("shoot")


func _want_throw() -> int:
	return _throw_req if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else -1


func add_shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func _on_blinded(duration: float, strength: float) -> void:
	var root := get_tree().current_scene
	if root != null and root.has_node("HUD"):
		root.get_node("HUD").flash_blind(duration, strength)


func _want_reload() -> bool:
	return Input.is_physical_key_pressed(KEY_R) or Input.is_action_just_pressed("reload")


func _want_weapon() -> int:
	return -1


## E = plant / defuse (Bomb mode).
func _want_use() -> bool:
	var tc := Touch.active()
	if tc != null and tc.use_held:
		return true
	return Input.is_physical_key_pressed(KEY_E) or Input.is_action_pressed("use")


## Death cam: drop to the floor and tilt, hide the gun.
func _on_died() -> void:
	if _viewmodel != null:
		_viewmodel.visible = false
	if camera != null:
		# Thrown back from the shot: the view slides away from the killer and drops.
		var push: Vector3 = global_transform.basis.inverse() * last_hit_dir
		push.y = 0.0
		var dist := 1.6 if last_weapon == "AWM" or last_weapon == "SHOTGUN" else 0.8
		var from := global_position + Vector3.UP
		var q := PhysicsRayQueryParameters3D.create(from, from + last_hit_dir * (dist + 0.6))
		q.collision_mask = 1
		q.exclude = _self_rids
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			dist = clampf(from.distance_to(hit["position"]) - 0.6, 0.0, dist)
		var target := camera.position + push.normalized() * dist if push.length() > 0.01 else camera.position
		var tw := camera.create_tween().set_parallel(true)
		tw.tween_property(camera, "position:x", target.x, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(camera, "position:z", target.z, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(camera, "position:y", 0.35, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_property(camera, "rotation:z", 0.6, 0.45)


func _on_respawn() -> void:
	_shake = 0.0
	_cam_recoil = 0.0
	_cam_flinch = 0.0
	if _viewmodel != null:
		_viewmodel.visible = true
	if camera != null:
		camera.current = true
