
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local DL                   = CB.DL
local LEVEL                = CB.LEVEL
local LiftAboveSystemLayer = CB.LiftAboveSystemLayer
local Refresh              = CB.Refresh
local RunSearch            = CB.RunSearch
local SetRedirect          = CB.SetRedirect
local Snd                  = CB.Snd
local Trouble              = CB.Trouble
local UP                   = CB.UP
local UrlAllowed           = CB.UrlAllowed
local refs                 = CB.refs
local state                = CB.state

local function HttpIsEnabled()
	local value = PREFSMAN:GetPreference("HttpEnabled")
	return value == true or value == 1
end

-- Why the browser cannot go online, or nil when it can.
local function NetworkBlockedReason()
	if UrlAllowed() then return nil end
	-- what is wrong, in a line; the dialog that shows it says how to fix it
	if not HttpIsEnabled() then
		return "Internet access is turned off for this game."
	end
	return "Allow stepmaniaonline.net in the operator menu's Network Permissions."
end

local function LeaveBrowser(destination)
	LEVEL.SaveVerdicts()
	-- put the credits back where the rest of the theme expects them
	if refs.root then LiftAboveSystemLayer(refs.root, false) end
	Snd.Stop(true)
	state.open = false
	SetRedirect(false)
	SCREENMAN:SetNewScreen(destination or "ScreenTitleMenu")
end

-- called (from the watcher poll, or defensively from BrowserInput) once the
-- ScreenTextEntry search prompt has closed and our screen is on top again
local function ReclaimInputAfterTextEntry()
	if not state.textEntryOpen then return end
	state.textEntryOpen = false
	SetRedirect(true)
	-- a prompt that is not the search: whatever asked for it gets the answer
	if state.pendingPrompt then
		local prompt = state.pendingPrompt
		state.pendingPrompt = nil
		if prompt.answer ~= nil then prompt.apply(prompt.answer) end
		Refresh()
		return
	end
	if state.pendingSearch ~= nil then
		state.search = state.pendingSearch
		state.pendingSearch = nil
		state.cursor = 1
		state.page = 1
		state.pageOffsets = {}
		state.pageCache = {}
		state.zone = "list"  -- search results live in the list
		RunSearch(state.search)
	end
	Refresh()
end

local function OpenSearchPrompt()
	state.pendingSearch = nil  -- a prompt session only commits its own OnOK
	state.pendingPrompt = nil
	state.textEntryOpen = true
	Refresh()  -- hides the browser UI so ScreenTextEntry is visible
	-- note: input redirection is per screen-stack entry, so the pushed
	-- ScreenTextEntry receives input normally while our screen stays blocked
	SCREENMAN:AddNewScreenToTop("ScreenTextEntry")
	SCREENMAN:GetTopScreen():Load({
		Question = "Search by pack name, chart author or song\n(leave empty to browse newest packs)",
		InitialAnswer = state.search or "",
		MaxInputLength = 64,
		OnOK = function(answer)
			state.pendingSearch = answer or ""
		end,
	})
	-- watch for the text entry closing (OK or cancel)
	if refs.watcher then refs.watcher:queuecommand("SMOWatchTextEntry") end
end

local function OpenTextPrompt(question, initial, maxLength, apply)
	state.pendingSearch = nil
	state.pendingPrompt = { apply = apply }
	state.textEntryOpen = true
	Refresh()
	SCREENMAN:AddNewScreenToTop("ScreenTextEntry")
	SCREENMAN:GetTopScreen():Load({
		Question = question,
		InitialAnswer = initial or "",
		MaxInputLength = maxLength or 64,
		OnOK = function(answer)
			if state.pendingPrompt then state.pendingPrompt.answer = answer or "" end
		end,
	})
	if refs.watcher then refs.watcher:queuecommand("SMOWatchTextEntry") end
end

-- Something newer exists and pressing the button can deliver it.
function UP.Available()
	local u = UP.state
	return u ~= nil and u.available == true and u.inGame == true
end

-- Something newer exists but needs the installer run -- a release that wants a
-- newer helper, say. Worth saying; not worth a button that cannot finish.
function UP.Blocked()
	local u = UP.state
	return u ~= nil and u.available == true and u.inGame ~= true
end

function UP.Latest()
	return tostring((UP.state and UP.state.latest) or "")
end

-- An update is being installed right now.
function UP.Busy()
	return UP.job ~= nil and UP.job.done ~= true
end

function UP.InstallerNotice()
	return nil
end

UP.MANIFEST = "https://raw.githubusercontent.com/GRosewood/itgmania-content-browser/main/update.json"

