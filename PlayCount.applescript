#!/usr/bin/osascript
-- PlayCount.applescript
--
-- Raises the play count of Apple Music tracks in a way that survives
-- "Sync Library" (iCloud Music Library).
--
-- Writing `played count` directly only changes the local library database;
-- the next cloud sync overwrites it with the server's value. This script
-- instead makes Music register real, completed plays: it mutes Music, starts
-- the track, seeks to just before the end, and waits for Music to count the
-- play. Those plays are recorded the same way as plays you make by
-- listening, so they sync to iCloud and your other devices.
--
-- Because it makes real plays, it can only raise a play count, never lower it.
--
-- Usage: run with no arguments (or from Music's Scripts menu) for a dialog,
-- or see `osascript PlayCount.applescript help`.

property endOffset : 1.0 -- seek to this many seconds before the end of the track
property startTimeout : 30.0 -- seconds to wait for a track to start (streamed tracks buffer)
property finishTimeout : 20.0 -- seconds to wait for Music to count the play after seeking
property pollInterval : 0.1
property maxAttempts : 3
property secondsPerPlayEstimate : 3

on run argv
	try
		if class of argv is not list then set argv to {}
	on error
		set argv to {}
	end try
	if (count of argv) is 0 then return interactiveMode()

	set dryRun to false
	set args to {}
	repeat with a in argv
		set a to a as text
		if a is "--dry-run" or a is "-n" then
			set dryRun to true
		else
			set end of args to a
		end if
	end repeat
	if (count of args) is 0 then return usageText()

	set cmd to item 1 of args
	if cmd is in {"help", "-h", "--help"} then return usageText()

	if cmd is "get" then
		return listTracks(resolveTracks(restOf(args, 2)))
	else if cmd is "set" or cmd is "add" then
		if (count of args) < 2 or not isDigits(item 2 of args) then error "'" & cmd & "' needs a whole number, e.g. `" & cmd & " 25`." number 1001
		set n to (item 2 of args) as integer
		set jobs to {}
		repeat with t in resolveTracks(restOf(args, 3))
			set t to contents of t
			tell application "Music" to set curCount to played count of t
			if cmd is "set" then
				set target to n
			else
				set target to curCount + n
			end if
			set end of jobs to {trk:t, target:target}
		end repeat
		return runJobs(jobs, dryRun)
	else if cmd is "batch" then
		if (count of args) < 2 then error "'batch' needs a file path." number 1001
		return runJobs(readBatchFile(item 2 of args), dryRun)
	else
		error "Unknown command '" & cmd & "'. Try `help`." number 1001
	end if
end run

-- MARK: Interactive (dialog) mode

on interactiveMode()
	tell application "Music"
		activate
		set sel to selection
		if (count of sel) is 0 then
			display alert "No tracks selected" message "Select one or more songs in Music, then run this script again."
			return
		end if
		if (count of sel) is 1 then
			set t to item 1 of sel
			set prompt to (name of t) & " — " & (artist of t) & linefeed & "Current play count: " & (played count of t) & linefeed & linefeed & "Enter the new play count, or +N to add N plays:"
			set defaultAnswer to (played count of t) as text
		else
			set prompt to ((count of sel) as text) & " tracks selected." & linefeed & linefeed & "Enter the new play count for each, or +N to add N plays to each:"
			set defaultAnswer to "+1"
		end if
		set answer to text returned of (display dialog prompt default answer defaultAnswer with title "Set Play Count")
	end tell

	set addMode to answer starts with "+"
	if addMode then set answer to text 2 thru -1 of answer
	if not isDigits(answer) then
		tell application "Music" to display alert "Not a whole number" message "Enter a number like 25 or +3."
		return
	end if
	set n to answer as integer

	set jobs to {}
	repeat with t in sel
		set t to contents of t
		tell application "Music" to set curCount to played count of t
		if addMode then
			set end of jobs to {trk:t, target:curCount + n}
		else
			set end of jobs to {trk:t, target:n}
		end if
	end repeat

	set plan to planJobs(jobs)
	set totalPlays to playsNeeded of plan
	if totalPlays is 0 then
		tell application "Music" to display alert "Nothing to do" message (summaryText of plan)
		return
	end if
	tell application "Music"
		display dialog "This will play " & totalPlays & " track(s) to completion with Music muted (about " & my formatDuration(totalPlays * secondsPerPlayEstimate) & ")." & linefeed & linefeed & "Anything currently playing will be stopped. Don't use Music until it finishes." & linefeed & linefeed & (summaryText of plan) with title "Set Play Count" buttons {"Cancel", "Start"} default button "Start" cancel button "Cancel"
	end tell
	set result_ to runJobs(jobs, false)
	tell application "Music" to display dialog result_ with title "Set Play Count" buttons {"OK"} default button "OK"
end interactiveMode

-- MARK: Core

-- Works out how many plays each job needs. Returns {playsNeeded:, summaryText:, work:}.
on planJobs(jobs)
	set totalPlays to 0
	set lines_ to {}
	set work to {}
	repeat with j in jobs
		set t to trk of j
		set target to target of j
		tell application "Music"
			set curCount to played count of t
			set label to my trackLabel(t)
			set isEnabled to true
			try
				set isEnabled to enabled of t
			end try
		end tell
		if target < curCount then
			set end of lines_ to "SKIP " & label & ": already has " & curCount & " plays; plays can't be removed (target " & target & ")."
		else if target = curCount then
			set end of lines_ to "OK   " & label & ": already at " & curCount & "."
		else if not isEnabled then
			set end of lines_ to "SKIP " & label & ": track is unchecked/disabled in Music, so it can't be played."
		else
			set needed to target - curCount
			set totalPlays to totalPlays + needed
			set end of lines_ to "PLAY " & label & ": " & curCount & " -> " & target & " (+" & needed & ")"
			set end of work to {trk:t, target:target, label:label}
		end if
	end repeat
	return {playsNeeded:totalPlays, summaryText:joinLines(lines_), work:work}
end planJobs

on runJobs(jobs, dryRun)
	set plan to planJobs(jobs)
	set totalPlays to playsNeeded of plan
	log summaryText of plan
	if dryRun then return "Dry run: " & totalPlays & " play(s) needed, about " & formatDuration(totalPlays * secondsPerPlayEstimate) & "."
	if totalPlays is 0 then return "Nothing to do."
	log "Playing " & totalPlays & " time(s), about " & formatDuration(totalPlays * secondsPerPlayEstimate) & ". Music is muted until this finishes."

	tell application "Music"
		set savedVolume to sound volume
		set savedShuffle to shuffle enabled
		set savedRepeat to song repeat
		try
			stop
		end try
		set shuffle enabled to false
		set song repeat to off
		set sound volume to 0
	end tell

	set done to 0
	set failures to {}
	try
		repeat with j in (work of plan)
			set t to trk of j
			repeat
				tell application "Music" to set curCount to played count of t
				if curCount ≥ (target of j) then exit repeat
				if my playOnce(t) then
					set done to done + 1
					log "  " & (label of j) & ": " & (curCount + 1) & "/" & (target of j)
				else
					set end of failures to (label of j) & " (stopped at " & curCount & " of " & (target of j) & ")"
					exit repeat
				end if
			end repeat
		end repeat
	on error errMsg number errNum
		my restorePlayer(savedVolume, savedShuffle, savedRepeat)
		error errMsg number errNum
	end try
	restorePlayer(savedVolume, savedShuffle, savedRepeat)

	set msg to "Registered " & done & " of " & totalPlays & " play(s)."
	if (count of failures) > 0 then
		set msg to msg & linefeed & "Music didn't count a play for:" & linefeed & joinLines(failures) & linefeed & "Try again; if it keeps failing, close the Lyrics panel and make sure the track plays normally."
	end if
	return msg & linefeed & "They'll sync like ordinary plays. To push them now: File > Library > Update Cloud Library."
end runJobs

-- Plays a track through its final second and waits for Music to count it.
-- Returns true once `played count` has gone up by one.
on playOnce(t)
	tell application "Music"
		set countBefore to played count of t
		set pid to persistent ID of t
		set dur to duration of t
		repeat with attempt from 1 to maxAttempts
			play t
			set started to my waitUntilPlaying(pid)
			if started then
				delay 0.3
				if dur > (endOffset + 2) then set player position to (dur - endOffset)
				set waited to 0
				set limit to finishTimeout
				if dur ≤ (endOffset + 2) then set limit to dur + finishTimeout
				repeat while waited < limit
					if (played count of t) > countBefore then
						stop
						return true
					end if
					delay pollInterval
					set waited to waited + pollInterval
				end repeat
			end if
			try
				stop
			end try
			delay 0.5
			if (played count of t) > countBefore then return true
		end repeat
		return false
	end tell
end playOnce

on waitUntilPlaying(pid)
	set waited to 0
	repeat while waited < startTimeout
		tell application "Music"
			try
				if (player state is playing) and (persistent ID of current track is pid) then return true
			end try
		end tell
		delay pollInterval
		set waited to waited + pollInterval
	end repeat
	return false
end waitUntilPlaying

on restorePlayer(savedVolume, savedShuffle, savedRepeat)
	tell application "Music"
		try
			stop
		end try
		try
			set shuffle enabled to savedShuffle
		end try
		try
			set song repeat to savedRepeat
		end try
		set sound volume to savedVolume
	end tell
end restorePlayer

-- MARK: Track lookup

-- With no IDs, uses the tracks selected in Music.
on resolveTracks(pids)
	set found to {}
	tell application "Music"
		if (count of pids) is 0 then
			set found to selection
			if (count of found) is 0 then error "No tracks selected in Music. Select some songs, or pass persistent IDs." number 1002
		else
			repeat with pid in pids
				set end of found to my trackForID(pid as text)
			end repeat
		end if
	end tell
	return found
end resolveTracks

on trackForID(pid)
	-- Music's `whose` match is loose (a string holding several IDs can still
	-- match one), so require exactly 16 hex digits and an exact match.
	if not isPersistentID(pid) then error "'" & pid & "' isn't a persistent ID (16 hex digits)." number 1003
	tell application "Music"
		try
			set t to (first track of library playlist 1 whose persistent ID is pid)
		on error
			error "No track in the library has persistent ID " & pid & "." number 1003
		end try
		if persistent ID of t is not pid then error "No track in the library has persistent ID " & pid & "." number 1003
		return t
	end tell
