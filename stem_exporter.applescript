-- v0.3: Detect Smart Controls drum switches (Kick, Snare, Toms, Hi-Hat, Cymbals, Percussion)
on scanDrumCheckboxes()
	set drumTargets to {"Kick On", "Snare On", "Toms On", "Hi-Hat On", "Cymbals On", "Percussion On"}
	set foundDescs to {}
	tell application "System Events"
		tell process "GarageBand"
			set allElems to entire contents of window 1
			repeat with elemIdx from 1 to (count of allElems)
				set elemObj to item elemIdx of allElems
				try
					if ((role of elemObj) as string) is "AXCheckBox" then
						set dVal to (description of elemObj) as string
						if drumTargets contains dVal then set end of foundDescs to dVal
					end if
				end try
			end repeat
		end tell
	end tell
	return foundDescs
end scanDrumCheckboxes
