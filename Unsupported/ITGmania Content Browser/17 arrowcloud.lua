
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local CanReach          = CB.CanReach
local EnsureRecentIndex = CB.EnsureRecentIndex
local FEAT              = CB.FEAT
local LEVEL             = CB.LEVEL
local NormalizeName     = CB.NormalizeName
local Refresh           = CB.Refresh
local SMO_BASE          = CB.SMO_BASE
local RefreshLevelView  = CB.RefreshLevelView
local Upstream          = CB.Upstream
local UrlAllowed        = CB.UrlAllowed
local state             = CB.state

local function FeaturedResolve(...) return CB.FeaturedResolve(...) end
local function FeaturedStep(...) return CB.FeaturedStep(...) end

-- Declared here and filled in below. Other parts reach these through the
-- shared table, so they see the finished thing rather than this nil.
local FetchArrowcloud

local ARROWCLOUD_URL = "https://api.arrowcloud.dance/packs"
	.. "?page=%d&limit=100&orderBy=popularity&orderDirection=desc"

FetchArrowcloud = function()
	local ac = state.arrowcloud
	if ac.status ~= "idle" then return end
	if not CanReach(string.format(ARROWCLOUD_URL, 1)) then
		ac.status = "blocked"
		ac.deep = "failed"
		return
	end

	ac.status = "loading"
	ac.deep = "loading"
	ac.pending = 3

	for page = 1, 3 do
		NETWORK:HttpRequest{
			url = Upstream(string.format(ARROWCLOUD_URL, page)),
			connectTimeout = 10,
			transferTimeout = 30,
			onResponse = function(response)
				local ok, data = false, nil
				if response.error == nil and response.statusCode == 200 then
					ok, data = pcall(JsonDecode, response.body)
				end
				if ok and type(data) == "table" and type(data.data) == "table" then
					local index = 0
					for entry in ivalues(data.data) do
						index = index + 1
						if type(entry.name) == "string" then
							local key = NormalizeName(entry.name)
							-- first mention wins, so a duplicate name keeps its
							-- better rank; that leaves holes in `ranked`
							if key ~= "" and not ac.keys[key] then
								local rank = (page - 1) * 100 + index
								ac.keys[key] = rank
								ac.ranked[rank] = key
								ac.count = ac.count + 1
							end
							if key ~= "" and type(entry.createdAt) == "string" then
								ac.created[key] = entry.createdAt:sub(1, 10)
							end
							if key ~= "" and not ac.banner[key] then
								-- the small and medium variants are usually null
								ac.banner[key] = entry.smBannerUrl or entry.mdBannerUrl
									or entry.bannerUrl
							end
							if key ~= "" and ac.packId[key] == nil then
								ac.packId[key] = entry.id
							end
						end
					end
				end

				if page == 1 then
					ac.status = (ac.count > 0) and "ready" or "failed"
					FeaturedStep()
					FeaturedResolve()
				end

				ac.pending = ac.pending - 1
				if ac.pending <= 0 then
					ac.deep = (ac.count > 0) and "ready" or "failed"
					if RefreshLevelView then RefreshLevelView() end
				end
				Refresh()
			end,
		}
	end
end

local function FetchArrowcloudNew()
	local ac = state.arrowcloud
	if ac.newStatus ~= "idle" then return end
	local url = "https://api.arrowcloud.dance/packs"
		.. "?page=%d&limit=100&orderBy=createdAt&orderDirection=desc"
	if not CanReach(string.format(url, 1)) then
		ac.newStatus = "failed"
		return
	end

	ac.newStatus = "loading"
	ac.newPending = 3
	for page = 1, 3 do
		NETWORK:HttpRequest{
			url = Upstream(string.format(url, page)),
			connectTimeout = 10,
			transferTimeout = 30,
			onResponse = function(response)
				local ok, data = false, nil
				if response.error == nil and response.statusCode == 200 then
					ok, data = pcall(JsonDecode, response.body)
				end
				if ok and type(data) == "table" and type(data.data) == "table" then
					for entry in ivalues(data.data) do
						if type(entry.name) == "string" then
							local key = NormalizeName(entry.name)
							if key ~= "" then
								ac.fresh[key] = true
								if type(entry.createdAt) == "string" then
									ac.created[key] = entry.createdAt:sub(1, 10)
								end
								if not ac.banner[key] then
									ac.banner[key] = entry.smBannerUrl or entry.mdBannerUrl
										or entry.bannerUrl
								end
							end
						end
					end
				end
				ac.newPending = ac.newPending - 1
				if ac.newPending <= 0 then
					ac.newStatus = "ready"
					FeaturedStep()
					FeaturedResolve()
				end
				Refresh()
			end,
		}
	end
