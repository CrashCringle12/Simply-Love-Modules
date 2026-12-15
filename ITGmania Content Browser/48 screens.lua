
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local BROWSER_SCREEN = CB.BROWSER_SCREEN
local BrowserActor   = CB.BrowserActor
local TitleActor     = CB.TitleActor
local state          = CB.state

local t = {}

t["ScreenTitleMenu"] = TitleActor()
t[BROWSER_SCREEN]    = BrowserActor()

-- when we send the player to the differential song reload, make sure it
-- returns to the title menu instead of ScreenSelectMusic
t["ScreenReloadSongsSSM"] = Def.Actor{
	ModuleCommand = function(self)
		state.reloadPacks, state.reloadSongs = 0, 0
		state.needsReload = state.reloadGone > 0 or state.reloadFull
		if state.reloadForUs then
			state.reloadForUs = false
			local screen = SCREENMAN:GetTopScreen()
			if screen then
				screen:SetNextScreenName("ScreenTitleMenu")
			end
		end
	end,
}

t["ScreenReloadSongs"] = Def.Actor{
	ModuleCommand = function(self)
		state.needsReload, state.reloadFull = false, false
		state.reloadPacks, state.reloadSongs, state.reloadGone = 0, 0, 0
	end,
}

return t
