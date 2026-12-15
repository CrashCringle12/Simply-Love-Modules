
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local BROWSER_DATA_DIR = CB.BROWSER_DATA_DIR
local CACHE_DIR        = CB.CACHE_DIR
local Clamp            = CB.Clamp
local DlRequest        = CB.DlRequest
local PlaySfx          = CB.PlaySfx
local RELAY_OUT        = CB.RELAY_OUT
local Refresh          = CB.Refresh
local RelayOut         = CB.RelayOut
local Toast            = CB.Toast
local Trouble          = CB.Trouble
local UrlEncode        = CB.UrlEncode
local WebBase          = CB.WebBase
local state            = CB.state

local Snd = {}

Snd.status  = "idle"  -- idle | loading | playing | failed
Snd.song    = nil     -- the song being previewed
Snd.message = nil     -- why it failed, when it did
Snd.actor   = nil     -- the ActorSound, once the tree exists
Snd.token   = 0       -- generation, so a late reply for an abandoned song is dropped
Snd.bpm     = 0       -- the song's tempo, so something on screen can move with it
Snd.startedAt = 0     -- when playback began, for both the beat and the run-out
Snd.len     = 0       -- how long the sample runs
Snd.prog    = nil     -- {phase, frac} while the sample is still fetching
Snd.index   = nil     -- which song in the list is playing, so the bars stay on it
Snd.bars    = {}      -- the equalizer bars, once the tree exists
Snd.charts  = nil     -- every difficulty of the song, from the relay
Snd.chartIdx = 0      -- which of them is being shown
Snd.notes   = nil     -- what that one does during the sample
Snd.holds   = nil     -- ...and its holds and rolls, head to tail, by head
Snd.lanes   = 0       -- 4 for a singles chart, 8 for a doubles one
Snd.known   = {}      -- song title -> the difficulties a preview already found
Snd.pick    = nil     -- the difficulty the popup is offering, while it is open
Snd.want    = nil     -- the difficulty this attempt was asked to open on
Snd.packId  = nil     -- which pack the playing song came from
Snd.winFade = 0       -- the chart window's own fade, 0..1
Snd.LANE_POOL = 8     -- note actors per column; a jack at 16ths fills about six
-- hold bodies per column: the window shows under a second of the chart, and
-- a column rarely has more than two holds in that
Snd.HOLD_POOL = 3
Snd.HIT     = 0.085   -- how close to the moment a receptor counts as struck
Snd.MINI    = 0.5
Snd.CMOD    = 516
Snd.ARROW   = 64 * Snd.MINI                   -- an arrow, at the size it plays
Snd.PPS     = 64 * Snd.CMOD / 60 * Snd.MINI   -- pixels a second
Snd.LEAD    = 1                               -- set from the window height
Snd.usingSkin = false -- whether the noteskin's own receptors loaded
Snd.skinNotes = false -- ...and its tap notes, which are coloured differently
Snd.edgeAF  = {}      -- the pale line inside the fallback arrow

Snd.QSPACE_X = 0.03125
Snd.QSPACE_Y = 0
Snd.QCOUNT   = 8
Snd.fired   = {}      -- lane -> the last note index that struck it
Snd.pressAt = {}      -- lane -> when it was pressed, so it can be let go
Snd.holdShowing = {}  -- lane -> "hold" or "roll" while its hold explosion is lit
Snd.holdAF  = {}      -- lane -> slot -> the hold pieces that slot can draw
-- Where a skin starts and stops a hold's body, in its own pixels from the
-- head and the tail: the metrics NoteDisplay reads. Nearly every skin says 0.
Snd.HOLD_FROM_HEAD = 0
Snd.HOLD_TO_TAIL   = 0
Snd.bpmText = nil     -- the tempo as the pack lists it, for the preview
Snd.BARS    = 16
Snd.BAR_W   = 3
Snd.BAR_GAP = 2
Snd.BAR_H   = 15
Snd.PROG_W  = 118     -- the loading bar occupies the same corner as the bars

