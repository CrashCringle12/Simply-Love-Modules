
local CB = ...

local function BrowserActor()
	local af = CB.Screen.Frame()
	CB.Screen.HiddenHelpers(af)

	-- Everything visible hangs from this one, so that typing a search can
	-- hide the lot with a single flag.
	local ui = CB.Screen.Container()

	-- Drawn first, so everything else lands on top.
	CB.Screen.DownloadTicker(ui)
	CB.Screen.Tabs(ui)
	CB.Screen.FeaturedGrid(ui)

	-- Built now, added further down: these three are the foreground.
	local listAF = CB.Screen.PackRows()
	local pane, HIST_MAX_BARS = CB.Screen.InfoPane()
	local detail = CB.Screen.DetailPage(HIST_MAX_BARS)

	-- The views that take the featured grid's place, each hiding itself
	-- unless its own tab is the one showing.
	CB.Screen.ContextBand(ui)
	CB.Screen.YearPicker(ui)
	CB.Screen.InstalledView(ui)
	CB.Screen.RipPacks(ui)
	CB.Screen.DoublesView(ui)

	-- The hints along the bottom, and then the list and its pane on top of
	-- everything added so far.
	CB.Screen.FooterHints(ui, listAF, pane)

	-- The chart preview belongs to the detail page, and puts the detail page
	-- itself on last -- it covers the whole screen when it is open.
	CB.Screen.ChartWindow(ui, detail)

	-- Above the browser rather than inside it: a dialog has to cover the
	-- screen it is asking about, and a toast has to be readable over both.
	CB.Screen.Dialogs(af, ui)
	CB.Screen.Toast(af)

	return af
end

CB.BrowserActor = BrowserActor
