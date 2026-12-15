
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local BROWSER_DATA_DIR = CB.BROWSER_DATA_DIR
local DL               = CB.DL
local DlRequest        = CB.DlRequest
local InLibrary        = CB.InLibrary
local KeepNote         = CB.KeepNote
local LO               = CB.LO
local PlaySfx          = CB.PlaySfx
local Toast            = CB.Toast
local UrlEncode        = CB.UrlEncode
local WebBase          = CB.WebBase
local refs             = CB.refs
local NormalizeName    = CB.NormalizeName
local PATCH            = CB.PATCH
local Refresh          = CB.Refresh
local RAGEFILE_READ    = CB.RAGEFILE_READ
local RAGEFILE_WRITE   = CB.RAGEFILE_WRITE
local RELAY_OUT_WHY    = CB.RELAY_OUT_WHY
local RelayOut         = CB.RelayOut
local SMO_BASE         = CB.SMO_BASE
local ScanInstalled    = CB.ScanInstalled
local Sync             = CB.Sync
local Trim             = CB.Trim
local Trouble          = CB.Trouble
local state            = CB.state

-- The folders one preference lists, in the order the engine mounts them.
local function PrefDirs(name)
	local dirs = {}
	local ok, value = pcall(PREFSMAN.GetPreference, PREFSMAN, name)
	if not (ok and type(value) == "string") then return dirs end
	for dir in value:gmatch("[^,]+") do
		dir = Trim(dir)
		if dir ~= "" then dirs[#dirs+1] = dir end
	end
	return dirs
end

function DL.ReadOnlyLibrary()
	if #PrefDirs("AdditionalSongFoldersWritable") > 0 then return nil end
	local ro = PrefDirs("AdditionalSongFoldersReadOnly")
	if #ro == 0 then return nil end
	local trees = PrefDirs("AdditionalFoldersWritable")
	return { dir = ro[#ro], instead = trees[#trees] and (trees[#trees] .. "/Songs") or nil }
end

-- Where a pack goes when the library will not take it, in words for a toast.
function DL.InsteadWords(lib)
	return (lib and lib.instead) or "the game's own Songs folder"
end

function DL.InstallerRecord()
	local rec = {}
	local f = RageFileUtil:CreateRageFile()
	if f:Open(BROWSER_DATA_DIR .. "installer.txt", RAGEFILE_READ) then
		local body = f:Read() or ""
		f:Close()
		for line in body:gmatch("[^\r\n]+") do
			local key, value = line:match("^%s*(%S+)%s+(.-)%s*$")
			if key then rec[key] = value end
		end
	end
	f:destroy()
	return rec
end

function DL.Gate(pack, song)
	local lib = DL.ReadOnlyLibrary()
	if not lib then return true, nil end
	if state.libraryOk then return true, lib end
	if DL.InstallerRecord()["songs-drive"] == "read-only" then return true, lib end
	state.libraryAsk = { pack = pack, song = song, dir = lib.dir, instead = lib.instead }
	return false, lib
end

-- RageFile:Seek takes an int, and Unzip reads a zip through the same call,
-- so a zip this big could not have been unpacked at all.
local ZIP_MOST = 2147483646

local function ReadZipIndex(f)
	local function Number(at, n)
		if at then f:Seek(at) end
		local value, scale = 0, 1
		for _ = 1, n do
			local s = f:ReadBytes(1)
			if s ~= "" then value = value + s:byte() * scale end
			scale = scale * 256
		end
		return value
	end
	-- whether there is a byte at offset n
	local function Has(n)
		f:Seek(n)
		f:ReadBytes(1)
		return not f:AtEOF()
	end

	-- where the file ends, to the byte: gallop up from the start, then halve
	local lo, hi = 0, 1
	while Has(hi) do
		if hi >= ZIP_MOST then return nil end
		lo, hi = hi + 1, math.min(hi * 2, ZIP_MOST)
	end
	while lo < hi do
		local mid = math.floor((lo + hi) / 2)
		if Has(mid) then lo = mid + 1 else hi = mid end
	end
	local size = lo
	if size < 22 then return nil end

	local tail = size - 22
	f:Seek(tail)
	if f:ReadBytes(4) ~= "PK\5\6" then
		local from, seen, window = math.max(0, size - 22 - 65535), {}, ""
		f:Seek(from)
		for at = from, size - 19 do
			local s = f:ReadBytes(1)
			window = (window .. ((s ~= "") and s or "\0")):sub(-4)
			if window == "PK\5\6" then seen[#seen+1] = at - 3 end
		end
		tail = nil
		for i = #seen, 1, -1 do
			if seen[i] + 22 + Number(seen[i] + 20, 2) == size then
				tail = seen[i]
				break
			end
		end
		if not tail then return nil end
	end
	local count = Number(tail + 10, 2)
	local length = Number(tail + 12, 4)
	local start = Number(tail + 16, 4)
	-- a zip64 archive keeps the real numbers in a record of their own
	if count == 0xFFFF or length == 0xFFFFFFFF or start == 0xFFFFFFFF then
		if tail < 20 then return nil end
		f:Seek(tail - 20)
		if f:ReadBytes(4) ~= "PK\6\7" then return nil end
		local record = Number(tail - 12, 8)
		f:Seek(record)
		if f:ReadBytes(4) ~= "PK\6\6" then return nil end
		count = Number(record + 32, 8)
		length = Number(record + 40, 8)
		start = Number(record + 48, 8)
	end
	if start + length > size then return nil end

	local files = {}
	f:Seek(start)
	for _ = 1, count do
		if f:ReadBytes(4) ~= "PK\1\2" then return nil end
		f:ReadBytes(20)                 -- versions, flags, method, time, crc, packed size
		local bytes = Number(nil, 4)    -- its size unpacked
		local nameLength = Number(nil, 2)
		local more = Number(nil, 2) + Number(nil, 2)   -- extra fields, comment
		f:ReadBytes(4)                  -- disk, internal attributes
		local attributes = Number(nil, 4)
		f:ReadBytes(4)                  -- where its data starts
		local name = f:ReadBytes(nameLength)
		if more > 0 then f:ReadBytes(more) end
		local folder = name:sub(-1) == "/" or math.floor(attributes / 16) % 2 == 1
		if not folder then files[#files+1] = { name = name, bytes = bytes } end
	end
	return files
end

-- The zip at path's files, as ReadZipIndex has them, or nil.
local function ZipIndex(path)
	local f = RageFileUtil:CreateRageFile()
	if not f:Open(path, RAGEFILE_READ) then
		f:destroy()
		return nil
	end
	local ok, files = pcall(ReadZipIndex, f)
	f:Close()
	f:destroy()
	return ok and files or nil
end

local function OnDisk(path, bytes)
	local f = RageFileUtil:CreateRageFile()
	local there = f:Open(path, RAGEFILE_READ)
	if there then
		if bytes > 0 then
			f:ReadBytes(1)
			there = not f:AtEOF()
		end
		f:Close()
	end
	f:destroy()
	return there
end

local SIMFILE = { ssc = true, sm = true, sma = true, dwi = true }

local function SongsLanded(zip, into)
	local files = ZipIndex(zip)
	if not files then return nil end
	local songs, order = {}, {}
	for file in ivalues(files) do
		local song, rest = file.name:match("^([^/]+/[^/]+)/(.+)$")
		if song then
			local s = songs[song]
			if not s then
				s = { files = {} }
				songs[song] = s
				order[#order+1] = song
			end
			s.files[#s.files+1] = file
			local ext = rest:match("^[^/]+%.(%w+)$")
			if ext and SIMFILE[ext:lower()] then s.simfile = true end
		end
	end
	local landed, total = 0, 0
	for song in ivalues(order) do
		local s = songs[song]
		if s.simfile then
			total = total + 1
			local whole = true
			for file in ivalues(s.files) do
				if not OnDisk(into .. file.name, file.bytes) then
					whole = false
					break
				end
			end
			if whole then landed = landed + 1 end
		end
	end
	return landed, total
end

local function EngineDownload(pack, dl)
	local uuid = "dl"
	if CRYPTMAN and CRYPTMAN.GenerateRandomUUID then
		uuid = CRYPTMAN:GenerateRandomUUID()
	else
		uuid = tostring(math.floor(GetTimeSinceStart()*1000))
	end
	local zipfile = "smo_" .. uuid .. ".zip"

	local before = {}
	for dir in ivalues(FILEMAN:GetDirListing("/Songs/", true, false)) do
		before[dir] = true
	end

	-- what the answer means for the pack; the progress window hears after
	local function Settle(response)
		if response.error ~= nil then
			if ToEnumShortString(response.error) == "Cancelled" then
				state.downloads[pack.id] = nil
				return
			end
			dl.status = "error"
			dl.msg = Trouble(response, "pack download")
			Refresh()
			return
		end
		if response.statusCode ~= 200 then
			dl.status = "error"
			dl.msg = Trouble(response, "pack download")
			Refresh()
			return
		end
		local contentType = ""
		if response.headers then
			contentType = response.headers["Content-Type"] or response.headers["content-type"] or ""
		end
		if not contentType:find("zip") then
			dl.status = "error"
			dl.msg = "the download wasn't a pack - try again later"
			Refresh()
			return
		end

		dl.status = "installing"
		local zip = "/Downloads/" .. zipfile
		local unpacked = FILEMAN:Unzip(zip, "/Songs/", 0)
		-- a pack Unzip gave up on partway is installed if its songs made it
		local landed, total
		if not unpacked then
			landed, total = SongsLanded(zip, "/Songs/")
			Trace("[Content Browser] " .. pack.name .. " stopped unpacking partway: "
				.. (landed and (landed .. " of " .. total .. " songs are in")
					or "its file list couldn't be read"))
		end
		if unpacked or (landed or 0) > 0 then
			local groups = {}
			for dir in ivalues(FILEMAN:GetDirListing("/Songs/", true, false)) do
				if not before[dir] then groups[#groups+1] = dir end
			end
			if not unpacked then
				if landed < total then
					dl.shortfall = "installed " .. landed .. " of its " .. total .. " songs"
					dl.note = "Installed " .. landed .. " of " .. total .. " songs from "
						.. pack.name .. " - reload songs when you leave to play them"
				else
					dl.shortfall = "installed, but some extra files couldn't be saved"
					dl.note = "Installed " .. pack.name .. ", but some extra files couldn't"
						.. " be saved - reload songs when you leave to play it"
				end
			end
			-- a pack downloaded again lands in the folder its deletion emptied
			KeepNote("/Songs/" .. pack.name .. "/")
			dl.status = "done"
			dl.finishedAt = GetTimeSinceStart()
			dl.groups = groups
			state.needsReload = true
			state.reloadPacks = state.reloadPacks + 1
			DL.Remember(pack.name)
			state.autoSync[NormalizeName(pack.name)] =
				(pack.date ~= nil and pack.date ~= "") and pack.date or "installed"
			if not state.open then
				SCREENMAN:SystemMessage(dl.note
					or ("Pack installed: " .. pack.name .. " (reload songs to play)"))
			end
		else
			dl.status = "error"
			dl.msg = "it couldn't be installed"
		end
		Refresh()
	end

	-- no onProgress: DL.Measure reads how far it has got off the disk
	dl.file = "/Downloads/" .. zipfile
	dl.request = NETWORK:HttpRequest{
		url = SMO_BASE .. "/download/pack/" .. pack.id .. "/",
		downloadFile = zipfile,
		connectTimeout = 15,
		onResponse = function(response)
			dl.request = nil
			Settle(response)
			DL.Landed(pack.id)
		end,
	}
end

-- Start a download, unless one for this pack is already going or it is
-- already installed.
local function StartDownload(pack)
	if state.downloads[pack.id] and state.downloads[pack.id].status ~= "error" then
		return
	end
	-- already on disk: removing it is the only way to ask for it again
	if InLibrary(pack.name) then
		return
	end

	local dl = { status="active", cur=0, total=pack.bytes or 0, name=pack.name }
	state.downloads[pack.id] = dl
	-- queue order, so the header strip does not reshuffle itself every frame
	local queued = false
	for id in ivalues(state.dlOrder) do
		if id == pack.id then queued = true end
	end
	if not queued then state.dlOrder[#state.dlOrder+1] = pack.id end

	EngineDownload(pack, dl)
end

-- true once a completed download's new group is actually loaded in SONGMAN
-- (i.e. a song reload has happened since it was installed)
local function DownloadLoaded(dl)
	if not (dl and dl.groups) then return false end
	for group in ivalues(dl.groups) do
		if InLibrary(group) then return true end
	end
	return false
end

local function DownloadsActive()
	for _, dl in pairs(state.downloads) do
		if dl.status == "active" or dl.status == "installing" then return true end
	end
	return false
end

-- How much of the file at path is on disk, to within 16 KB, or nil when it
-- cannot be opened. known is a size it has already reached.
local function BytesOnDisk(path, known)
	local f = RageFileUtil:CreateRageFile()
	if not f:Open(path, RAGEFILE_READ) then
		f:destroy()
		return nil
	end
	-- whether there is a byte at offset n
	local function Has(n)
		f:Seek(n)
		f:ReadBytes(1)
		return not f:AtEOF()
	end
	local MOST = 2147483646   -- Seek takes an int
	local lo, step = math.max(0, known or 0), 262144
	local hi = math.min(lo + step, MOST)
	while hi < MOST and Has(hi) do
		lo, step = hi + 1, step * 2
		hi = math.min(lo + step, MOST)
	end
	while hi - lo > 16384 do
		local mid = math.floor((lo + hi) / 2)
		if Has(mid) then lo = mid + 1 else hi = mid end
	end
	f:Close()
	f:destroy()
	return lo
end

-- Bring each running download's count up to date. The heartbeat calls this,
-- five times a second while the browser is open.
function DL.Measure()
	for _, dl in pairs(state.downloads) do
		if dl.status == "active" and dl.file then
			-- a download made of several files in turn (a booster's songs)
			-- counts the ones already in as fileBase, and this one on top
			local base = dl.fileBase or 0
			local got = BytesOnDisk(dl.file, (dl.cur or 0) - base)
			if got and base + got > (dl.cur or 0) then
				got = base + got
				dl.cur = got
				-- SMO's listed size was wrong if the file has outgrown it,
				-- and a bar stuck full would be wrong too
				if (dl.total or 0) > 0 and got > dl.total then dl.total = 0 end
			end
		end
	end
end

-- Put up the window for a download. into, when given, is where it lands, for
-- saying so when that is not the usual place.
function DL.Watch(key, into)
	local dl = state.downloads[key]
	if not dl then return end
	if into then dl.into = into end
	state.dlWatch = key
	state.dlCancelArmed = nil
	if refs.heart then refs.heart:playcommand("SMOArmHeartbeat") end
	Refresh()
end

-- A watched download's answer has been dealt with. Installed or cancelled, the
-- window goes; a failure stays up, saying why, until the player puts it away.
function DL.Landed(key)
	if state.dlWatch ~= key then return end
	local dl = state.downloads[key]
	if not dl or dl.status == "done" then
		state.dlWatch, state.dlCancelArmed = nil, nil
	end
	if dl and dl.status == "done" then
		if dl.patch then
			Toast(dl.note or ("Updated " .. dl.name))
		elseif dl.single then
			Toast("Added " .. dl.name .. " - reload songs when you leave to play it")
		else
			Toast(dl.note or ("Installed " .. dl.name .. " - reload songs when you leave to play it"))
		end
	end
	Refresh()
end

-- Stop the watched download. The engine answers it as cancelled, and
-- DL.Landed takes the window down then.
function DL.CancelWatched()
	local dl = state.dlWatch and state.downloads[state.dlWatch]
	if not (dl and dl.status == "active") then return end
	dl.cancelling = true
	if dl.request then dl.request:Cancel() end
	Refresh()
end

function DL.StartSong(pack, song)
	local title = type(song) == "table" and song.title or nil
	local id = pack and tonumber(pack.id)
	if not (id and title and title ~= "") then return false, "no song selected" end

	local root = WebBase() .. "/api/songzip/" .. id .. "/" .. UrlEncode(title)
	if not NETWORK:IsUrlAllowed(root) then
		return false, "this needs network access - review and approve hosts in Network Permissions"
	end

	-- which singles pack it belongs in, decided here from what SMO says so
	-- that the folder named in the popup is the folder it lands in
	local smo = Sync.Smo(pack)
	local sync = (smo == "null" or smo == "0") and "NULL" or "ITG"
	local folder = "Content Browser Singles - " .. sync .. " Sync"

	local key = "song:" .. id .. ":" .. title
	for _, existing in pairs(state.downloads) do
		if existing.songKey == key and existing.status ~= "error" then
			return false, "that song is already on its way"
		end
	end

	local go, refused = DL.Gate(pack, song)
	if not go then return nil end

	local dl = {
		status = "active", cur = 0, total = 0,
		name = title, single = true, songKey = key,
		sync = sync,
	}
	state.downloads[key] = dl
	local queued = false
	for existing in ivalues(state.dlOrder) do
		if existing == key then queued = true end
	end
	if not queued then state.dlOrder[#state.dlOrder+1] = key end

	DL.singleSeq = (DL.singleSeq or 0) + 1
	local zipname = "cb-single-" .. DL.singleSeq .. ".zip"
	-- what the answer means for the song; the progress window hears after
	local function Settle(response)
		if response.error ~= nil and ToEnumShortString(response.error) == "Cancelled" then
			state.downloads[key] = nil
			return
		end
		if response.error ~= nil or response.statusCode ~= 200 then
			dl.status = "error"
			dl.msg = RelayOut(response) and RELAY_OUT_WHY
				or Trouble(response, "song download")
			Refresh()
			return
		end
		-- Unzip must run inside onResponse: the engine deletes the
		-- downloaded file when this callback returns.
		dl.status = "installing"
		local dest = "/Songs/" .. folder .. "/"
		if not FILEMAN:Unzip("/Downloads/" .. response.file, dest, 0) then
			dl.status = "error"
			dl.msg = "it couldn't be installed"
			Refresh()
			return
		end
		KeepNote(dest)

		if not FILEMAN:DoesFileExist(dest .. "Pack.ini")
		   or FILEMAN:GetFileSizeBytes(dest .. "Pack.ini") == 0 then
			local nl = string.char(10)
			local f = RageFileUtil:CreateRageFile()
			if f:Open(dest .. "Pack.ini", RAGEFILE_WRITE) then
				f:Write("[Group]" .. nl
					.. "# Written by the ITGmania Content Browser." .. nl
					.. "# Songs downloaded one at a time land here, grouped by the" .. nl
					.. "# sync they were authored with, so this offset is right for" .. nl
					.. "# every song in it." .. nl
					.. "Version=1" .. nl
					.. "SyncOffset=" .. sync .. nl)
				f:Close()
			end
			f:destroy()
		end

		dl.status = "done"
		dl.finishedAt = GetTimeSinceStart()
		dl.groups = { folder }
		state.needsReload = true
		state.reloadSongs = state.reloadSongs + 1
		if state.open and state.mode == "installed" then ScanInstalled() end
		if not state.open then
			SCREENMAN:SystemMessage("Song installed: " .. title .. " (reload songs to play)")
		end
		Refresh()
	end

	-- no onProgress, as for a pack: DL.Measure reads it off the disk
	dl.file = "/Downloads/" .. zipname
	dl.request = DlRequest("/api/songzip/" .. id .. "/" .. UrlEncode(title), {
		downloadFile = zipname,
		connectTimeout = 10,
		-- DL.Measure reads the file the retry writes, if there is one
		onRetry = function(name) dl.file = "/Downloads/" .. name end,
		onResponse = function(response)
			dl.request = nil
			Settle(response)
			DL.Landed(key)
		end,
	})
	return true, refused, key
end

function DL.Patch(row, p)
	if not (row and row.dir and p and p.status == "outdated" and #p.want > 0) then
		return false, "nothing to update"
	end
	local key = "patch:" .. row.name
	local existing = state.downloads[key]
	if existing and (existing.status == "active" or existing.status == "installing") then
		return true, key
	end
	local url = WebBase() .. "/api/packpatch/" .. p.id .. "?v=" .. p.v
		.. "&f=" .. PATCH.Ranges(p.want)
	if not NETWORK:IsUrlAllowed(url) then
		return false, "this needs network access - review and approve hosts in Network Permissions"
	end

	-- the offsets this copy plays at, read before the unzip writes over them
	local plan = PATCH.SyncPlan(p)

	DL.patchSeq = (DL.patchSeq or 0) + 1
	local zipname = "cb-patch-" .. DL.patchSeq .. ".zip"
	local dl = {
		status = "active", cur = 0, total = p.bytes, name = row.name,
		patch = true, file = "/Downloads/" .. zipname,
	}
	state.downloads[key] = dl
	local queued = false
	for id in ivalues(state.dlOrder) do
		if id == key then queued = true end
	end
	if not queued then state.dlOrder[#state.dlOrder+1] = key end

	local function Settle(response)
		if response.error ~= nil and ToEnumShortString(response.error) == "Cancelled" then
			state.downloads[key] = nil
			return
		end
		if response.error ~= nil or response.statusCode ~= 200 then
			dl.status = "error"
			if response.statusCode == 409 then
				-- the zip on SMO was replaced after the check: look again
				state.patches[row.name] = nil
				dl.msg = "The pack changed on stepmaniaonline.net since it was checked."
					.. " It is being checked again."
			elseif response.statusCode == 413 then
				dl.msg = "This update is most of the pack. Remove the pack from"
					.. " the Installed tab and download it again instead."
			elseif RelayOut(response) then
				dl.msg = RELAY_OUT_WHY
			else
				dl.msg = Trouble(response, "pack update")
			end
			Refresh()
			return
		end

		dl.status = "installing"
		if not FILEMAN:Unzip("/Downloads/" .. response.file, row.dir, p.strip or 0) then
			dl.status = "error"
			dl.msg = "it couldn't be installed"
			Refresh()
			return
		end

		-- SMO's simfiles carry SMO's sync; the songs they replace or join
		-- go back to this copy's before anything loads them
		local kept = PATCH.KeepSync(row.dir, plan)

		local reloaded = 0
		for song in ivalues(SONGMAN:GetSongsInGroup(row.name)) do
			local folder = (song:GetSongDir() or ""):match("([^/]+)/*$")
			if folder and p.folders[folder:lower()] then
				if pcall(function() song:ReloadFromSongDir() song:ReloadFromSongDir() end) then
					reloaded = reloaded + 1
				end
			end
		end
		local note = "Updated " .. row.name .. ": " .. #p.want
			.. (#p.want == 1 and " file" or " files")
		if kept > 0 then
			note = note .. ", kept at your sync"
		end
		if p.songs > 0 then
			-- the songs that are new to it, only a song reload can load
			state.needsReload = true
			state.reloadSongs = state.reloadSongs + p.songs
			note = note .. " - reload songs when you leave for the new songs"
		end
		dl.note = note
		dl.reloaded = reloaded
		dl.status = "done"
		dl.finishedAt = GetTimeSinceStart()
		state.patches[row.name] = { status = "current", id = p.id, v = p.v }
		Refresh()
	end

	dl.request = DlRequest("/api/packpatch/" .. p.id .. "?v=" .. p.v .. "&f=" .. PATCH.Ranges(p.want), {
		downloadFile = zipname,
		connectTimeout = 15,
		onRetry = function(name) dl.file = "/Downloads/" .. name end,
		onResponse = function(response)
			dl.request = nil
			Settle(response)
			DL.Landed(key)
		end,
	})
	return true, key
end

-- "Get this song", with what happened said out loud. The folder is named up
-- front because it is where to look afterwards.
function DL.AskSong(pack, song)
	-- after "started", the second answer is the read-only library if there
	-- is one; after "cannot", it is why
	local ok, more, key = DL.StartSong(pack, song)
	if ok then
		PlaySfx("start")
		-- the singles pack it joins is named, because that is where to look
		DL.Watch(key, more and DL.InsteadWords(more) or Sync.SinglesFolder(pack))
	elseif ok == nil then
		PlaySfx("start")   -- the library dialog is up, and asks the rest
	else
		PlaySfx("invalid")
		Toast(tostring(more))
	end
end

function DL.Forget(pack)
	if not (pack and pack.id) then return end
	state.downloads[pack.id] = nil
	for index = #state.dlOrder, 1, -1 do
		if state.dlOrder[index] == pack.id then
			table.remove(state.dlOrder, index)
		end
	end
	state.dlRows = DL.Rows()
end

function DL.Ask(pack)
	if not pack then
		PlaySfx("invalid")
		return
	end
	local dl = state.downloads[pack.id]
	if InLibrary(pack.name) then
		PlaySfx("invalid")
		Toast(pack.name .. " is already in your library"
			.. " - remove it from the Installed tab first")
	elseif dl and (dl.status == "active" or dl.status == "installing") then
		-- still coming in from before: back to its window
		PlaySfx("start")
		DL.Watch(pack.id)
	elseif dl and dl.status == "done" then
		PlaySfx("invalid")
		Toast(DownloadLoaded(dl) and "Already installed"
			or "Already installed - reload songs to play it")
	elseif not (LO.SpaceFor(pack)) then
		PlaySfx("invalid")
		local _, why = LO.SpaceFor(pack)
		Toast(why or "Not enough room on the drive for this pack")
	else
		local go, refused = DL.Gate(pack)
		PlaySfx("start")
		if not go then return end   -- the library dialog takes it from here
		StartDownload(pack)
		-- where it lands is said when it is not the player's library
		DL.Watch(pack.id, refused and DL.InsteadWords(refused) or nil)
	end
end

CB.DownloadLoaded  = DownloadLoaded
CB.DownloadsActive = DownloadsActive
CB.StartDownload   = StartDownload