-- is b a newer dotted version than a?
local function Newer(b, a)
	local function parts(v)
		local out = {}
		for n in tostring(v or ""):gmatch("%d+") do out[#out+1] = tonumber(n) end
		return out
	end
	local pb, pa = parts(b), parts(a)
	for i = 1, math.max(#pb, #pa) do
		local x, y = pb[i] or 0, pa[i] or 0
		if x ~= y then return x > y end
	end
	return false
end

-- Ask once a session: one manifest fetch, and the answer shaped the way the
-- rest of the browser has always read it.
function UP.Check()
	if UP.asked or state.retired then return end
	if not NETWORK:IsUrlAllowed(UP.MANIFEST) then return end

	UP.asked = true
	NETWORK:HttpRequest{
		url = UP.MANIFEST,
		connectTimeout = 5,
		transferTimeout = 25,
		onResponse = function(response)
			if state.retired or response.error ~= nil then return end
			if response.statusCode ~= 200 then return end
			local ok, man = pcall(JsonDecode, response.body or "")
			if not ok or type(man) ~= "table" or type(man.version) ~= "string" then return end
			UP.manifest = man
			local mod = type(man.module) == "table" and man.module or {}
			local available = Newer(man.version, UP.VERSION)
			local inGame = type(mod.url) == "string" and mod.url ~= ""
				and type(mod.sha256) == "string" and mod.sha256 ~= ""
				and NETWORK:IsUrlAllowed(mod.url)
			UP.state = {
				current   = UP.VERSION,
				latest    = man.version,
				notes     = tostring(man.notes or ""),
				available = available,
				inGame    = available and inGame or false,
				reason    = (available and not inGame) and "check the module browser for this update" or nil,
			}
			Refresh()
		end,
	}
end

-- Begin. The game does the whole job itself: the archive to /Downloads, the
-- checksum against the manifest, and Unzip over the module's own folder.
function UP.Start()
	local man = UP.manifest
	local mod = man and type(man.module) == "table" and man.module or nil
	if not (mod and mod.url and NETWORK:IsUrlAllowed(mod.url)) then return false end

	UP.job = { phase = "downloading", pct = 0 }
	local zipname = "cb-update.zip"
	NETWORK:HttpRequest{
		url = mod.url,
		downloadFile = zipname,
		connectTimeout = 10,
		onProgress = function(current, total)
			if total and total > 0 then
				UP.job = { phase = "downloading", pct = current / total }
			end
		end,
		onResponse = function(response)
			if state.retired then return end
			if response.error ~= nil or response.statusCode ~= 200 then
				UP.job = { phase = "error", done = true, pct = -1,
					error = Trouble(response, "module update") }
				Refresh()
				return
			end

			local zip = "/Downloads/" .. zipname
			local sum = CRYPTMAN:SHA256File(zip)
			local hex
			if type(sum) == "string" and #sum == 32 then
				local parts = {}
				for i = 1, #sum do
					parts[i] = string.format("%02x", sum:byte(i))
				end
				hex = table.concat(parts)
			end
			if not hex or hex ~= tostring(mod.sha256):lower() then
				UP.job = { phase = "error", done = true, pct = -1,
					error = "the download was damaged" }
				Refresh()
				return
			end

			UP.job = { phase = "writing", pct = -1 }
			if not CB.InstallUpdate(zip) then
				UP.job = { phase = "error", done = true, pct = -1, error = "the new version couldn't be saved" }
				Refresh()
				return
			end

			UP.job = { phase = "done", done = true, pct = 1,
				version = UP.state and UP.state.latest or nil }
			-- The new files are on disk. This is the one place they can be
			-- picked up -- see UP.Reload for why it has to be here.
			UP.Reload()
		end,
	}
	return true
end

function UP.Reload()
	state.retired = true

	if UP.inputScreen and UP.inputCb then
		pcall(function() UP.inputScreen:RemoveInputCallback(UP.inputCb) end)
	end
	if UP.titleScreen and UP.titleCb then
		pcall(function() UP.titleScreen:RemoveInputCallback(UP.titleCb) end)
	end

	-- and everything the browser did to the screen while it was open is undone
	-- here, because the new module will do it again from scratch
	if state.fetchReq then pcall(function() state.fetchReq:Cancel() end) end
	state.fetchReq = nil
	pcall(function() Snd.Stop(true) end)
	if refs.root then pcall(LiftAboveSystemLayer, refs.root, false) end
	state.open = false
	SetRedirect(false)

	-- the theme's directory listing still describes what was there before
	THEME:ReloadMetrics()
	SCREENMAN:ReloadOverlayScreens()
	MESSAGEMAN:Broadcast("ScreenChanged")
end

CB.LeaveBrowser               = LeaveBrowser
CB.NetworkBlockedReason       = NetworkBlockedReason
CB.OpenSearchPrompt           = OpenSearchPrompt
CB.OpenTextPrompt             = OpenTextPrompt
CB.ReclaimInputAfterTextEntry = ReclaimInputAfterTextEntry
