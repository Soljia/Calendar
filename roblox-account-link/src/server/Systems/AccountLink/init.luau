--!strict
-- AccountLink: links a Roblox player to Discord, Steam and Epic accounts.
--
-- Flow: the player signs in with the provider on your website / Discord bot
-- (outside Roblox), gets a one-time code, and types it in game. The server
-- redeems the code with the backend, checks the external account's age
-- against that provider's minimum (Config.Providers), makes sure the account
-- isn't linked to another Roblox user, and saves the link.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.AccountLink.Config)
local Logic = require(ReplicatedStorage.Shared.AccountLink.Logic)
local Types = require(ReplicatedStorage.Shared.AccountLink.Types)
local LinkBackend = require(script.LinkBackend)
local LinkStore = require(script.LinkStore)

type Window = { count: number, startedAt: number }

type PlayerState = {
	loaded: boolean,
	record: Types.LinkRecord?,
	busy: boolean,
	windows: { [string]: Window },
}

local AccountLink = {}

local states: { [Player]: PlayerState } = {}

local linksChanged = Instance.new("BindableEvent")
-- Fires (player) after a player's links load or change. Trust listens to this.
AccountLink.LinksChanged = linksChanged.Event

-- Remote names, shared with the client controller.
AccountLink.REMOTES_FOLDER = "AccountLinkRemotes"

local function fail(reason: Types.FailReason, extra: { [string]: any }?): Types.ActionResult
	local result: Types.ActionResult = { ok = false, reason = reason }
	if extra then
		for k, v in extra do
			(result :: any)[k] = v
		end
	end
	return result
end

local function allow(state: PlayerState, action: string, limit: Config.RateLimit): boolean
	local now = os.clock()
	local window = state.windows[action]
	if window == nil or now - window.startedAt >= limit.windowSeconds then
		state.windows[action] = { count = 1, startedAt = now }
		return true
	end
	if window.count >= limit.max then
		return false
	end
	window.count += 1
	return true
end

local function snapshot(state: PlayerState?): Types.LinkState
	local minAgeDays: { [string]: number } = {}
	for provider, rule in Config.Providers do
		minAgeDays[provider] = rule.minAccountAgeDays
	end

	local links: { [string]: Types.PublicLink } = {}
	local record = state and state.record
	if record then
		for provider, link in record.links do
			links[provider] = { displayName = link.displayName, linkedAt = link.linkedAt }
		end
	end

	return {
		loaded = state ~= nil and state.loaded,
		links = links,
		minAgeDays = minAgeDays,
	}
end

-- Runs fn with the player's busy flag held, so one player can't run two
-- link operations at once (e.g. double-redeem racing across yields).
local function exclusive(state: PlayerState, fn: () -> Types.ActionResult): Types.ActionResult
	if state.busy then
		return fail("Busy")
	end
	state.busy = true
	local ok, result = pcall(fn)
	state.busy = false
	if not ok then
		warn(`[AccountLink] {result}`)
		return fail("ServiceUnavailable")
	end
	return result
end

-- Core link path, shared by code redemption and QA tooling.
-- Assumes the caller holds the busy flag. trustCreatedAt skips deriving the
-- Discord creation time from the ID (QA tooling uses fake IDs).
local function linkVerifiedLocked(
	player: Player,
	state: PlayerState,
	account: Types.VerifiedAccount,
	trustCreatedAt: boolean
): Types.ActionResult
	local provider = account.provider
	local rule = Config.Providers[provider]
	if rule == nil then
		return fail("UnknownProvider")
	end

	local record = state.record
	if record == nil then
		return fail("NotLoaded")
	end
	if record.links[provider] ~= nil then
		return fail("AlreadyLinked", { provider = provider })
	end

	-- Discord encodes creation time in the user ID; trust that over anything else.
	local createdAt = account.createdAt
	if provider == "Discord" and not trustCreatedAt then
		createdAt = Logic.discordSnowflakeToUnixSeconds(account.externalId)
	end

	local allowed, reason, ageDays = Logic.evaluateAge(createdAt, rule, os.time())
	if not allowed then
		return fail(reason :: Types.FailReason, {
			provider = provider,
			requiredDays = rule.minAccountAgeDays,
			accountAgeDays = if ageDays then math.floor(ageDays) else nil,
		})
	end

	local claim = LinkStore.claimIndex(provider, account.externalId, player.UserId)
	if claim == "Taken" then
		return fail("LinkedToAnotherPlayer", { provider = provider })
	elseif claim ~= "Claimed" then
		return fail("ServiceUnavailable")
	end

	local saved = LinkStore.saveLink(player.UserId, provider, {
		externalId = account.externalId,
		displayName = account.displayName,
		createdAt = createdAt,
		linkedAt = os.time(),
	})
	if saved == nil then
		LinkStore.releaseIndex(provider, account.externalId, player.UserId)
		return fail("ServiceUnavailable")
	end

	state.record = saved
	linksChanged:Fire(player)
	return { ok = true, provider = provider, state = snapshot(state) }
end

local function onGetState(player: Player): Types.LinkState?
	local state = states[player]
	if state == nil or not allow(state, "GetState", Config.RateLimits.GetState) then
		return nil
	end
	return snapshot(state)
