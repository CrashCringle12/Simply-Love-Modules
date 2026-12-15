
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local NormalizeName = CB.NormalizeName
local Refresh       = CB.Refresh
local UP            = CB.UP
local UrlEncode     = CB.UrlEncode
local state         = CB.state

local BROWSER_DATA_DIR = "/Save/ITGmaniaContentBrowser/"
local INST_COLS        = 2
local INST_ROWS        = 22   -- packs visible at once: INST_COLS columns of 11
local RAGEFILE_READ    = 1
local RAGEFILE_WRITE   = 6

local Sync = {}

-- SMO's own tag for a pack, lowercased, or nil when it lists nothing
function Sync.Smo(pack)
	if not pack then return nil end
	local det = state.details[pack.id]
	local raw = det and det.stats and det.stats.sync
	if not raw and state.packSync then raw = state.packSync[tostring(pack.id)] end
	raw = raw and tostring(raw):lower() or nil
	if not raw or raw == "" or raw == "n/a" or raw == "none" then return nil end
	return raw
end

-- one line for the info pane of a pack being browsed
function Sync.Line(pack)
	local smo = Sync.Smo(pack)
	if smo == "null" or smo == "0" then return "sync: NULL, per SMO" end
	if smo then return "sync: " .. smo .. ", per SMO" end
	return "sync: not listed"
end

local SYNC_MARK = "Written by the ITGmania Content Browser."

function Sync.OnDisk(dir)
	if not dir then return nil end
	for name in ivalues({"Pack.ini", "pack.ini"}) do
		local path = dir .. name
		if FILEMAN:DoesFileExist(path) then
			local file = RageFileUtil:CreateRageFile()
			local value, ours
			if file:Open(path, RAGEFILE_READ) then
				local body = file:Read()
				file:Close()
				value = body and body:match("[Ss]ync[Oo]ffset%s*=%s*(%w+)")
				ours = body ~= nil and body:find(SYNC_MARK, 1, true) ~= nil
			end
			file:destroy()
			return (value and value:upper() or "?"), name, ours
		end
	end
	return nil
end

function Sync.SinglesFolder(pack)
	local smo = Sync.Smo(pack)
	local which = (smo == "null" or smo == "0") and "NULL" or "ITG"
	return "Content Browser Singles - " .. which .. " Sync"
end

-- how a pack's on-disk sync reads in a list
function Sync.DiskLabel(value, ours)
	local suffix = ours and ", assumed" or ""
	if value == "NULL" then return "sync: NULL" .. suffix end
	if value == "ITG" then return "sync: 9ms (ITG)" .. suffix end
	if value then return "sync: " .. value .. suffix end
	return "no Pack.ini"
end

function Sync.Write(dir, value)
	if not dir then return false, "this pack's folder could not be found" end
	if value ~= "NULL" and value ~= "ITG" then return false, "invalid sync value" end
	local existing, _, ours = Sync.OnDisk(dir)
	if existing and not ours then
		return false, "this pack came with its own Pack.ini"
	end
	local file = RageFileUtil:CreateRageFile()
	local ok = false
	if file:Open(dir .. "Pack.ini", RAGEFILE_WRITE) then
		file:PutLine("[Group]")
		file:PutLine("# " .. SYNC_MARK)
		file:PutLine("# Delete this file to hand the pack back to the machine's")
		file:PutLine("# DefaultSyncOffset preference.")
		file:PutLine("Version=1")
		file:PutLine("SyncOffset=" .. value)
		file:Close()
		ok = true
	end
	file:destroy()
	if not ok then return false, "could not write to the pack folder" end
	return true
end

function Sync.Machine()
	local raw
	if PREFSMAN and PREFSMAN.GetPreference then
		local ok, v = pcall(function() return PREFSMAN:GetPreference("DefaultSyncOffset") end)
		if ok then raw = v end
	end
	if type(raw) == "number" then return (raw == 0) and "NULL" or "ITG" end
	local text = tostring(raw or ""):upper()
	if text:find("NULL", 1, true) then return "NULL" end
	if text:find("ITG", 1, true) then return "ITG" end
	return "ITG"   -- what the engine ships as, if nothing answers
end

function Sync.MachineLabel()
	local m = Sync.Machine()
	return (m == "NULL") and "NULL (0ms)" or "ITG (+9ms)"
end

-- What the engine actually resolved for this pack, read off the Group object it
-- built at load. The real answer, rather than a re-derivation of one.
function Sync.Applied(pack)
	local off = pack and pack.applied
	if off == nil then return nil end
	return (off < -0.004) and "ITG" or "NULL"
