
local CB = ...

-- What this part uses from the parts before it. Everything named here was
-- set by a file that has already run; nothing here reaches forwards.
local BANNER_DIR = CB.BANNER_DIR
local SMO_BASE   = CB.SMO_BASE
local UrlAllowed = CB.UrlAllowed
local state      = CB.state

local BANNER_RETRY_SECS = 600

local BANNER_MAX_INFLIGHT = 3

local BannerPump   -- forward declaration (the download callback pumps again)

-- Upstream lives in the library part, which loads after this one, so it is
-- reached through the shared table at call time.
local function Upstream(...) return CB.Upstream(...) end

local function RelayFallback(url)
	local dl, web = CB.DlBase(), CB.WebBase()
	if dl == web or url:sub(1, #dl + 1) ~= dl .. "/" then return nil end
	return web .. url:sub(#dl + 1)
end

local function TurnedAway(response)
	if response.error ~= nil and ToEnumShortString(response.error) == "Cancelled" then return false end
	local code = tonumber(response.statusCode) or 0
	return response.error ~= nil or code == 0 or code >= 500 or code == 429 or code == 403
		or (code >= 300 and code < 400)
end

local function BannerFetch(url, from, name, cachePath, fallback)
	state.bannerBusy[url] = true
	state.bannerInFlight = state.bannerInFlight + 1
	NETWORK:HttpRequest{
		url = from,
		downloadFile = name,
		connectTimeout = 10,
		transferTimeout = 60,
		onResponse = function(response)
			state.bannerBusy[url] = nil
			state.bannerInFlight = math.max(0, state.bannerInFlight - 1)
			if response.error == nil and response.statusCode == 200
			   and FILEMAN:Copy("/Downloads/" .. name, cachePath) then
				state.banners[url] = cachePath
				state.bannerFailed[url] = nil
				MESSAGEMAN:Broadcast("SMOBannerReady")
			elseif fallback and TurnedAway(response) then
				BannerFetch(url, fallback, "relay-" .. name, cachePath, nil)
				return
			else
				state.bannerFailed[url] = GetTimeSinceStart()
			end
			BannerPump()
		end,
	}
end

local function BannerBegin(url)
	local absolute = url:match("^https?://") ~= nil
	local file = url:match("([%w%._%-]+)$")
	if not file then return false end
	if absolute then
		local dir = url:match("/([%w%._%-]+)/[%w%._%-]+$")
		file = (dir and (dir .. "_") or "ac_") .. file
	end
	local cachePath = BANNER_DIR .. file

	if FILEMAN:DoesFileExist(cachePath) then
		state.banners[url] = cachePath
		MESSAGEMAN:Broadcast("SMOBannerReady")
		return false          -- took no slot
	end

	BannerFetch(url, Upstream(absolute and url or (SMO_BASE .. url)), "smo_" .. file, cachePath,
		absolute and RelayFallback(url) or nil)
	return true
end

BannerPump = function()
	while state.bannerInFlight < BANNER_MAX_INFLIGHT and #state.bannerQueue > 0 do
		local url = table.remove(state.bannerQueue, 1)
		state.bannerQueued[url] = nil
		-- a cache hit takes no slot, so keep going in that case
		BannerBegin(url)
	end
end

local function RequestBanner(url, soon)
	if not url or state.banners[url] or state.bannerBusy[url] then return end
	if state.bannerQueued[url] then
		if soon then
			for i, queued in ipairs(state.bannerQueue) do
				if queued == url then
					table.remove(state.bannerQueue, i)
					break
				end
			end
			table.insert(state.bannerQueue, 1, url)
		end
		return
	end
	-- negative cache: don't hammer the server re-requesting failed banners
	-- on every refresh
	local failedAt = state.bannerFailed[url]
	if failedAt and GetTimeSinceStart() - failedAt < BANNER_RETRY_SECS then return end
	if not UrlAllowed() then return end

	state.bannerQueued[url] = true
	if soon then
		table.insert(state.bannerQueue, 1, url)
	else
		state.bannerQueue[#state.bannerQueue+1] = url
	end
	BannerPump()
end

-- a pack's banner url, falling back to the one scraped from its detail page
-- (CSV-sourced keyboard rows have no banner in the row data)
local function BannerUrlFor(pack)
	if not pack then return nil end
	if pack.banner then return pack.banner end
	local det = state.details[pack.id]
	return det and det.banner
end

local function PrefetchBanners()
	for i = #state.packs, 1, -1 do
		RequestBanner(BannerUrlFor(state.packs[i]), true)
	end
end

CB.BannerUrlFor    = BannerUrlFor
CB.PrefetchBanners = PrefetchBanners
CB.RequestBanner   = RequestBanner
