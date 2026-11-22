-- v0.1: Initial prototype using Solo toggles and Share -> Export Song to Disk
on run
	set destFolder to choose folder with prompt "Select a destination folder for the exported stems:"
	set countResult to display dialog "How many visible tracks are in your project?" default answer "8" buttons {"Cancel", "Start Export"} default button "Start Export"
	if button returned of countResult is "Cancel" then return
	set totalTracks to (text returned of countResult) as integer

	tell application "GarageBand" to activate
	delay 0.4
	tell application "System Events"
		tell process "GarageBand"
			repeat with i from 1 to totalTracks
				if i > 1 then key code 125
				delay 0.2
				keystroke "s"
				delay 0.2
				click menu item "Export Song to Disk..." of menu "Share" of menu bar 1
				delay 1.0
				keystroke return
				delay 2.0
				keystroke "s"
			end repeat
		end tell
	end tell
end run