end

-- SMO's tag for an installed pack, which carries no id of its own to look up by.
function Sync.SmoFor(pack)
	if not (pack and state.smoByName and state.packSync) then return nil end
	local rec = state.smoByName[NormalizeName(pack.name)]
	local raw = rec and state.packSync[tostring(rec.id)]
	raw = raw and tostring(raw):lower() or nil
	if not raw or raw == "" or raw == "n/a" or raw == "none" then return nil end
	if raw == "null" or raw == "0" then return "NULL" end
	if raw == "itg" then return "ITG" end
	return nil
end

function Sync.Believed(pack)
	if pack and (pack.sync == "ITG" or pack.sync == "NULL") and not pack.syncOurs then
		return pack.sync, "declared"
	end
	local smo = Sync.SmoFor(pack)
	if smo then return smo, "smo" end
	return "ITG", "assumed"
end

-- The value the writer should offer. Legacy packs get ITG, per the above.
function Sync.Suggest(pack)
	return (Sync.Believed(pack))
end

function Sync.Health(pack)
	if not pack then return "warn", "" end
	local applied = Sync.Applied(pack)
	local pinned = (pack.sync == "ITG" or pack.sync == "NULL")

	if pinned then
		if applied and applied ~= pack.sync then
			return "warn", "its Pack.ini says " .. pack.sync .. " - reload songs and it "
				.. "will play as " .. pack.sync
		end
		-- Green: something says what this pack is, and it is playing that way.
		-- Which file said so does not change that, so it is said plainly.
		return "good", pack.syncOurs
			and ("its Pack.ini says " .. pack.sync .. ", written from here")
			or  ("its Pack.ini says " .. pack.sync)
	end

	local believed, how = Sync.Believed(pack)
	local now = applied or Sync.Machine()
	if how == "smo" and believed ~= now then
		return "warn", "SMO lists this pack as " .. believed
			.. ", and yours has no Pack.ini of its own."
	end
	if how == "smo" then
		return "warn", "SMO lists this pack as " .. believed
			.. ", and it plays that way, but it has no Pack.ini to say so"
	end
	return "warn", "no Pack.ini, so it plays at this machine's default (" .. now .. ")"
end

function Sync.HealthColor(health)
	if health == "good" then return 0.40, 0.85, 0.45 end
	-- kept so an older cached verdict cannot fall through to amber unnoticed,
	-- though nothing produces one any more
	if health == "bad" then return 1.00, 0.42, 0.42 end
	return 0.97, 0.78, 0.30
end

function Sync.RowLabel(pack)
	if pack.sync then return "sync " .. pack.sync end
	return "no Pack.ini - using " .. (Sync.Applied(pack) or Sync.Machine())
end

function Sync.Explain()
	return "A pack is either ITG synced -- its charts include the 9ms ITG offset -- "
		.. "or NULL synced, with no offset. A Pack.ini says which. Without one, the "
		.. "pack plays at this machine's default.\n\n"
		.. "Packs made before Pack.ini existed are ITG, so that is what an unknown pack "
		.. "is taken to be here, and what gets written unless you say otherwise.\n\n"
		.. "If you know what a pack really is -- you made it, or you have played it "
		.. "enough to be sure -- set it here. That writes a Pack.ini for the pack, and "
		.. "you can change it again any time."
end

-- /Songs/<Group>/<Song>/  ->  /Songs/<Group>/
local function GroupDirFor(songs)
	if #songs == 0 then return nil end
	local dir = songs[1]:GetSongDir()
	if not dir or dir == "" then return nil end
	local trimmed = dir:gsub("/+$", "")
	local parent = trimmed:match("^(.*)/[^/]+$")
	return parent and (parent .. "/") or nil
end

local webBase
local function WebBase()
	if webBase then return webBase end
	webBase = "https://itgcontent.net"
	local path = BROWSER_DATA_DIR .. "webapp.txt"
	if FILEMAN:DoesFileExist(path) then
		local f = RageFileUtil:CreateRageFile()
		if f:Open(path, RAGEFILE_READ) then
			local line = tostring(f:GetLine() or ""):gsub("%s+$", ""):gsub("/+$", "")
			if line:match("^https?://") then webBase = line end
			f:Close()
		end
		f:destroy()
	end
	return webBase
end

local RELAY_OUT = "unavailable for now - back within a month"
local RELAY_OUT_WHY = "Booster packs, song previews, single songs and pack updates are "
	.. "unavailable for now, and will be back within a month. Whole packs still "
	.. "download as usual."

