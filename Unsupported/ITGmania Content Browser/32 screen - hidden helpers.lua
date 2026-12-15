
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local BROWSER_SCREEN             = CB.BROWSER_SCREEN
local DL                         = CB.DL
local DownloadsActive            = CB.DownloadsActive
local LO                         = CB.LO
local ReclaimInputAfterTextEntry = CB.ReclaimInputAfterTextEntry
local Refresh                    = CB.Refresh
local Snd                        = CB.Snd
local UP                         = CB.UP
local refs                       = CB.refs
local state                      = CB.state

function CB.Screen.HiddenHelpers(af)
	af[#af+1] = Def.Sound{
		InitCommand = function(self) Snd.actor = self end,
	}

	af[#af+1] = Def.Actor{
		InitCommand = function(self) refs.heart = self end,

		SMOArmHeartbeatCommand = function(self)
			self:stoptweening()
			self:queuecommand("SMOHeartbeat")
		end,
		SMOHeartbeatCommand = function(self)
			if state.open and (DownloadsActive() or UP.Busy()
			   or LO.DetailTicking()) then
				-- a download's progress is not reported; it is read off the
				-- disk here (see DL.Measure)
				DL.Measure()
				Refresh()
				self:sleep(0.2):queuecommand("SMOHeartbeat")
			end
		end,
	}

	af[#af+1] = Def.Actor{
		InitCommand = function(self) refs.settle = self end,
		SMOArmSettleCommand = function(self)
			self:stoptweening()
			self:sleep(0.3):queuecommand("SMOSettled")
		end,
		SMOSettledCommand = function(self)
			LO.LevelBegin()
		end,
	}

	-- invisible helper: watches for ScreenTextEntry closing (its own actor,
	-- so nothing else can stoptweening() its polling chain away)
	af[#af+1] = Def.Actor{
		InitCommand = function(self) refs.watcher = self end,

		SMOWatchTextEntryCommand = function(self)
			if not state.textEntryOpen then return end
			local top = SCREENMAN:GetTopScreen()
			if top and top:GetName() == BROWSER_SCREEN then
				ReclaimInputAfterTextEntry()
			else
				self:sleep(0.1):queuecommand("SMOWatchTextEntry")
			end
		end,
	}
end
