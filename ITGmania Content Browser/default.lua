-- Copyright (C) 2026 Rosewood <rosewoodsteps@gmail.com>
-- Licensed under GPL-3.0. See LICENSE.txt.

local path = "/" .. THEME:GetCurrentThemeDirectory():gsub("^/", "") .. "Modules/ITGmania Content Browser/"
local context = { Screen = {}, Path = path }
local parts = {
	"01 state.lua",
	"02 text.lua",
	"03 packs.lua",
	"04 queues.lua",
	"05 redraw.lua",
	"06 parse.lua",
	"07 banners.lua",
	"08 catalogue.lua",
	"09 search.lua",
	"10 pack page.lua",
	"11 library.lua",
	"12 sound.lua",
	"13 installed.lua",
	"14 featured pool.lua",
	"15 levels.lua",
	"16 years.lua",
	"17 arrowcloud.lua",
	"18 featured choice.lua",
	"19 downloads.lua",
	"20 network gate.lua",
	"21 input.lua",
	"22 title menu.lua",
	"23 layout.lua",
	"24 widgets.lua",
	"25 rip packs.lua",
	"26 screen - rip packs.lua",
	"30 screen.lua",
	"31 screen - frame.lua",
	"32 screen - hidden helpers.lua",
	"33 screen - container.lua",
	"34 screen - download ticker.lua",
	"35 screen - tabs.lua",
	"36 screen - featured grid.lua",
	"37 screen - pack rows.lua",
	"38 screen - info pane.lua",
	"39 screen - detail page.lua",
	"40 screen - context band.lua",
	"41 screen - year picker.lua",
	"42 screen - installed view.lua",
	"43 screen - doubles view.lua",
	"44 screen - footer hints.lua",
	"45 screen - chart window.lua",
	"46 screen - dialogs.lua",
	"47 screen - toast.lua",
}

local function ReadFile(filename)
	local file = RageFileUtil.CreateRageFile()
	local text
	if file:Open(filename, 1) then
		text = file:Read()
		file:Close()
	end
	file:destroy()
	return text
end

local function WriteFile(filename, text)
	local file = RageFileUtil.CreateRageFile()
	local success = file:Open(filename, 2)
	if success then
		success = file:Write(text) == #text
		file:Close()
	end
	file:destroy()
	return success
end

local function ValidPart(name)
	return name:match("^[%w _%-]+%.lua$") ~= nil
end

local function ReadOrder(text)
	local order = {}
	for name in text:gmatch("[^\r\n]+") do
		if not ValidPart(name) then return nil end
		order[#order+1] = name
	end
	return #order > 0 and order or nil
end

local savedOrder = ReadFile(path .. "LoadOrder.txt")
if savedOrder then parts = assert(ReadOrder(savedOrder), "Invalid Content Browser load order") end

-- Updates are staged before copying module files; setup scripts are never installed.
function context.InstallUpdate(zip)
	local staging = "/Cache/ITGmaniaContentBrowser/Update/" .. tostring(GetTimeSinceStart()):gsub("%.", "-") .. "/"
	if not FILEMAN:Unzip(zip, staging, 0) then return false end
	local entry = ReadFile(staging .. "ITGmania Content Browser.lua")
	if not entry then return false end
	local list = entry:match("local PARTS%s*=%s*{(.-)\n}")
	if not list then return false end
	local order = {}
	for name in list:gmatch('"([^"]+%.lua)"') do
		if not ValidPart(name) then return false end
		order[#order+1] = name
	end
	if #order == 0 then return false end
	local payload = {}
	local copyOrder = {}
	for _, name in ipairs(order) do copyOrder[#copyOrder+1] = name end
	copyOrder[#copyOrder+1] = "48 screens.lua"
	for _, name in ipairs(copyOrder) do
		local source = ReadFile(staging .. "ITGmania Content Browser/" .. name)
		if not source then return false end
		if name == "20 network gate.lua" then
			local count
			source, count = source:gsub('local dest = "/Themes/".-\n\t\t\tend\n\n\t\t\tUP.job = { phase = "done"',
				'if not CB.InstallUpdate(zip) then\n\t\t\t\tUP.job = { phase = "error", done = true, pct = -1, error = "the new version could not be saved" }\n\t\t\t\tRefresh()\n\t\t\t\treturn\n\t\t\tend\n\n\t\t\tUP.job = { phase = "done"', 1)
			if count ~= 1 then return false end
		elseif name == "23 layout.lua" then
			local count
			source, count = source:gsub('LO.ICONS = [^\r\n]+', 'LO.ICONS = CB.Path .. "ContentBrowserIcons/"', 1)
			if count ~= 1 then return false end
		end
		source = source:gsub("run the Content Browser installer again", "review and approve hosts in Network Permissions")
		source = source:gsub("run the installer to get this one", "check the module browser for this update")
		source = source:gsub("comes with the Content Browser installer %- run it once to update", "is available through the module browser")
		if name == "20 network gate.lua" then
			source = source:gsub("function UP.InstallerNotice%(%)%s*.-\nUP.MANIFEST", "function UP.InstallerNotice() return nil end\nUP.MANIFEST", 1)
		elseif name == "23 layout.lua" then
			source = source:gsub("function LO.SetupScript%(%)%s*.-\nend", 'function LO.SetupScript() return "approve hosts in Network Permissions" end', 1)
		elseif name == "46 screen - dialogs.lua" then
			source = source:gsub('local fix = "To fix it, close the game.-\n\t\t\treturn LO.BlockedTitle', 'local fix = "Review and approve hosts in Network Permissions in the operator menu."\n\t\t\treturn LO.BlockedTitle', 1)
		end
		payload[name] = source
	end
	for _, name in ipairs(copyOrder) do
		if not WriteFile(path .. name, payload[name]) then return false end
	end
	local icons = staging .. "ContentBrowserIcons/"
	for _, name in ipairs(FILEMAN:GetDirListing(icons, false, false)) do
		if name:match("^[%w_%-]+%.png$") or name:match("^[%w_%-]+%.wav$") then
			if not FILEMAN:Copy(icons .. name, path .. "ContentBrowserIcons/" .. name) then return false end
		end
	end
	if not WriteFile(path .. "LoadOrder.txt", table.concat(order, "\n")) then return false end
	return true
end

for _, name in ipairs(parts) do
	assert(loadfile(path .. name))(context)
end
local module = assert(loadfile(path .. "48 screens.lua"))(context)
module.ModuleInfo = {
	Name = "ITGmania Content Browser",
	Description = "Browse, preview, download, and manage song packs from within ITGmania.",
	Author = "GregTech (Rosewood)",
	Version = "0.17.0",
	Updated = "2026-12-15",
	RequiredHosts = {
		"stepmaniaonline.net",
		"api.arrowcloud.dance",
		"itgdb.net",
		"itgcontent.net",
		"dl.itgcontent.net",
		"raw.githubusercontent.com",
		"github.com",
	},
	Requirements = { Game = "ITGmania" },
}
return module
