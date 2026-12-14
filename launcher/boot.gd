extends Node
## Starts the launcher. A newer launcher (downloaded by the running one, see
## app/self_update.gd) is a resource pack in the user folder: it's loaded over this
## build's files before the main screen opens, so the launcher updates itself without
## reinstalling. A pack that didn't reach "started fine" last time is skipped from then on.
## Keep this file small and never rename it: every launcher ever shipped starts here.

const BUILT_IN := "2.0.0"  ## this exe's own launcher version (keep in step with app/version.gd)
const CFG := "user://boot.cfg"
const MAIN := "res://app/main.tscn"


func _ready() -> void:
	var c := ConfigFile.new()
	if c.load(CFG) == OK:
		var pck := String(c.get_value("boot", "pck", ""))
		var ver := String(c.get_value("boot", "version", ""))
		var failed := String(c.get_value("boot", "failed", ""))
		if pck != "" and pck != failed and FileAccess.file_exists(pck) and newer(ver, BUILT_IN):
			if String(c.get_value("boot", "trying", "")) == pck:
				c.set_value("boot", "failed", pck)  # it never said it started fine: back to the built-in one
				c.set_value("boot", "trying", "")
				c.save(CFG)
			else:
				c.set_value("boot", "trying", pck)
				c.save(CFG)
				if not ProjectSettings.load_resource_pack(pck, true):
					c.set_value("boot", "failed", pck)
					c.save(CFG)
	get_tree().change_scene_to_file.call_deferred(MAIN)


## Is version a newer than b ("1.2.10" > "1.2.9")?
static func newer(a: String, b: String) -> bool:
	var x := a.split(".")
	var y := b.split(".")
	for i in maxi(x.size(), y.size()):
		var p := int(x[i]) if i < x.size() else 0
		var q := int(y[i]) if i < y.size() else 0
		if p != q:
			return p > q
	return false
