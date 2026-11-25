-- v0.2: Target Share menu bar item and navigate destination via Go to Folder
on run
	set destFolder to choose folder with prompt "Select a destination folder for the exported stems:"
	set destPath to POSIX path of destFolder
	set countResult to display dialog "How many visible tracks are in your project?" default answer "8" buttons {"Cancel", "Start Export"} default button "Start Export"
	if button returned of countResult is "Cancel" then return
	set totalTracks to (text returned of countResult) as integer

	tell application "GarageBand" to activate
	delay 0.4
	tell application "System Events"
		tell process "GarageBand"
			set shareBarItem to menu bar item "Share" of menu bar 1
			repeat with i from 1 to totalTracks
				if i > 1 then key code 125
				delay 0.2
				keystroke "s"
				delay 0.2
				click shareBarItem
				delay 0.2
				set exportItem to first menu item of (menu 1 of shareBarItem) whose name contains "Export Song to Disk"
				click exportItem
				delay 1.0
				keystroke "g" using {command down, shift down}
				delay 0.3
				keystroke destPath
				keystroke return
				delay 0.3
				keystroke "0" & i & "_Stem"
				keystroke return
				delay 2.0
				keystroke "s"
			end repeat
		end tell
	end tell
end run
