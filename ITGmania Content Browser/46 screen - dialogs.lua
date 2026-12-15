
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local AccentColor   = CB.AccentColor
local Clamp         = CB.Clamp
local CurrentPack   = CB.CurrentPack
local DL            = CB.DL
local FormatBytes   = CB.FormatBytes
local InstalledPack = CB.InstalledPack
local InLibrary     = CB.InLibrary
local LO            = CB.LO
local PATCH         = CB.PATCH
local ScrollBar     = CB.ScrollBar
local Snd           = CB.Snd
local Sync          = CB.Sync
local UP            = CB.UP
local state         = CB.state

function CB.Screen.Dialogs(af, ui)

	local BELOW_GAP = 8
	local function DialogFrame(name, visibleFn, bodyFn, height, choicesFn, choiceIcons, radio, slots, opts)
		local h = height or LO.DIALOG_H
		local w = opts and opts.width or LO.DIALOG_W
		local below = opts and opts.below
		local belowFrame
		local rows = {}
		local function ChoiceY(body)
			local top = -h/2 + 46
			local used = body:GetZoomedHeight()
			if below then used = used + BELOW_GAP + below.height end
			if used <= 0 then return h/2 - 48 end
			return math.min(top + used + 20, h/2 - 48)
		end
		local dialog = Def.ActorFrame{
			Name = name,
			InitCommand = function(self) self:xy(LO.W/2, LO.H/2):visible(false) end,
			SMORefreshMessageCommand = function(self)
				self:visible(state.open and not state.textEntryOpen and visibleFn())
			end,

			Def.Quad{ InitCommand=function(self) self:setsize(w + 4, h + 4):diffuse(1, 1, 1, 1) end },
			Def.Quad{ InitCommand=function(self) self:setsize(w, h):diffuse(0, 0, 0, 1) end },

			Def.BitmapText{
				Font = "Common Bold",
				InitCommand = function(self)
					self:y(-h/2 + 22):zoom(0.4)
				end,
				SMORefreshMessageCommand = function(self)
					local title = bodyFn()
					self:settext(title or "")
					self:diffuse(AccentColor())
				end,
			},

			-- rule under the title
			Def.Quad{
				InitCommand = function(self)
					self:y(-h/2 + 38):setsize(w - 48, 1)
				end,
				SMORefreshMessageCommand = function(self)
					self:diffuse(AccentColor()):diffusealpha(0.45)
				end,
			},

			Def.BitmapText{
				Font = "Common Normal",
				InitCommand = function(self)
					self:y(-h/2 + 46):vertalign(top):zoom(0.58):diffuse(0.9, 0.9, 0.9, 1)
					self:wrapwidthpixels((w - 40)/0.58)
				end,
				SMORefreshMessageCommand = function(self)
					local _, body = bodyFn()
					self:settext(body or "")
					local y = ChoiceY(self)
					for row in ivalues(rows) do row:y(y) end
					if belowFrame then
						belowFrame:y(-h/2 + 46 + self:GetZoomedHeight() + BELOW_GAP)
					end
				end,
			},

			Def.BitmapText{
				Font = "Common Normal",
				InitCommand = function(self)
					self:y(h/2 - 18):zoom(0.6):diffuse(0.88, 0.88, 0.88, 1)
					self:maxwidth((w - 30)/0.6)
				end,
				SMORefreshMessageCommand = function(self)
					local _, _, hint = bodyFn()
					self:settext(hint or "")
				end,
			},
		}

		if below then
			dialog[#dialog+1] = Def.ActorFrame{
				InitCommand = function(self) belowFrame = self end,
				below.actor,
			}
		end

		if choicesFn then
			local ICON_W, ICON_GAP = 13, 5
			local COUNT = slots or 2
			local BOX_GAP = 8
			local BOX_W = math.floor((w - 20 - (COUNT-1)*BOX_GAP) / COUNT)
			local ROW_W = COUNT*BOX_W + (COUNT-1)*BOX_GAP
			local DOT_X, TEXT_X = -BOX_W/2 + 14, -BOX_W/2 + 28

			for ci = 1, COUNT do
				local cx = -ROW_W/2 + BOX_W/2 + (ci-1)*(BOX_W + BOX_GAP)
				local cy = 0   -- everything below sits inside the row frame

				-- which icon this slot carries, if the file is actually there
				local iconName = nil
				do
					local want = choiceIcons and choiceIcons[ci]
					if want and FILEMAN:DoesFileExist(LO.ICONS .. want) then
						iconName = LO.ICONS .. want
					end
				end
				local shift = (ICON_W + ICON_GAP)/2

				local function IconOn()
					if not (iconName or radio) then return false end
					local list, _, on = choicesFn()
					if not (list and list[ci]) then return false end
					if radio then return true end
					if on == nil then return true end
					return on[ci] ~= nil
				end

				local slot = Def.ActorFrame{
					InitCommand = function(self)
						self:y(h/2 - 48)
						rows[#rows+1] = self   -- the body moves it (ChoiceY)
					end,
					SMORefreshMessageCommand = function(self)
						local label = self:GetChild("Label")
						local icon  = self:GetChild("Icon")
						local list, idx = choicesFn()
						local live = list ~= nil and list[ci] ~= nil

						-- the label first: the icon is placed from its width
						label:visible(live)
						if live then
							label:settext(list[ci])
							if not radio then
								label:x(cx + (IconOn() and shift or 0))
							end
							if idx == ci then
								label:diffuse(1, 1, 1, 1)
							else
								label:diffuse(0.65, 0.65, 0.65, 1)
							end
						end

						if icon then
							local on = live and IconOn()
							icon:visible(on and true or false)
							if on then
								local w = label:GetZoomedWidth()
								icon:x(cx + shift - w/2 - ICON_GAP - ICON_W/2)
								if idx == ci then
									icon:diffuse(1, 1, 1, 1)
								else
									icon:diffuse(0.65, 0.65, 0.65, 1)
								end
							end
						end
					end,
				}

				slot[#slot+1] = Def.Quad{
					InitCommand = function(self)
						self:xy(cx, cy):setsize(BOX_W, 26)
					end,
					SMORefreshMessageCommand = function(self)
						local list, idx = choicesFn()
						self:visible(list ~= nil and list[ci] ~= nil)
						if not (list and list[ci]) then return end
						if idx == ci then
							self:diffuse(AccentColor()):diffusealpha(0.38)
						else
							self:diffuse(0.15, 0.15, 0.15, 1)
						end
					end,
				}
				slot[#slot+1] = Def.BitmapText{
					Name = "Label",
					Font = "Common Normal",
					InitCommand = function(self)
						self:zoom(0.5)
						if radio then
							self:horizalign(left):xy(cx + TEXT_X, cy)
							self:maxwidth((BOX_W - 40)/0.5)
						else
							self:xy(cx, cy)
							self:maxwidth((BOX_W - 8 - shift*2)/0.5)
						end
						self:visible(false)
					end,
				}

				if radio then
					for state_on in ivalues({ false, true }) do
						local file = state_on and "radioon.png" or "radiooff.png"
						local path = LO.ICONS .. file
						if FILEMAN:DoesFileExist(path) then
							slot[#slot+1] = Def.Sprite{
								Texture = path,
								InitCommand = function(self)
									self:xy(cx + DOT_X, cy):zoom(ICON_W/96):visible(false)
								end,
								SMORefreshMessageCommand = function(self)
									local list, idx = choicesFn()
									local mine = (list ~= nil and list[ci] ~= nil)
										and ((idx == ci) == state_on)
									self:visible(mine)
									if not mine then return end
									if idx == ci then
										self:diffuse(1, 1, 1, 1)
									else
										self:diffuse(0.62, 0.62, 0.62, 1)
									end
								end,
							}
						end
					end
				end

				if iconName then
					slot[#slot+1] = Def.Sprite{
						Name = "Icon",
						Texture = iconName,
						InitCommand = function(self)
							-- drawn at 96px, shown at 13, like the tab icons
							self:xy(cx, cy):zoom(ICON_W/96):visible(false)
						end,
					}
				end

				dialog[#dialog+1] = slot
			end
		end
		return dialog
	end

	af[#af+1] = ui

	af[#af+1] = DialogFrame("NetworkWarningDialog",
		function() return state.mode == "blocked" end,
		function()
			if LO.TooNarrow() then
				-- nothing to run and nothing to install; the fix is a setting
				return LO.BlockedTitle(), LO.BlockedReason(),
					"&BACK; back to the title menu"
			end
			local reason = state.blockedReason or "This game isn't set up to go online yet."
			local fix = "Open Network Permissions in the operator menu to review and approve hosts. If HTTP is disabled, enable HttpEnabled in Preferences.ini."
			return LO.BlockedTitle(), reason .. "\n\n" .. fix,
				"&BACK; back to the title menu"
		end, 210)

	af[#af+1] = DialogFrame("ConfirmDialog",
		function() return state.mode == "confirm" end,
		function()
			local pack = CurrentPack()
			if not pack then return "", "" end
			local det = state.details[pack.id]
			local song = det and det.songs[state.songPick] or nil
			local body = pack.name .. "\n" .. pack.sizeStr .. "  -  " .. pack.songs .. " songs"
			if InLibrary(pack.name) then
				body = body .. "\nalready in your library - remove it from the"
					.. "\nInstalled tab if you want it again"
			end
			if song then
				body = body .. "\nselected song:  " .. song.title
					.. "\nsingles land in:  " .. Sync.SinglesFolder(pack)
			end
			local dl = state.downloads[pack.id]
			if dl and (dl.status == "active" or dl.status == "installing") then
				body = body .. "\n(this pack is downloading already)"
			end
			local hint = "&MENULEFT;&MENURIGHT; choose    &START; go    &BACK; cancel"
			local known = Snd.KnownFor(song, pack)
			if state.chooseIdx == 1 and known and #known > 1 then
				hint = "&MENUUP;&MENUDOWN; difficulty   &MENULEFT;&MENURIGHT; choose   "
					.. "&START; go   &BACK; cancel"
			end
			return "Listen or Download?", body, hint
		end, 205,
		function()
			local pack = CurrentPack()
			local det = pack and state.details[pack.id]
			local song = det and det.songs[state.songPick] or nil
			local have = pack ~= nil and InLibrary(pack.name)
			local known = Snd.KnownFor(song, pack)
			local label = "Preview"
			if known and #known > 0 then
				local at = Snd.pick
				if not at or at < 1 then
					local was = Snd.charts
					Snd.charts = known
					at = Snd.DefaultChart()
					Snd.charts = was
				end
				label = "Preview  " .. Snd.ChartLabel(known[at])
			end
			return { song and label or "No song picked",
					song and "Get this song" or "No song picked",
					have and "In your library" or "Download pack" },
				state.chooseIdx,
				{ song and true or nil, song and true or nil,
					(not have) and true or nil }
		end, { "play.png", "download.png", "download.png" }, nil, 3)

	af[#af+1] = DialogFrame("LibraryDialog",
		function() return state.mode == "detail" and state.libraryAsk ~= nil end,
		function()
			local ask = state.libraryAsk
			if not ask then return "", "" end
			local what = (ask.song and ask.song.title)
				or (ask.pack and ask.pack.name) or ""
			local body = what .. "\n\n"
				.. "This can't go into your song library, " .. ask.dir .. ", so it"
				.. " would go into " .. DL.InsteadWords(ask) .. " instead.\n\n"
				.. "Check that your songs drive is writable to download there."
			return "Download Somewhere Else?", body,
				"&START; download it there anyway    &BACK; cancel"
		end, 250)

	af[#af+1] = DialogFrame("InstallerNoticeDialog",
		function() return state.notice ~= nil end,
		function()
			local n = state.notice
			if not n then return "", "" end
			return n.title, n.body, "&START; OK"
		end, 250)

	af[#af+1] = DialogFrame("RemovePackDialog",
		function() return state.mode == "removeconfirm" end,
		function()
			local pack = InstalledPack()
			if not pack then return "", "" end
			local body = pack.name .. "\n"
				.. pack.songs .. (pack.songs == 1 and " song" or " songs") .. "\n\n"
				.. "This deletes the pack from your Songs folder. It cannot be undone; "
				.. "you would have to download the pack again.\n\n"
				.. "Your song list refreshes when you leave the browser."
			return "Delete This Pack?", body, "&START; delete it    &BACK; cancel"
		end, 230)

	local function ReloadWords()
		local bits = {}
		if state.reloadPacks > 0 then
			bits[#bits+1] = state.reloadPacks .. (state.reloadPacks == 1 and " pack" or " packs")
		end
		if state.reloadSongs > 0 then
			bits[#bits+1] = state.reloadSongs .. (state.reloadSongs == 1 and " song" or " songs")
		end
		local got = table.concat(bits, " and ")
		local gone = state.reloadGone > 0
		-- a removal takes the full reload, every song again, so it says "all"
		if got ~= "" and gone then
			return "Library Changed",
				got .. " added, " .. state.reloadGone .. " removed."
				.. "\nReload all songs now so the changes show up?"
		elseif got ~= "" then
			local what = (state.reloadSongs > 0 and state.reloadPacks == 0)
				and "song" or "content"
			return (state.reloadSongs > 0 and state.reloadPacks == 0)
					and "New Songs Installed" or "New Content Installed",
				got .. " added.\nReload songs now so the new " .. what .. " shows up?"
		elseif gone then
			return "Packs Removed",
				state.reloadGone .. (state.reloadGone == 1 and " pack" or " packs")
				.. " removed.\nReload all songs now so they leave the wheel?"
		end
		return "Library Changed", "Reload songs now so the changes show up?"
	end

	local function UpdateWords()
		local job = UP.job or {}
		local phase = tostring(job.phase or "checking")
		local version = tostring(job.version or UP.Latest())
		local title = (version ~= "" and ("Installing " .. version)) or "Installing the update"

		if phase == "error" then
			return "Update Failed",
				tostring(job.error or "something went wrong") ..
				"\nRun the update again to finish it. You're on " .. UP.VERSION
				.. " until it does.",
				"&START;&BACK; back"
		elseif phase == "downloading" then
			return title, "Downloading...", ""
		elseif phase == "verifying" then
			return title, "Checking what arrived...", ""
		elseif phase == "writing" then
			return title, "Installing the files...", ""
		elseif phase == "done" then
			return title, "Reloading...", ""
		end
		return title, "Asking for the update...", ""
	end

	af[#af+1] = DialogFrame("UpdateDialog",
		function() return state.mode == "update" end,
		UpdateWords, 150)

	-- Its progress bar. DialogFrame draws words; this is the one dialog where
	-- the words alone leave you watching a screen that might be stuck.
	do
		local BAR_W, BAR_Y = LO.DIALOG_W - 96, 26
		local function Showing()
			return state.open and not state.textEntryOpen
			       and state.mode == "update"
			       and (UP.job == nil or UP.job.phase ~= "error")
		end
		-- -1 while the size is unknown, which is most of the short phases
		local function Fraction()
			local job = UP.job
			if not job then return -1 end
			local pct = tonumber(job.pct)
			if not pct or pct < 0 then return -1 end
			return Clamp(pct, 0, 1)
		end

		af[#af+1] = Def.Quad{
			InitCommand = function(self)
				self:xy(LO.W/2, LO.H/2 + BAR_Y):setsize(BAR_W, 5)
				self:diffuse(1, 1, 1, 0.14):visible(false)
			end,
			SMORefreshMessageCommand = function(self) self:visible(Showing()) end,
		}
		af[#af+1] = Def.Quad{
			InitCommand = function(self)
				self:horizalign(left):xy(LO.W/2 - BAR_W/2, LO.H/2 + BAR_Y)
				self:setsize(0, 5):visible(false)
			end,
			SMORefreshMessageCommand = function(self)
				self:visible(Showing())
				if not Showing() then return end
				local frac = Fraction()
				self:diffuse(AccentColor())
				if frac < 0 then
					-- nothing to measure yet: a sliver that breathes, so the
					-- bar reads as working rather than as stuck at zero
					local beat = 0.5 + 0.5 * math.sin(GetTimeSinceStart() * 3)
					self:diffusealpha(0.35 + 0.3 * beat)
					self:setsize(math.max(4, BAR_W * 0.12), 5)
					self:x(LO.W/2 - BAR_W/2 + (BAR_W - BAR_W*0.12) * beat)
				else
					self:diffusealpha(0.95)
					self:x(LO.W/2 - BAR_W/2)
					self:setsize(math.max(2, BAR_W * frac), 5)
				end
			end,
		}
	end

	af[#af+1] = DialogFrame("ReloadDialog",
		function() return state.mode == "reload" end,
		function()
			local title, body = ReloadWords()
			return title, body, "&MENULEFT;&MENURIGHT; choose    &START; go    &BACK; cancel"
		end, 150,
		function()
			return { "Reload songs", "Not yet" }, state.reloadIdx
		end, { "installed.png", nil }, nil, 2)

	do
		local PATCH_W, FILE_H = 520, 14
		local ROWS_SHOWN = PATCH.FILE_ROWS
		local LIST_H = ROWS_SHOWN * FILE_H + 6
		local BOX_W = PATCH_W - 32
		local WHY = {
			charts  = { "new charts", 0.97, 0.78, 0.30 },
			changed = { "changed",    0.97, 0.78, 0.30 },
			song    = { "new song",   0.40, 0.85, 0.45 },
			new     = { "new",        0.40, 0.85, 0.45 },
		}

		local function Outdated()
			local pack = state.patchPack
			local p = pack and state.patches[pack.name]
			if pack and p and p.status == "outdated" then return pack, p end
		end
		local function Item(r)
			local _, p = Outdated()
			return p and p.items and p.items[(state.patchScroll or 0) + r]
		end

		local NAME_MAX = 60
		local function ShortName(name)
			if #name <= NAME_MAX then return name end
			local cut = NAME_MAX
			while cut > 1 and (name:byte(cut + 1) or 0) >= 0x80 and (name:byte(cut + 1) or 0) < 0xC0 do
				cut = cut - 1
			end
			return name:sub(1, cut) .. "..."
		end

		local list = Def.ActorFrame{
			Def.Quad{
				InitCommand = function(self)
					self:vertalign(top):setsize(BOX_W, LIST_H):diffuse(1, 1, 1, 0.06)
				end,
			},
		}
		for r = 1, ROWS_SHOWN do
			local y = 3 + (r - 1) * FILE_H + FILE_H/2
			list[#list+1] = Def.BitmapText{
				Font = "Common Normal",
				InitCommand = function(self)
					self:horizalign(left):xy(-BOX_W/2 + 8, y):zoom(0.5):diffuse(0.9, 0.9, 0.9, 1)
					self:maxwidth((BOX_W - 96)/0.5)
				end,
				SMORefreshMessageCommand = function(self)
					local item = Item(r)
					self:visible(item ~= nil)
					if item then self:settext(item.rel) end
				end,
			}
			list[#list+1] = Def.BitmapText{
				Font = "Common Normal",
				InitCommand = function(self)
					self:horizalign(right):xy(BOX_W/2 - 14, y):zoom(0.5)
				end,
				SMORefreshMessageCommand = function(self)
					local item = Item(r)
					local why = item and WHY[item.why]
					self:visible(why ~= nil)
					if why then self:settext(why[1]):diffuse(why[2], why[3], why[4], 1) end
				end,
			}
		end
		list[#list+1] = ScrollBar(BOX_W/2 - 8, 3, ROWS_SHOWN * FILE_H, false, function()
			local _, p = Outdated()
			if not (p and p.items) then return nil end
			return #p.items, ROWS_SHOWN, state.patchScroll or 0
		end)

		af[#af+1] = DialogFrame("PatchDialog",
			function() return state.mode == "patchconfirm" end,
			function()
				local pack, p = Outdated()
				if not pack then return "", "", "" end
				local files = #p.want .. (#p.want == 1 and " file" or " files")
				if p.bytes > 0 then files = files .. ", " .. FormatBytes(p.bytes) end
				local body = ShortName(pack.name) .. "\n"
					.. "SMO has " .. PATCH.Words(p) .. ": " .. files .. "."
					.. " Your sync and anything you added stay as they are."
				local hint = "&MENULEFT;&MENURIGHT; choose    &START; go    &BACK; cancel"
				local count = p.items and #p.items or 0
				if count > ROWS_SHOWN then
					local first = (state.patchScroll or 0) + 1
					hint = "&MENUUP;&MENUDOWN; " .. first .. "-" .. math.min(count, first + ROWS_SHOWN - 1)
						.. " of " .. count .. "    " .. hint
				end
				return "Update Available", body, hint
			end, 300,
			function()
				return { "Update", "Sync settings" }, state.patchIdx
			end, { "download.png", nil }, nil, 2,
			{ width = PATCH_W, below = { height = LIST_H, actor = list } })
	end

	-- The sync screen. It is the explainer for the whole subject, and on an
	-- installed pack with no Pack.ini it is also where one gets written.
	af[#af+1] = DialogFrame("SyncDialog",
		function() return state.mode == "sync" end,
		function()
			local pack = state.syncPack
			if not pack then
				return "Pack Sync",
					"Open this from the INSTALLED tab with a pack highlighted and it will "
					.. "write a Pack.ini for that pack." .. "\n\n" .. Sync.Explain(),
					"&BACK; close"
			end

			local canWrite = (pack.dir ~= nil) and (pack.sync == nil or pack.syncOurs)
			local _, why = Sync.Health(pack)

			-- Where the pack stands: what it is actually being played as, what
			-- decides that when the pack does not, and what SMO claims.
			local body = pack.name .. "\n"
				.. "playing as " .. (Sync.Applied(pack) or Sync.Machine())
				.. "   -   machine default: " .. Sync.MachineLabel()
				.. "   -   SMO: " .. (Sync.SmoFor(pack) or "not listed")
				.. "\n\n" .. why .. "\n\n"

			if state.syncNote then
				body = body .. state.syncNote
			elseif pack.dir == nil then
				body = body .. "This pack's folder could not be found, so nothing can be "
					.. "written for it."
			elseif canWrite then
				-- the value itself is the radio row below, not a sentence
				body = body .. (pack.syncOurs and "Change what this pack is recorded as:"
						or "Record what this pack really is:")
					.. "\n\n"
					.. "If you know this pack's sync, set it here and a Pack.ini is "
					.. "written saying so. Packs made before Pack.ini existed are ITG, "
					.. "which is why this starts on ITG."
			else
				body = body .. "It came with its own " .. (pack.syncFile or "Pack.ini")
					.. ", so the browser leaves it alone."
			end

			local hint = "&BACK; close"
			if state.syncNote then
				hint = "&START;&BACK; OK"
			elseif canWrite then
				hint = "&MENULEFT;&MENURIGHT; ITG / NULL    &START; write Pack.ini    &BACK; close"
			end
			return "Pack Sync", body, hint
		end, 320,
		function()
			local pack = state.syncPack
			if state.syncNote then return { "OK" }, 1 end
			if not pack then return nil end
			if pack.dir == nil or (pack.sync ~= nil and not pack.syncOurs) then return nil end
			return { "ITG  (+9ms)", "NULL  (0ms)" },
				(state.syncChoice == "ITG") and 1 or 2
		end, nil, true)

	local DL_H = 200
	local function Watched()
		return state.dlWatch and state.downloads[state.dlWatch] or nil
	end
	af[#af+1] = DialogFrame("DownloadDialog",
		function() return Watched() ~= nil end,
		function()
			local dl = Watched()
			if not dl then return "", "" end
			local name = tostring(dl.name or "")
			if dl.status == "error" then
				return "Download Failed", name .. "\n\n" .. tostring(dl.msg or "something went wrong"),
					"&START;&BACK; close"
			end
			local title = dl.patch and "Updating"
				or (dl.single and "Getting a Song" or "Downloading")
			if dl.status == "installing" then
				return title, name .. "\n\nInstalling...", ""
			end
			if dl.cancelling then
				return title, name .. "\n\nCancelling...", ""
			end
			-- FormatBytes has nothing to say for 0, and a download can sit at 0
			-- for seconds while the art ahead of it on the connection comes in
			local cur = tonumber(dl.cur) or 0
			local got = cur > 0 and FormatBytes(cur) or "0 MB"
			local size = (tonumber(dl.total) or 0) > 0
				and (got .. " of " .. FormatBytes(dl.total)) or (got .. " so far")
			local body = name .. "\n" .. size
			if dl.into then body = body .. "\ninto " .. dl.into end
			local hint = state.dlCancelArmed
				and "&BACK; again to cancel it    &START; keep downloading"
				or "&BACK; cancel"
			return title, body, hint
		end, DL_H)

	-- its progress bar, above the key line
	do
		local BAR_W, BAR_Y = LO.DIALOG_W - 96, DL_H/2 - 40
		local function Showing()
			local dl = Watched()
			return state.open and not state.textEntryOpen and dl ~= nil
				and dl.status ~= "error"
		end
		-- -1 while the size is not known; unpacking is a download that is in
		local function Fraction()
			local dl = Watched()
			if not dl then return -1 end
			if dl.status == "installing" or dl.status == "done" then return 1 end
			local total = tonumber(dl.total) or 0
			if total <= 0 then return -1 end
			return Clamp((tonumber(dl.cur) or 0) / total, 0, 1)
		end

		af[#af+1] = Def.Quad{
			InitCommand = function(self)
				self:xy(LO.W/2, LO.H/2 + BAR_Y):setsize(BAR_W, 5)
				self:diffuse(1, 1, 1, 0.14):visible(false)
			end,
			SMORefreshMessageCommand = function(self) self:visible(Showing()) end,
		}
		af[#af+1] = Def.Quad{
			InitCommand = function(self)
				self:horizalign(left):xy(LO.W/2 - BAR_W/2, LO.H/2 + BAR_Y)
				self:setsize(0, 5):visible(false)
			end,
			SMORefreshMessageCommand = function(self)
				self:visible(Showing())
				if not Showing() then return end
				local frac = Fraction()
				self:diffuse(AccentColor())
				if frac < 0 then
					-- nothing to measure yet: a sliver that breathes, so the
					-- bar reads as working rather than as stuck at zero
					local beat = 0.5 + 0.5 * math.sin(GetTimeSinceStart() * 3)
					self:diffusealpha(0.35 + 0.3 * beat)
					self:setsize(math.max(4, BAR_W * 0.12), 5)
					self:x(LO.W/2 - BAR_W/2 + (BAR_W - BAR_W*0.12) * beat)
				else
					self:diffusealpha(0.95)
					self:x(LO.W/2 - BAR_W/2)
					self:setsize(math.max(2, BAR_W * frac), 5)
				end
			end,
		}
	end
end