end

-- When a pack was actually released, as opposed to when SMO's row was last
-- touched. nil when arrowcloud has never heard of it.
local function ArrowcloudReleased(pack)
	return state.arrowcloud.created[NormalizeName(pack.name)]
end

-- true / false, or nil while the ranking is still on its way.  Ranks past the
-- featured gate read as false, exactly as an unknown name does.
local function ArrowcloudApproved(pack)
	local ac = state.arrowcloud
	if ac.status ~= "ready" then return nil end
	local rank = ac.keys[NormalizeName(pack.name)]
	return rank ~= nil and rank <= LEVEL.FEAT_RANK
end

local function FetchAuthorPacks(name, cb)
	local entry = state.authorPacks[name]
	if entry then
		if entry.status == "loading" then
			entry.waiting[#entry.waiting+1] = cb
		else
			cb(entry)
		end
		return
	end

	entry = { status = "loading", ids = {}, waiting = { cb } }
	state.authorPacks[name] = entry

	local function finish(status)
		entry.status = status
		local waiting = entry.waiting
		entry.waiting = {}
		for fn in ivalues(waiting) do fn(entry) end
	end

	if not UrlAllowed() then finish("failed") return end

	local query = NETWORK:EncodeQueryParameters{
		["query"] = name,
		["type"]  = "credit",
		["exact"] = "1",
	}
	NETWORK:HttpRequest{
		url = Upstream(SMO_BASE .. "/api/search/?" .. query),
		connectTimeout = 10,
		transferTimeout = 30,
		onResponse = function(response)
			local ok, data = false, nil
			if response.error == nil and response.statusCode == 200 then
				ok, data = pcall(JsonDecode, response.body)
			end
			if ok and type(data) == "table" and type(data.results) == "table" then
				for result in ivalues(data.results) do
					local id = tonumber(result.id)
					if id then entry.ids[#entry.ids+1] = string.format("%d", id) end
				end
				finish("ready")
			else
				finish("failed")
			end
			Refresh()
		end,
	}
end

-- how many OTHER packs by this charter fall inside the recency window
local function AuthorRecentCount(entry, packId)
	local idx = state.recentIndex
	local n = 0
	for id in ivalues(entry.ids) do
		if id ~= packId then
			local date = idx.dates[id]
			if date and date >= idx.cutoff then n = n + 1 end
		end
	end
	return n
end

-- "accept" / "reject" / "unknown" (nobody identifiable) / "wait" (still loading)
local function CandidateVerdict(cand)
	local f = state.featured
	if (cand.tier or 1) >= 2 then return "accept" end

	if f.mode ~= "keyboard" then
		local approved = ArrowcloudApproved(cand.pack)
		if approved ~= nil then
			return approved and "accept" or "reject"
		end
		if state.arrowcloud.status == "loading" then return "wait" end
	end

	-- ranking unreachable: fall back to the spread and charter rules
	if cand.spread then return "accept" end

	local idx = state.recentIndex
	if idx.status == "idle" then
		-- nothing started it, because the ranking was working when this build
		-- began; start it now and come back to this candidate
		EnsureRecentIndex()
		return "wait"
	end
	if idx.status == "loading" then return "wait" end
	if idx.status == "failed" then return "unknown" end

	local waiting, resolved = false, 0
	for name in ivalues(cand.authors) do
		local entry = state.authorPacks[name]
		if entry == nil or entry.status == "loading" then
			waiting = true
		elseif entry.status == "ready" then
			resolved = resolved + 1
			if AuthorRecentCount(entry, cand.pack.id) >= FEAT.AUTHOR_MIN then
				return "accept"
			end
		end
	end

	if waiting then return "wait" end
	if resolved == 0 then return "unknown" end
	return "reject"
end

CB.CandidateVerdict   = CandidateVerdict
CB.FetchArrowcloud    = FetchArrowcloud
CB.FetchArrowcloudNew = FetchArrowcloudNew
CB.FetchAuthorPacks   = FetchAuthorPacks