function Snd.BarHeight(i, now)
	local elapsed = now - Snd.startedAt
	local bpm = Snd.bpm
	if not bpm or bpm <= 0 then bpm = 128 end   -- a pack that never said
	local beat = elapsed * bpm / 60
	local lowness = 1 - (i - 1) / math.max(1, Snd.BARS - 1)

	local hit = 1 - (beat % 1)
	hit = hit * hit                                     -- sharp attack, soft tail
	local flutter = 0.5 + 0.5 * math.sin(beat * 6.28318 * (0.8 + i * 0.45) + i * 1.7)
	local amount = lowness * hit + (1 - lowness) * flutter * 0.75
	amount = amount * (0.75 + 0.25 * math.sin(elapsed * 1.3 + i))

	return math.max(2, Snd.BAR_H * (0.12 + 0.88 * Clamp(amount, 0, 1)))
end

function Snd.ProgLabel()
	local p = Snd.prog
	if not p then return "loading sample...", -1 end
	-- "downloading" is what the progress callback records; "audio" was the
	-- helper's name for the same thing, and the percentage never showed
	if p.phase == "audio" or p.phase == "downloading" then
		return "loading sample  " .. math.floor(Clamp(p.frac, 0, 1) * 100 + 0.5) .. "%", p.frac
	end
	if p.phase == "writing" then return "loading sample  100%", 1 end
	return "loading sample...", -1
end

-- A difficulty, as it would be written on the wheel.
function Snd.ChartLabel(chart)
	if not chart then return "" end
	local name = tostring(chart.diff or ""):upper()
	if name == "" then name = (chart.lanes == 8) and "DOUBLES" or "SINGLES" end
	local meter = tonumber(chart.meter) or 0
	if meter > 0 then return name .. "  " .. meter end
	return name
end

