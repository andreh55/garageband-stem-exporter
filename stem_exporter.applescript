-- v0.4: Verified AXPress and center-coordinate clicks to prevent track and drum piece layering
on setCheckboxVerified(chkObj, targetInt)
	tell application "System Events"
		tell process "GarageBand"
			try
				if ((value of chkObj) as integer) = targetInt then return true
				perform action "AXPress" of chkObj
			end try
		end tell
	end tell
	delay 0.06
	tell application "System Events"
		tell process "GarageBand"
			try
				if ((value of chkObj) as integer) = targetInt then return true
				set {xPos, yPos} to position of chkObj
				set {wSize, hSize} to size of chkObj
				click at {(xPos as integer) + ((wSize as integer) div 2), (yPos as integer) + ((hSize as integer) div 2)}
			end try
		end tell
	end tell
end setCheckboxVerified