local function RelayOut(response)
	if type(response) ~= "table" then return false end
	if response.statusCode == 402 then return true end
	if type(response.headers) == "table" then
		for name, value in pairs(response.headers) do
			if tostring(name):lower() == "x-vercel-error" then
				value = tostring(value):upper()
				if value == "DEPLOYMENT_DISABLED" or value == "DEPLOYMENT_PAUSED" then return true end
			end
		end
	end
	return false
end

local DL_HOST = "https://dl.itgcontent.net"
local dlBase          -- what /dl.json said; "" is the relay itself
local dlAsked = false
local dlOverride      -- dl.txt, or the relay a webapp.txt points at; false when neither

local function DlBase()
	if dlOverride == nil then
		dlOverride = false
		local path = BROWSER_DATA_DIR .. "dl.txt"
		if FILEMAN:DoesFileExist(path) then
			local f = RageFileUtil:CreateRageFile()
			if f:Open(path, RAGEFILE_READ) then
				local line = tostring(f:GetLine() or ""):gsub("%s+$", ""):gsub("/+$", "")
				if line:match("^https?://") then dlOverride = line end
				f:Close()
			end
			f:destroy()
		end
		-- a machine running a relay of its own gets everything from it,
		-- unless dl.txt names a download host of its own as well
		if not dlOverride and WebBase() ~= "https://itgcontent.net" then dlOverride = WebBase() end
	end
	if dlOverride then return dlOverride end
	if dlBase ~= nil then return dlBase ~= "" and dlBase or WebBase() end
	if NETWORK:IsUrlAllowed(DL_HOST .. "/") then return DL_HOST end
	return WebBase()
end

local function FetchDlBase()
	if dlAsked then return end
	dlAsked = true
	local url = WebBase() .. "/dl.json"
	if not NETWORK:IsUrlAllowed(url) then return end
	NETWORK:HttpRequest{
		url = url,
		connectTimeout = 10,
		transferTimeout = 15,
		onResponse = function(response)
			if response.error ~= nil or response.statusCode ~= 200 then return end
			local ok, data = pcall(JsonDecode, response.body or "")
			if not (ok and type(data) == "table" and type(data.base) == "string") then return end
			local base = data.base:gsub("/+$", "")
			if base == "" or (base:match("^https?://") and NETWORK:IsUrlAllowed(base .. "/")) then
				dlBase = base
			end
		end,
	}
end

local function DlRequest(path, args)
	local handle = {}
	local function Ask(base, file, again)
		local req = {}
		for k, v in pairs(args) do req[k] = v end
		req.onRetry = nil
		req.url = base .. path
		req.downloadFile = file
		req.onResponse = function(response)
			local cancelled = response.error ~= nil and ToEnumShortString(response.error) == "Cancelled"
			local code = tonumber(response.statusCode) or 0
			local turnedAway = not cancelled and (response.error ~= nil or code == 0 or code >= 500
				or code == 429 or code == 403 or (code >= 300 and code < 400))
			if again and turnedAway then
				local retry = file and ("relay-" .. file) or nil
				if args.onRetry then args.onRetry(retry) end
				handle.request = Ask(WebBase(), retry, false)
				return
			end
			response.file = file
			args.onResponse(response)
		end
		return NETWORK:HttpRequest(req)
	end
	function handle:Cancel()
		if self.request then self.request:Cancel() end
	end
	local base = DlBase()
	handle.request = Ask(base, args.downloadFile, base ~= WebBase())
	return handle
end

local function Upstream(url)
	return url
end

local function TruncateTree(dir, seen)
	local wiped, failed = 0, 0
	seen = seen or {}
	-- A symlinked pack folder could otherwise be walked forever.
	if seen[dir] then return 0, 0 end
	seen[dir] = true

	-- The full listing has the folders in it too, and a folder cannot be opened
	-- as a file: each one used to be counted as a locked file.
	local subdirs = FILEMAN:GetDirListing(dir, true, false)
	local isDir = {}
	for name in ivalues(subdirs) do isDir[name] = true end

	for name in ivalues(FILEMAN:GetDirListing(dir, false, false)) do
		if not isDir[name] then
			local file = RageFileUtil:CreateRageFile()
			if file:Open(dir .. name, RAGEFILE_WRITE) then
				file:Close()
				wiped = wiped + 1
			else
				failed = failed + 1
			end
			file:destroy()
		end
	end

	for name in ivalues(subdirs) do
		local w, f = TruncateTree(dir .. name .. "/", seen)
		wiped, failed = wiped + w, failed + f
	end
	return wiped, failed
