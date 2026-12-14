"""Finder settings for dmgbuild, relative to the current staging directory."""

files = ["CantusKit.app"]
symlinks = {"Applications": "/Applications"}
icon = "CantusKit.app/Contents/Resources/AppIcon.icns"
background = "./install.png"
icon_locations = {"CantusKit.app": (140, 153), "Applications": (420, 153)}
window_rect = ((210, 170), (560, 306))
icon_size = 104
text_size = 13
show_icon_preview = True
format = "UDZO"
filesystem = "HFS+"