end trackForID

on isPersistentID(s)
	set s to s as text
	if (count of characters of s) is not 16 then return false
	repeat with c in characters of s
		if c is not in {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F"} then return false
	end repeat
	return true
end isPersistentID

-- `get` output is tab-separated: persistent ID, play count, artist — name.
-- It can be edited and fed straight back to `batch`.
on listTracks(trackList)
	set lines_ to {}
	tell application "Music"
		repeat with t in trackList
			set end of lines_ to (persistent ID of t) & tab & (played count of t) & tab & my trackLabel(t)
		end repeat
	end tell
	return joinLines(lines_)
end listTracks

-- Each line: <persistent ID> <target play count> [anything else ignored]
-- separated by tabs, commas or spaces. Lines starting with # are ignored.
on readBatchFile(p)
	try
		set contents_ to read (POSIX file p) as «class utf8»
	on error
		error "Couldn't read " & p number 1004
	end try
	set jobs to {}
	set lineNo to 0
	repeat with ln in paragraphs of contents_
		set lineNo to lineNo + 1
		set ln to ln as text
		if ln is not "" and ln does not start with "#" then
			set w to words of ln
			if (count of w) ≥ 2 and isDigits(item 2 of w) then
				set end of jobs to {trk:trackForID(item 1 of w), target:(item 2 of w) as integer}
			else
				log "Skipping line " & lineNo & ": " & ln
			end if
		end if
	end repeat
	return jobs
end readBatchFile

-- MARK: Helpers

on trackLabel(t)
	tell application "Music"
		set a to ""
		try
			set a to artist of t
		end try
		if a is "" then return name of t
		return a & " — " & (name of t)
	end tell
end trackLabel

on isDigits(s)
	set s to s as text
	if s is "" then return false
	repeat with c in characters of s
		if c is not in {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9"} then return false
	end repeat
	return true
end isDigits

on restOf(lst, i)
	if (count of lst) < i then return {}
	return items i thru -1 of lst
end restOf

on joinLines(lst)
	set saved to AppleScript's text item delimiters
	set AppleScript's text item delimiters to linefeed
	set s to lst as text
	set AppleScript's text item delimiters to saved
	return s
end joinLines

on formatDuration(secs)
	if secs < 60 then return ((secs as integer) as text) & " sec"
	set mins to (secs + 59) div 60
	if mins < 60 then return (mins as text) & " min"
	return ((mins div 60) as text) & " hr " & ((mins mod 60) as text) & " min"
end formatDuration

on usageText()
	return "Raise Apple Music play counts with real plays, so they survive Sync Library.

Usage:
  PlayCount.applescript                    dialog for the tracks selected in Music
  PlayCount.applescript get [ID...]        list persistent ID, play count, title
  PlayCount.applescript set N [ID...]      raise each track's play count to N
  PlayCount.applescript add N [ID...]      add N plays to each track
  PlayCount.applescript batch FILE         lines of: <persistent ID> <target count>
  Add --dry-run (or -n) to show the plan without playing anything.

With no IDs, the tracks currently selected in Music are used.
Plays can only be added, not removed. Music is muted while it works,
and anything playing is stopped."
end usageText