end

local DELETED_NOTE = "DELETED INGAME - SAFE TO REMOVE.txt"

local function ForgetCached(group)
	for song in ivalues(SONGMAN:GetSongsInGroup(group) or {}) do
		local s = (song:GetSongDir():gsub("^/", ""):gsub("/$", ""))
		s = s:gsub("[/\192\193\245-\255]", "_")
		local f = RageFileUtil:CreateRageFile()
		if f:Open("/Cache/Songs/" .. s, RAGEFILE_WRITE) then f:Close() end
		f:destroy()
	end
end

local function Stamp()
	return string.format("%04d-%02d-%02d at %02d:%02d",
		Year(), MonthOfYear() + 1, DayOfMonth(), Hour(), Minute())
end

local function WriteNote(dir, lines)
	local f = RageFileUtil:CreateRageFile()
	local ok = f:Open(dir .. DELETED_NOTE, RAGEFILE_WRITE)
	if ok then
		f:Write(table.concat(lines, "\n") .. "\n")
		f:Close()
	end
	f:destroy()
	return ok
end

local function MarkDeleted(dir)
	state.deletedDirs[dir:lower()] = true
	return WriteNote(dir, {
		"DELETED INGAME - SAFE TO REMOVE",
		"",
		"This pack was deleted in game on " .. Stamp() .. ".",
		"Everything in this folder is empty. Delete the whole folder.",
	})
end

local function KeepNote(dir)
	if not (state.deletedDirs[dir:lower()] or FILEMAN:DoesFileExist(dir .. DELETED_NOTE)) then
		return
	end
	state.deletedDirs[dir:lower()] = nil
	local group = dir:match("^/Songs/(.-)/$")
	if group then ForgetCached(group) end
	state.reloadFull = true
	WriteNote(dir, {
		"IN USE - KEEP THIS FOLDER",
		"",
		"Songs were downloaded into this folder again on " .. Stamp() .. ".",
		"It is in use: do not delete it, whatever this file is called.",
	})
end

local function InLibrary(name)
	if not (name and SONGMAN:DoesSongGroupExist(name)) then return false end
	if state.deletedDirs[("/Songs/" .. name .. "/"):lower()] then return false end
	for song in ivalues(SONGMAN:GetSongsInGroup(name) or {}) do
		if #song:GetAllSteps() > 0 then return true end
	end
	return false
end

local function DeletePack(pack, cb)
	if not pack or type(pack.name) ~= "string" or pack.name == ""
		or pack.name == "." or pack.name == ".." or pack.name:find("[/\\:]") then
		cb(false, "invalid pack folder")
		return
	end
	local dir = "/Songs/" .. pack.name .. "/"
	if not FILEMAN:DoesFileExist(dir) then
		cb(false, "that pack is not in /Songs")
		return
	end

	state.autoSync[NormalizeName(pack.name)] = nil
	state.removing = pack.name
	Refresh()

	ForgetCached(pack.name)
	local wiped, failed = TruncateTree(dir)
	state.removing = nil

	if wiped == 0 then
		cb(false, failed > 0 and "none of the pack's files could be written"
			or "that pack folder was already empty")
		return
	end
	MarkDeleted(dir)

	-- The group goes from the wheel on the next reload, which the browser
	-- already offers on the way out; say so rather than implying it is gone.
	state.needsReload = true
	if failed > 0 then
		cb(true, "emptied " .. wiped .. " files; " .. failed .. " were locked")
	else
		cb(true, nil)
	end
end

CB.BROWSER_DATA_DIR = BROWSER_DATA_DIR
CB.Upstream         = Upstream
CB.DeletePack       = DeletePack
CB.DlBase           = DlBase
CB.DlRequest        = DlRequest
CB.FetchDlBase      = FetchDlBase
CB.GroupDirFor      = GroupDirFor
CB.InLibrary        = InLibrary
CB.KeepNote         = KeepNote
CB.INST_COLS        = INST_COLS
CB.INST_ROWS        = INST_ROWS
CB.RAGEFILE_READ    = RAGEFILE_READ
CB.RAGEFILE_WRITE   = RAGEFILE_WRITE
CB.RELAY_OUT        = RELAY_OUT
CB.RELAY_OUT_WHY    = RELAY_OUT_WHY
CB.RelayOut         = RelayOut
CB.Sync             = Sync
CB.WebBase          = WebBase