function Snd.SelectChart(index)
	local list = Snd.charts
	if not list or #list == 0 then
		Snd.chartIdx, Snd.notes, Snd.lanes = 0, nil, 0
		return
	end
	index = Clamp(index or 1, 1, #list)
	local chart = list[index]
	Snd.chartIdx = index
	Snd.lanes = tonumber(chart.lanes) or 0
	Snd.notes = (type(chart.notes) == "table" and #chart.notes > 0) and chart.notes or nil
	-- a relay from before holds were sent has none, and draws heads alone
	Snd.holds = (type(chart.holds) == "table" and #chart.holds > 0) and chart.holds or nil
	Snd.LetGo()
	Snd.noteFrom, Snd.fired = 1, {}
end

function Snd.LetGo()
	for lane, at in pairs(Snd.pressAt or {}) do
		local rec = at and Snd.receptors and Snd.receptors[lane]
		if rec then pcall(rec.playcommand, rec, "Lift") end
	end
	for lane, kind in pairs(Snd.holdShowing or {}) do
		local boom = Snd.flashes and Snd.flashes[lane]
		if boom then
			pcall(boom.playcommand, boom, kind == "roll" and "RollOff" or "HoldingOff")
		end
	end
	Snd.pressAt, Snd.holdShowing = {}, {}
end

function Snd.DefaultChart()
	return Snd.DefaultIn(Snd.charts or {})
end

-- The same question asked of a list that is not the one playing: what the
-- window will open on, worked out before the sample has arrived.
function Snd.DefaultIn(list)
	local function expert(lanes)
		for index, chart in ipairs(list) do
			local name = tostring(chart.diff or ""):lower()
			if (name == "challenge" or name == "expert")
			   and tonumber(chart.lanes) == lanes then
				return index
			end
		end
		return 0
	end
	-- Expert singles, then Expert doubles, then the hardest of whichever the
	-- song has: charts are sorted easiest-first, so the last is the hardest.
	local at = expert(4)
	if at > 0 then return at end
	at = expert(8)
	if at > 0 then return at end
	local best = 0
	for index, chart in ipairs(list) do
		if tonumber(chart.lanes) == 4 then best = index end
	end
	if best > 0 then return best end
	return math.max(1, #list)
end

-- The charts a preview of this song already turned up, if any.
function Snd.KnownNow()
	local key = Snd.KnownKey(Snd.packId, Snd.song)
	return key and Snd.known[key] or nil
end

function Snd.KnownKey(packId, title)
	if not (packId and title and title ~= "") then return nil end
	return tostring(packId) .. "\\0" .. tostring(title)
end

function Snd.KnownFor(song, pack)
	local title = type(song) == "table" and song.title or nil
	local key = Snd.KnownKey(pack and pack.id, title)
	return key and Snd.known[key] or nil
end

-- Move the popup's difficulty along, wrapping at the ends.
function Snd.Cycle(song, pack, delta)
	local list = Snd.KnownFor(song, pack)
	if not list or #list < 2 then return false end
	local at = (Snd.pick or 0)
	if at < 1 then
		-- start from what a preview would open on
		local was = Snd.charts
		Snd.charts = list
		at = Snd.DefaultChart()
		Snd.charts = was
	end
	Snd.pick = ((at - 1 + delta) % #list) + 1
	return true
end

-- The colour the wheel gives a difficulty, so the row of them reads the way
-- the song wheel does rather than as six identical boxes.
Snd.DIFF_COLOR = {
	beginner  = { 0.35, 0.65, 0.95 },
	easy      = { 0.95, 0.85, 0.30 },
	medium    = { 0.95, 0.35, 0.40 },
	hard      = { 0.35, 0.85, 0.45 },
	challenge = { 0.70, 0.45, 0.95 },
	edit      = { 0.70, 0.70, 0.70 },
}
function Snd.DiffColor(chart)
	local name = chart and tostring(chart.diff or ""):lower() or ""
	return Snd.DIFF_COLOR[name] or { 0.70, 0.70, 0.70 }
end

-- Move along the difficulties the helper sent for this song. Nothing is
-- fetched: they all came back with the audio.
function Snd.Step(delta)
	local list = Snd.charts
	if not list or #list < 2 then return false end
	local at = Clamp(Snd.chartIdx, 1, #list) + delta
	if at < 1 or at > #list then return false end
	Snd.SelectChart(at)
	return true
end

function Snd.ChartOn()
	return Snd.status == "playing" and Snd.charts ~= nil and Snd.lanes > 0
end

function Snd.WindowOn()
	return Snd.status == "loading" or Snd.ChartOn()
end

function Snd.NoteFrom(now)
	local list = Snd.notes
	if not list then return 1 end
	local elapsed = now - Snd.startedAt
	local from = Snd.noteFrom or 1
	while list[from] and (elapsed - list[from].t) > Snd.HIT do
		from = from + 1
	end
	Snd.noteFrom = from
	return from
end

-- Does this note occupy that column? Lua 5.1 has no bitwise operators and the
-- mask is eight bits at the most, so this is arithmetic rather than a library.
function Snd.InLane(note, lane)
	return math.floor(note.c / (2 ^ (lane - 1))) % 2 == 1
end

function Snd.IsLift(note, lane)
	local mask = note.l
	if not mask or mask == 0 then return false end
	return math.floor(mask / (2 ^ (lane - 1))) % 2 == 1
end

function Snd.IsMine(note, lane)
	local mask = note.m
	if not mask or mask == 0 then return false end
	return math.floor(mask / (2 ^ (lane - 1))) % 2 == 1
end

function Snd.LaneX(lane, middle, over)
	local lanes = math.max(1, over or Snd.lanes)
	return middle - (lanes - 1) * Snd.ARROW/2 + (lane - 1) * Snd.ARROW
end
-- for the fallback arrow, which is drawn pointing up and turned
function Snd.LaneRot(lane)
	local turn = { -90, 180, 0, 90 }   -- left, down, up, right
	return turn[((lane - 1) % 4) + 1]
end

Snd.QUANT = {
	{ 0.933, 0.420, 0.129 },   -- 4th
	{ 0.000, 0.506, 1.000 },   -- 8th
	{ 0.725, 0.294, 0.910 },   -- 12th
	{ 0.451, 0.804, 0.204 },   -- 16th
	{ 0.725, 0.294, 0.910 },   -- 24th
	{ 0.929, 0.725, 0.012 },   -- 32nd
	{ 0.725, 0.294, 0.910 },   -- 48th
	{ 0.102, 0.851, 0.600 },   -- 64th
	{ 0.725, 0.294, 0.910 },   -- anything finer
}

function Snd.QuantColor(note)
	local q = (tonumber(note.q) or 8) + 1
	return Snd.QUANT[q] or Snd.QUANT[9]
end

-- Read the three metrics off the noteskin, once, when the window is built.
function Snd.ReadQuant(skin)
	if not skin then return end
	local function metric(fn, name, dflt)
		local ok, v = pcall(fn, NOTESKIN, "Left", name, skin)
		if ok and type(v) == "number" then return v end
		return dflt
	end
	Snd.QSPACE_X = metric(NOTESKIN.GetMetricFForNoteSkin,
		"TapNoteNoteColorTextureCoordSpacingX", 0.03125)
	Snd.QSPACE_Y = metric(NOTESKIN.GetMetricFForNoteSkin,
		"TapNoteNoteColorTextureCoordSpacingY", 0)
	local n = metric(NOTESKIN.GetMetricIForNoteSkin, "TapNoteNoteColorCount", 8)
	Snd.QCOUNT = (n and n > 0) and math.floor(n) or 8
	-- and where it starts and stops a hold's body, which NoteDisplay adds to
	-- the head and to the tail
	Snd.HOLD_FROM_HEAD = metric(NOTESKIN.GetMetricIForNoteSkin,
		"StartDrawingHoldBodyOffsetFromHead", 0)
	Snd.HOLD_TO_TAIL = metric(NOTESKIN.GetMetricIForNoteSkin,
		"StopDrawingHoldBodyOffsetFromTail", 0)
end

function Snd.QuantSlide(note)
	local q = math.floor(tonumber(note.q) or 0)
	q = Clamp(q, 0, Snd.QCOUNT - 1)
	return Snd.QSPACE_X * q, Snd.QSPACE_Y * q
end

function Snd.PlaceHold(set, roll, held, x, top, tail, bottom)
	local kind = roll and "roll" or "hold"
	local look = held and "held" or "idle"
	-- the skin's own offsets, in its pixels at the field's zoom
	top = top + Snd.HOLD_FROM_HEAD * Snd.MINI
	tail = tail + Snd.HOLD_TO_TAIL * Snd.MINI
	for _, piece in ipairs(set.pieces) do
		local mine = piece.kind == kind and piece.look == look
		if mine and piece.part == "body" then
			-- half a pixel into the cap, the overshoot NoteDisplay draws so
			-- no seam shows between them
			Snd.PlaceHoldBody(piece, x, top, math.min(tail + 0.5, bottom), tail)
		elseif mine then
			Snd.PlaceHoldCap(piece.actor, x, tail + 0.5, bottom)
		else
			piece.actor:visible(false)
		end
	end
	local bar = set.bar
	if bar then
		local stop = math.min(tail, bottom)
		bar:visible(stop > top)
		if stop > top then
			bar:xy(x, (top + stop) / 2):setsize(Snd.ARROW * 0.4, stop - top)
		end
	end
end

-- A slot put away whole.
function Snd.HideHold(set)
	if not set then return end
	for _, piece in ipairs(set.pieces) do piece.actor:visible(false) end
	if set.bar then set.bar:visible(false) end
end

function Snd.PlaceHoldBody(piece, x, top, bottom, tail)
	local body = piece.actor
	local tile = body:GetHeight() * Snd.MINI
	local tex = body:GetTexture()
	if bottom - top < 0.5 or tile <= 0 or not tex then
		body:visible(false)
		return
	end
	local frame = body:GetState()
	if piece.frames then frame = piece.frames[frame + 1] or 0 end
	frame = Clamp(math.floor(frame), 0, math.max(0, tex:GetNumFrames() - 1))
	local l, t, r, b = tex:GetTextureCoordRect(frame)
	local perPixel = (b - t) / tile
	body:visible(true)
	body:customtexturerect(l, b - (tail - top) * perPixel, r, b - (tail - bottom) * perPixel)
	body:zoomx(Snd.MINI):zoomtoheight(bottom - top)
	body:xy(x, (top + bottom) / 2)
end

-- A hold's bottom cap, hung from top at the skin's size and cut off at
-- bottom, the way a note past the window is not drawn at all.
function Snd.PlaceHoldCap(cap, x, top, bottom)
	local h = cap:GetHeight() * Snd.MINI
	if h <= 0 or top >= bottom then
		cap:visible(false)
		return
	end
	cap:visible(true)
	cap:zoom(Snd.MINI):xy(x, top + h / 2)
	cap:cropbottom(Clamp((top + h - bottom) / h, 0, 1))
end

function Snd.Struck(lane, now)
	local list = Snd.notes
	if not list then return 0 end
	local elapsed = now - Snd.startedAt
	for index = Snd.noteFrom or 1, #list do
		local note = list[index]
		local gap = elapsed - note.t
		if gap < 0 then break end
		if gap < Snd.HIT and Snd.InLane(note, lane) then
			return 1 - gap / Snd.HIT
		end
	end
	return 0
end

function Snd.Busy()
	return Snd.status == "playing" or Snd.status == "loading"
end

function Snd.Stop(quiet)
	Snd.token = Snd.token + 1
	if Snd.actor then Snd.actor:stop() end
	local was = Snd.status
	-- stopping early hands the music back early too
	if was == "playing" then SOUND:DimMusic(1, 0) end
	Snd.status, Snd.song, Snd.message = "idle", nil, nil
	Snd.prog, Snd.bpm, Snd.len, Snd.startedAt = nil, 0, 0, 0
	Snd.notes, Snd.holds, Snd.lanes, Snd.noteFrom = nil, nil, 0, 1
	Snd.charts, Snd.chartIdx = nil, 0
	Snd.want, Snd.packId = nil, nil
	Snd.LetGo()
	Snd.fired, Snd.bpmText = {}, nil
	Snd.index = nil
	if was ~= "idle" and not quiet then Refresh() end
end

-- what the song-list header says about the preview, if anything
function Snd.Label()
	if Snd.status == "loading" then return (Snd.ProgLabel()) end
	if Snd.status == "playing" then return "playing a sample" end
	if Snd.status == "failed" then return Snd.message end
	return nil
end

function Snd.Begin(sample)
	local name = type(sample) == "table" and tostring(sample.name or "") or ""
	if not Snd.actor or name == "" then
		Snd.status = "failed"
		Snd.message = Snd.actor and "no preview for this song" or "no audio output"
		return
	end
	Snd.actor:stop()
	Snd.actor:load(sample.path or (CACHE_DIR .. "previews/" .. name))
	local sound = Snd.actor:get()
	if sound then
		local from = tonumber(sample.start) or 0
		local len  = tonumber(sample.length) or 0
		-- a pack that never declared a sample still gets one: a little way in,
		-- which is where a song has usually started doing something
		if len <= 0 then from, len = math.max(from, 20), 20 end
		Snd.len = len
		if sample.preview then from = 0 end
		sound:SetParam("StartSecond", from)
		sound:SetParam("LengthSeconds", len)
		sound:SetParam("FadeInSeconds", 0.5)
		sound:SetParam("FadeSeconds", 1.5)
		-- take the theme music down for as long as the sample runs; it comes
		-- back on its own, so nothing stays muted if the player wanders off
		SOUND:DimMusic(0, len + 1.5)
	end
	Snd.actor:play()
	Snd.status = "playing"
	Snd.prog = nil
	Snd.bpm = tonumber(sample.bpm) or 0
	Snd.charts = nil
	if type(sample.charts) == "table" and #sample.charts > 0 then
		Snd.charts = sample.charts
		local key = Snd.KnownKey(Snd.packId, Snd.song)
		if key then Snd.known[key] = sample.charts end
	end
	Snd.SelectChart(Snd.want or Snd.DefaultChart())
	Snd.want = nil
	Snd.startedAt = GetTimeSinceStart()
end

function Snd.Play(pack, song)
	local title = type(song) == "table" and song.title or nil
	local id = pack and tonumber(pack.id)
	if not (id and title and title ~= "") then
		PlaySfx("invalid")
		return
	end
	local root = WebBase() .. "/api/audio/" .. id .. "/" .. UrlEncode(title)
	if not NETWORK:IsUrlAllowed(root) then
		PlaySfx("invalid")
		Toast("Previews need network access - review and approve hosts in Network Permissions")
		return
	end

	Snd.Stop(true)
	PlaySfx("start")
	Snd.token = Snd.token + 1
	local mine = Snd.token
	Snd.want, Snd.pick = Snd.pick, nil
	Snd.status, Snd.song, Snd.message = "loading", title, nil
	-- the pack it came from, so its charts are remembered against both
	Snd.packId = id
	-- the pack's own tempo text, which says "146-741" where a number cannot
	Snd.bpmText = (type(song) == "table" and song.bpm ~= "" ) and song.bpm or nil
	Snd.index = state.songPick
	Snd.prog = nil
	Refresh()

	NETWORK:HttpRequest{
		url = root .. "?meta=1",
		connectTimeout = 5,
		transferTimeout = 30,
		onResponse = function(response)
			-- the player asked for something else, or left
			if mine ~= Snd.token then return end
			if response.error ~= nil then
				Snd.status, Snd.message = "failed", Trouble(response, "preview")
				Refresh()
				return
			end
			if RelayOut(response) then
				Snd.status, Snd.message = "failed", RELAY_OUT
				Refresh()
				return
			end
			local ok, data = pcall(JsonDecode, response.body or "")
			if not ok or type(data) ~= "table" or type(data.ext) ~= "string" then
				-- what the relay said is for the log, not the screen
				if ok and type(data) == "table" and data.error then
					Trace("[Content Browser] preview: " .. tostring(data.error))
				end
				Snd.status, Snd.message = "failed", "no preview for this song"
				Refresh()
				return
			end

			local sample = {
				start   = tonumber(data.start) or 0,
				length  = tonumber(data.length) or 0,
				bpm     = tonumber(data.bpm) or 0,
				preview = data.preview and true or nil,
				charts  = type(data.charts) == "table" and data.charts or nil,
			}

			-- a name never reused cannot collide with a file the sound
			-- system still holds open; the engine sweeps /Downloads anyway
			local name = "cb-prev-" .. mine .. data.ext
			local function Progress(current, total)
				if mine ~= Snd.token then return end
				if total and total > 0 then
					Snd.prog = { phase = "downloading", frac = current / total }
				end
			end

			if type(data.file) == "string" and type(data.folder) == "string" then
				local zipname = "cb-prev-" .. mine .. ".zip"
				DlRequest("/api/audiozip/" .. id .. "/" .. UrlEncode(data.folder)
					.. "?file=" .. UrlEncode(data.file) .. "&as=" .. UrlEncode(name), {
					downloadFile = zipname,
					connectTimeout = 10,
					transferTimeout = 300,
					onProgress = Progress,
					onResponse = function(response)
						if mine ~= Snd.token then return end
						if response.error ~= nil or response.statusCode ~= 200 then
							Snd.status = "failed"
							Snd.message = RelayOut(response) and RELAY_OUT
								or Trouble(response, "preview audio")
						elseif not FILEMAN:Unzip("/Downloads/" .. response.file, "/Downloads/", 0) then
							Snd.status = "failed"
							Snd.message = "the preview couldn't be loaded"
						else
							sample.name = name
							sample.path = "/Downloads/" .. name
							Snd.Begin(sample)
						end
						Refresh()
					end,
				})
				return
			end

			-- an older relay: the audio itself, inflated there
			NETWORK:HttpRequest{
				url = root,
				downloadFile = name,
				connectTimeout = 10,
				transferTimeout = 300,
				onProgress = Progress,
				onResponse = function(response)
					if mine ~= Snd.token then return end
					if response.error ~= nil or response.statusCode ~= 200 then
						Snd.status = "failed"
						Snd.message = RelayOut(response) and RELAY_OUT
							or Trouble(response, "preview audio")
					else
						sample.name = name
						sample.path = "/Downloads/" .. name
						Snd.Begin(sample)
					end
					Refresh()
				end,
			}
		end,
	}
end

CB.Snd = Snd
