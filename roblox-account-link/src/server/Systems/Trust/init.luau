--!strict
-- Trust: decides each player's trust level (Untrusted / Verified / Trusted).
--
--   Manual override (admin)            -> that level, beats everything
--   Grandfathered (existing player)    -> Trusted
--   Has a linked account (AccountLink) -> Verified
--   Otherwise                          -> Untrusted
--
-- The level is published as player attributes "TrustLevel" and "TrustSource"
-- so other systems (and the client UI) can read it. Other server systems
-- should gate features with Trust.meets(player, "Verified") etc.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Trust.Config)
local Logic = require(ReplicatedStorage.Shared.Trust.Logic)
local AccountLink = require(script.Parent.AccountLink)
local TrustStore = require(script.TrustStore)

local Trust = {}

local records: { [Player]: Logic.Record } = {}
local levels: { [Player]: Logic.Level } = {}

local changed = Instance.new("BindableEvent")
-- Fires (player, newLevel, source) whenever a player's level changes.
Trust.Changed = changed.Event

local function refresh(player: Player)
	if player.Parent == nil then
		return
	end
	local hasLink = next(AccountLink.getLinks(player)) ~= nil
	local level, source = Logic.computeLevel(records[player], hasLink)
	player:SetAttribute("TrustLevel", level)
	player:SetAttribute("TrustSource", source)
	if levels[player] ~= level then
		levels[player] = level
		changed:Fire(player, level, source)
	end
end

-- Checks the game's existing player-data stores once per player.
local function checkLegacy(player: Player, record: Logic.Record): Logic.Record
	local cutoff = Config.GrandfatherCutoff
	if record.grandfathered or record.legacyChecked or cutoff == nil or #Config.LegacyDataStores == 0 then
		return record
	end

	local qualifies = false
	for _, legacy in Config.LegacyDataStores do
		local ok, createdTimeMs = TrustStore.legacyKeyCreatedTime(legacy, player.UserId)
		if not ok then
			return record -- read failed; try again next join
		end
		if Logic.qualifiesByLegacyKey(createdTimeMs, cutoff) then
			qualifies = true
			break
		end
	end

	return TrustStore.applyLegacyResult(player.UserId, qualifies, os.time()) or record
end

local function load(player: Player)
	for attempt = 1, Config.LoadRetries do
		local record = TrustStore.touch(player.UserId, os.time(), Config.GrandfatherCutoff)
		if player.Parent == nil then
			return
		end
		if record then
			records[player] = record
			refresh(player)
			records[player] = checkLegacy(player, record)
			refresh(player)
			return
		end
		if attempt < Config.LoadRetries then
			task.wait(Config.LoadRetryDelaySeconds)
		end
	end
	warn(`[Trust] Could not load trust for {player.UserId}; treating as Untrusted (Loading) this session`)
end

-- Public API ---------------------------------------------------------------

-- Returns (level, source). source "Loading" means the record isn't loaded yet.
function Trust.getLevel(player: Player): (Logic.Level, Logic.Source)
	local hasLink = next(AccountLink.getLinks(player)) ~= nil
	return Logic.computeLevel(records[player], hasLink)
end

function Trust.meets(player: Player, required: Logic.Level): boolean
	local level = Trust.getLevel(player)
	return Logic.meets(level, required)
end

function Trust.isLoaded(player: Player): boolean
	return records[player] ~= nil
end

-- Admin override. level = nil clears it. Works for offline users too.
-- Wire this to your own admin tooling; there is no remote for it on purpose.
function Trust.setManual(userId: number, level: Logic.Level?, reason: string?, byUserId: number?): boolean
	if level ~= nil and not Logic.isLevel(level) then
		return false
	end
	local record = TrustStore.setManual(userId, level, reason, byUserId, os.time())
	if record == nil then
		return false
	end
	local player = Players:GetPlayerByUserId(userId)
	if player and records[player] then
		records[player] = record
		refresh(player)
	end
	return true
end

-- Lifecycle ----------------------------------------------------------------

function Trust.init()
	if Config.GrandfatherCutoff == nil then
		warn("[Trust] GrandfatherCutoff is not set; existing players are not grandfathered yet")
	end
	AccountLink.LinksChanged:Connect(refresh)
end

function Trust.start()
	Players.PlayerAdded:Connect(load)
	for _, player in Players:GetPlayers() do
		task.spawn(load, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		records[player] = nil
		levels[player] = nil
	end)
end

return Trust
