
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local ActiveTabIndex       = CB.ActiveTabIndex
local BrowserInput         = CB.BrowserInput
local BuildFeatured        = CB.BuildFeatured
local FEAT                 = CB.FEAT
local FetchPackTypes       = CB.FetchPackTypes
local FetchPacks           = CB.FetchPacks
local LO                   = CB.LO
local LiftAboveSystemLayer = CB.LiftAboveSystemLayer
local REFRESH_SECS         = CB.REFRESH_SECS
local AbandonSearch        = CB.AbandonSearch
local FetchDlBase          = CB.FetchDlBase
local Refresh              = CB.Refresh
local SetRedirect          = CB.SetRedirect
local UP                   = CB.UP
local refs                 = CB.refs
local state                = CB.state

function CB.Screen.Frame()
	local af = Def.ActorFrame{
		Name = "SMOFindContentBrowser",

		ModuleCommand = function(self)
			refs.root = self
			LiftAboveSystemLayer(self, true)
			state.open = true
			state.textEntryOpen = false
			state.blockedReason = nil
			state.selected = nil
			state.zone = "list"
			-- stale UI state from a previous visit must not linger
			state.loadErr = nil
			state.loading = false
			-- a question left open when the browser closed is not asked again;
			-- a yes to downloading outside the library stands for the session
			state.libraryAsk = nil
			state.notice = nil
			state.dlCancelArmed = nil
			if not (state.dlWatch and state.downloads[state.dlWatch]) then
				state.dlWatch = nil
			end
			for key, dl in pairs(state.downloads) do
				if dl.status == "active" then state.dlWatch = key end
			end
			-- a search or year slice belongs to the visit that made it; keeping it
			-- would show those rows under whichever tab happens to be active
			state.localRows = nil
			state.viewYear = nil
			AbandonSearch()
			state.search = ""
			-- converge any search term left by an interrupted text entry
			if state.pendingSearch ~= nil then
				state.search = state.pendingSearch
				state.pendingSearch = nil
				state.lastFetch = nil  -- force the refetch below
			end
			state.blockedReason = LO.BlockedReason()
			state.mode = state.blockedReason and "blocked" or "list"
			if state.mode == "list" then FetchDlBase() end
			if state.mode == "list" and not state.dlWatch and not UP.noticeShown then
				local title, body = UP.InstallerNotice()
				if title then
					state.notice = { title = title, body = body }
					UP.noticeShown = true
				end
			end
			if state.mode == "list" then
				FetchPackTypes()
				local stale = (state.lastFetch == nil) or (GetTimeSinceStart() - state.lastFetch > REFRESH_SECS)
				if stale or #state.packs == 0 then
					state.page = 1
					state.pageOffsets = {}
					state.pageCache = {}
					FetchPacks(1, false)
				end
				local feat = state.featured
				local featStale = (feat.builtAt == nil) or (GetTimeSinceStart() - feat.builtAt > REFRESH_SECS)
				if feat.status == "idle" or feat.mode ~= state.filterMode or featStale then
					BuildFeatured()
				end
				-- the featured grid is where the eye should land first
				if FEAT.Landable() then
					state.zone = "featured"
				elseif #state.packs == 0 then
					state.tabIndex = ActiveTabIndex()
					state.zone = "tabs"
				end
			end

			MESSAGEMAN:Broadcast("SetHeaderText", {Text="Find Content"})

			local screen = SCREENMAN:GetTopScreen()
			if screen then
				-- make sure any engine-driven transition returns to the title
				screen:SetPrevScreenName("ScreenTitleMenu")
				screen:SetNextScreenName("ScreenTitleMenu")
				screen:AddInputCallback(BrowserInput)
				UP.inputScreen, UP.inputCb = screen, BrowserInput
			end
			SetRedirect(true)

			-- Ask after updates on the way in: one manifest fetch, queued
			-- behind the first page fetch so it cannot delay anything drawn.
			UP.Check()

			self:playcommand("SMOArmHeartbeat")
			Refresh()
		end,
	}
	return af
end
