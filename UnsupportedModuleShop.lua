local t = {}

t.ModuleInfo = {
	Name = "Unsupported Module Shop",
	Description = "Adds unvetted modules to the module browser. These modules are unsupported; install them at your own risk.",
	Author = "Crash Cringle",
	Version = "1.0.0",
	Updated = "2026-12-15",
	RequiredHosts = { "api.github.com", "raw.githubusercontent.com" },
	Requirements = { Game = "ITGmania" },
}

t.ScreenSelectModule = Def.Actor{
	ModuleProvidersMessageCommand=function(self, params)
		params.Providers[#params.Providers+1] = LoadActor(
			THEME:GetPathB("ScreenSelectModule", "overlay/GitHub.lua"),
			{ Repository="CrashCringle12/Simply-Love-Modules", Branch="unsupported", Directory="Unsupported" })
	end,
}

return t
