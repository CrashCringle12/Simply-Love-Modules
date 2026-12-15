
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local ParsePackDetail = CB.ParsePackDetail
local Refresh         = CB.Refresh
local SMO_BASE        = CB.SMO_BASE
local UrlAllowed      = CB.UrlAllowed
local refs            = CB.refs
local state           = CB.state

-- Upstream lives in the library part, which loads after this one, so it is
-- reached through the shared table at call time.
local function Upstream(...) return CB.Upstream(...) end

local DETAIL_RETRY_SECS = 30

local DETAIL_DEADLINE = 45

local function DetailInFlight(packId)
	if not state.detailBusy[packId] then return false end
	local at = state.detailAt[packId]
	if at and GetTimeSinceStart() - at > DETAIL_DEADLINE then return false end
	return true
end

-- force=true bypasses the failure cooldown (used for explicit user actions)
local function FetchDetail(pack, cb, force)
	local existing = state.details[pack.id]
	if existing then
		if cb then cb(existing) end
		return
	end
	-- negative cache so a failing detail page isn't refetched in a loop by
	-- every UI refresh
	local failedAt = state.detailFailed[pack.id]
	if failedAt and not force and GetTimeSinceStart() - failedAt < DETAIL_RETRY_SECS then
		if cb then cb(nil) end
		return
	end
	if DetailInFlight(pack.id) then
		if cb then cb(nil) end
		return
	end
	if not UrlAllowed() then
		state.detailFailed[pack.id] = GetTimeSinceStart()
		state.detailBusy[pack.id] = nil
		if cb then cb(nil) end
		return
	end

	state.detailGen[pack.id] = (state.detailGen[pack.id] or 0) + 1
	local generation = state.detailGen[pack.id]
	state.detailBusy[pack.id] = true
	state.detailAt[pack.id] = GetTimeSinceStart()
	if refs.heart then refs.heart:playcommand("SMOArmHeartbeat") end
	NETWORK:HttpRequest{
		url = Upstream(SMO_BASE .. "/pack/" .. pack.id),
		connectTimeout = 10,
		transferTimeout = 30,
		onResponse = function(response)
			if state.detailGen[pack.id] ~= generation then
				-- a straggler from a request this one replaced
				if cb then cb(state.details[pack.id]) end
				return
			end
			state.detailBusy[pack.id] = nil
			state.detailAt[pack.id] = nil
			local det = nil
			if response.error == nil and response.statusCode == 200 then
				local ok, parsed = pcall(ParsePackDetail, response.body)
				if ok and parsed and (#parsed.songs > 0 or parsed.stats.charts) then
					state.details[pack.id] = parsed
					state.detailFailed[pack.id] = nil
					det = parsed
				end
			end
			if det == nil then
				state.detailFailed[pack.id] = GetTimeSinceStart()
			end
			if cb then cb(det) end
			Refresh()
		end,
	}
end

CB.DetailInFlight = DetailInFlight
CB.FetchDetail    = FetchDetail
