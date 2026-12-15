
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local InBrowsingMode = CB.InBrowsingMode
local InLevelView    = CB.InLevelView
local InstalledPack  = CB.InstalledPack
local InPackList     = CB.InPackList
local CurrentPack    = CB.CurrentPack
local LO             = CB.LO
local RIP            = CB.RIP
local ROWS           = CB.ROWS
local ScrollBar      = CB.ScrollBar
local Snd            = CB.Snd
local TabOrder       = CB.TabOrder
local UP             = CB.UP
local state          = CB.state

function CB.Screen.FooterHints(ui, listAF, pane)

	ui[#ui+1] = Def.BitmapText{
		Font = "Common Normal",
		InitCommand = function(self)
			self:xy(LO.W/2, LO.CONTENT_BOT + 15):zoom(0.55):diffuse(0.75, 0.75, 0.75, 1):maxwidth((LO.W - 200)/0.55)
		end,
		SMORefreshMessageCommand = function(self)
			-- the chip is on the header row, which every browsing view shares,
			-- so it is answered before the view is looked at
			if state.notice or state.dlWatch then
				-- the installer notice or a download's window is up, and it
				-- prints its own keys
				self:settext("")
			elseif state.zone == "update" and state.mode ~= "update" then
				if LO.UpdateActionable() then
					self:settext("&START; install it   &MENULEFT; back to the tabs   &BACK; exit")
				else
					self:settext("check the module browser for this update   &MENULEFT; back to the tabs   &BACK; exit")
				end
			elseif state.mode == "list" or InLevelView() then
				if state.zone == "tabs" then
					if TabOrder[state.tabIndex] == "search" then
						self:settext("&MENULEFT;&MENURIGHT; views    &START; type a search    &BACK; exit")
					else
						self:settext("&MENULEFT;&MENURIGHT; views   &MENUDOWN; browse   &SELECT; reload   &BACK; exit")
					end
				elseif state.zone == "featured" then
					self:settext("&MENULEFT;&MENURIGHT; browse    &MENUUP;&MENUDOWN; row    &START; details    &BACK; exit")
				elseif state.mode == "doubles" then
					-- two stages, two different sets of keys: the picker
					-- chooses a LIST, the rows browse inside the chosen one
					if state.doubles.zone ~= "rows" then
						self:settext("&MENULEFT;&MENURIGHT; pick a list   &MENUDOWN; browse it   &MENUUP; views   &SELECT; reload   &BACK; exit")
					else
						self:settext("&MENUUP;&MENUDOWN; browse   &MENULEFT;&MENURIGHT; page   &START; details   &SELECT; reload   &BACK; exit")
					end
				elseif InLevelView() then
					self:settext("&MENUUP;&MENUDOWN; browse   &MENULEFT;&MENURIGHT; page   &START; details   &SELECT; reload   &BACK; exit")
				else
					self:settext("&MENUUP;&MENUDOWN; browse   &MENULEFT;&MENURIGHT; page   &START; details   &SELECT; reload   &BACK; exit")
				end
			elseif state.mode == "year" then
				if state.zone == "tabs" then
					self:settext("&MENULEFT;&MENURIGHT; switch view    &MENUDOWN; pick a year    &BACK; exit")
				elseif state.zone == "years" then
					self:settext("&MENULEFT;&MENURIGHT; year   &MENUDOWN; packs   &MENUUP; views   &SELECT; reload   &BACK; exit")
				else
					self:settext("&MENUUP;&MENUDOWN; browse   &MENURIGHT; page   &START; details   &SELECT; reload   &BACK; exit")
				end
			elseif state.mode == "installed" then
				if state.zone == "tabs" then
					self:settext("&MENULEFT;&MENURIGHT; switch view    &MENUDOWN; your packs    &BACK; exit")
				else
					-- Start offers the update when SMO has a newer version
					local pack = InstalledPack()
					local p = pack and state.patches[pack.name]
					local start = (p and p.status == "outdated") and "update" or "fix sync"
					self:settext("&MENUUP;&MENUDOWN; packs   &MENULEFT;&MENURIGHT; page   &START; "
						.. start .. "   &SELECT; remove   &BACK; exit")
				end
			elseif state.mode == "rip" then
				if state.zone == "tabs" then
					self:settext("&MENULEFT;&MENURIGHT; switch view    &MENUDOWN; options    &BACK; exit")
				elseif state.rip.picking == "era" then
					self:settext("&MENUUP;&MENUDOWN; move   &START; choose   &SELECT; clear   &BACK; done")
				elseif state.rip.picking then
					self:settext("&MENUUP;&MENUDOWN; move   &MENULEFT;&MENURIGHT; page   &START; choose   &SELECT; clear   &BACK; done")
				else
					local key = RIP.ROWS[state.rip.row]
					if key == "rip" and state.rip.phase == "choosing" then
						self:settext("&MENULEFT;&MENURIGHT; keep or re-rip    &START; choose    &MENUUP; options    &BACK; exit")
					elseif key == "reset" then
						self:settext("&START; reset options    &MENUUP; options    &BACK; exit")
					elseif key == "rip" and RIP.Busy() then
						self:settext("&MENUUP; options    &BACK; exit")
					elseif key == "rip" then
						self:settext("&START; rip a pack    &MENUUP; options    &BACK; exit")
					elseif key == "typed" or key == "avoid" then
						self:settext("&START; type names   &SELECT; clear   &MENUUP;&MENUDOWN; options   &BACK; exit")
					elseif key == "era" then
						self:settext("&START; choose eras   &SELECT; any era   &MENUUP;&MENUDOWN; options   &BACK; exit")
					elseif key == "author" then
						self:settext("&START; choose authors   &SELECT; anyone   &MENUUP;&MENUDOWN; options   &BACK; exit")
					elseif key == "lo" or key == "hi" then
						self:settext("&MENULEFT;&MENURIGHT; change   &START; type it   &MENUUP;&MENUDOWN; options   &BACK; exit")
					else
						self:settext("&MENULEFT;&MENURIGHT; change   &MENUUP;&MENUDOWN; options   &BACK; exit")
					end
				end
			elseif state.mode == "detail" and state.libraryAsk then
				-- the library dialog is up over the page; it prints its own keys
				self:settext("")
			elseif state.mode == "detail" and LO.DetailLost(CurrentPack()) then
				self:settext("&SELECT; try again   &START; download   &BACK; back")
			elseif state.mode == "detail" then
				if Snd.ChartOn() then
					self:settext("&MENUUP;&MENUDOWN; difficulty    &SELECT;&START; stop the preview    &BACK; back")
				elseif Snd.Busy() then
					self:settext("&MENUUP;&MENUDOWN; songs    &SELECT;&START; stop the preview    &BACK; back")
				elseif state.detailZone == "download" then
					self:settext("&START; download this pack    &MENUDOWN; back to the songs    &BACK; back")
				else
					self:settext("&MENUUP;&MENUDOWN; songs   &SELECT; preview   &START; song options   &BACK; back")
				end
			elseif state.mode == "sync" or state.mode == "blocked" or state.mode == "confirm"
			       or state.mode == "reload" or state.mode == "removeconfirm"
			       or state.mode == "patchconfirm"
			       or state.mode == "update" then
				-- a dialog is up; it prints its own hint, so don't double it here
				self:settext("")
			else
				self:settext("")
			end

			if InBrowsingMode() and state.zone ~= "tabs" and state.mode ~= "update" then
				local text = self:GetText()
				if text:find("&BACK; exit", 1, true) then
					self:settext((text:gsub("&BACK; exit", "&BACK; back")))
				end
			end
		end,
	}

	ui[#ui+1] = ScrollBar(LO.LIST_X + LO.LIST_W + 3, LO.ListTop, ROWS*LO.ROW_H - 3, false,
		function()
			if not InPackList() then return nil end
			if state.filtered <= 0 then return nil end
			return state.filtered, ROWS, (state.page - 1) * ROWS
		end,
		math.sqrt)

	ui[#ui+1] = Def.BitmapText{
		Font = "Common Normal",
		InitCommand = function(self)
			self:horizalign(right):xy(LO.W - 8, LO.CONTENT_BOT + 15)
			self:zoom(0.4):diffuse(0.55, 0.55, 0.55, 0.85)
		end,
		SMORefreshMessageCommand = function(self)
			self:settext("v" .. UP.VERSION)
		end,
	}

	ui[#ui+1] = listAF
	ui[#ui+1] = pane
end