end

local function onRedeem(player: Player, rawCode: unknown): Types.ActionResult
	local state = states[player]
	if state == nil then
		return fail("NotLoaded")
	end
	if not allow(state, "Redeem", Config.RateLimits.Redeem) then
		return fail("RateLimited")
	end
	local code = Logic.normalizeCode(rawCode, Config.CodeLength, Config.CodeAlphabet)
	if code == nil then
		return fail("InvalidCode")
	end
	if not state.loaded then
		return fail("NotLoaded")
	end

	return exclusive(state, function()
		local account, reason = LinkBackend.redeem(code, player.UserId)
		if account == nil then
			return fail(reason or "ServiceUnavailable")
		end
		return linkVerifiedLocked(player, state, account, false)
	end)
end

local function onUnlink(player: Player, provider: unknown): Types.ActionResult
	local state = states[player]
	if state == nil then
		return fail("NotLoaded")
	end
	if not allow(state, "Unlink", Config.RateLimits.Unlink) then
		return fail("RateLimited")
	end
	if not Logic.isProvider(provider) then
		return fail("UnknownProvider")
	end
	if not state.loaded or state.record == nil then
		return fail("NotLoaded")
	end
	local providerName = provider :: string

	return exclusive(state, function()
		local record = state.record
		if record == nil or record.links[providerName] == nil then
			return fail("NotLinked", { provider = providerName })
		end
		local saved, removed = LinkStore.removeLink(player.UserId, providerName)
		if saved == nil then
			return fail("ServiceUnavailable")
		end
		if removed then
			LinkStore.releaseIndex(providerName, removed.externalId, player.UserId)
		end
		state.record = saved
		linksChanged:Fire(player)
		return { ok = true, provider = providerName, state = snapshot(state) }
	end)
end

local function onPlayerAdded(player: Player)
	local state: PlayerState = { loaded = false, record = nil, busy = false, windows = {} }
	states[player] = state

	local ok, record = LinkStore.load(player.UserId)
	if states[player] ~= state then
		return -- player left while loading
	end
	if ok then
		state.record = record
		state.loaded = true
		linksChanged:Fire(player)
	end
	-- If loading failed, the player can play but can't link; actions return NotLoaded.
end

-- Public API ---------------------------------------------------------------

function AccountLink.getLinks(player: Player): { [string]: Types.StoredLink }
	local state = states[player]
	local record = state and state.record
	return if record then table.clone(record.links) else {}
end

function AccountLink.isLinked(player: Player, provider: Types.Provider): boolean
	local state = states[player]
	local record = state and state.record
	return record ~= nil and record.links[provider] ~= nil
end

-- Links an account that has already been verified. Still enforces the age
-- rule and the one-Roblox-user-per-account rule. Used by QA tooling.
function AccountLink.linkVerified(
	player: Player,
	account: Types.VerifiedAccount,
	trustCreatedAt: boolean?
): Types.ActionResult
	local state = states[player]
	if state == nil or not state.loaded then
		return fail("NotLoaded")
	end
	return exclusive(state, function()
		return linkVerifiedLocked(player, state, account, trustCreatedAt == true)
	end)
end

function AccountLink.unlink(player: Player, provider: Types.Provider): Types.ActionResult
	local state = states[player]
	if state then
		state.windows.Unlink = nil -- internal callers aren't rate limited
	end
	return onUnlink(player, provider)
end

-- Lifecycle ----------------------------------------------------------------

function AccountLink.init()
	LinkBackend.init()

	local folder = Instance.new("Folder")
	folder.Name = AccountLink.REMOTES_FOLDER

	local getState = Instance.new("RemoteFunction")
	getState.Name = "GetState"
	getState.OnServerInvoke = onGetState
	getState.Parent = folder

	local redeem = Instance.new("RemoteFunction")
	redeem.Name = "Redeem"
	redeem.OnServerInvoke = onRedeem
	redeem.Parent = folder

	local unlink = Instance.new("RemoteFunction")
	unlink.Name = "Unlink"
	unlink.OnServerInvoke = onUnlink
	unlink.Parent = folder

	-- QA only: never created outside Studio, so it doesn't exist in live servers.
	if RunService:IsStudio() then
		local dev = Instance.new("RemoteFunction")
		dev.Name = "Dev"
		dev.OnServerInvoke = function(player: Player, action: unknown, provider: unknown, daysOld: unknown)
			if action == "forceLink" and Logic.isProvider(provider) and type(daysOld) == "number" then
				return AccountLink.linkVerified(player, {
					provider = provider :: Types.Provider,
					externalId = `dev{player.UserId}`,
					displayName = `Dev {provider}`,
					createdAt = os.time() - math.floor(daysOld * 86400),
				}, true)
			elseif action == "unlink" and Logic.isProvider(provider) then
				return AccountLink.unlink(player, provider :: Types.Provider)
			end
			return fail("UnknownProvider")
		end
		dev.Parent = folder
	end

	folder.Parent = ReplicatedStorage
end

function AccountLink.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
end

return AccountLink
