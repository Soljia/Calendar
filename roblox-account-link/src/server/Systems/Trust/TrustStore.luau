--!strict
-- Persistence for trust records. Every write is a single UpdateAsync.

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Trust.Config)
local Logic = require(ReplicatedStorage.Shared.Trust.Logic)
local Retry = require(ServerScriptService.Server.Util.Retry)

local TrustStore = {}

local store = DataStoreService:GetDataStore(Config.DataStoreName)

local function key(userId: number): string
	return `user_{userId}`
end

-- Applies mutate to the stored record atomically. Returns the new record or nil.
local function update(label: string, userId: number, mutate: (Logic.Record) -> ()): Logic.Record?
	local saved: Logic.Record? = nil
	local ok = Retry.call(`Trust:{label}`, function()
		return store:UpdateAsync(key(userId), function(raw: unknown)
			local record = Logic.migrate(raw)
			mutate(record)
			saved = record
			return record
		end)
	end)
	return if ok then saved else nil
end

-- Loads the record, recording first-seen and grandfathering if it qualifies.
function TrustStore.touch(userId: number, now: number, cutoff: number?): Logic.Record?
	return update("touch", userId, function(record)
		Logic.touch(record, now, cutoff)
	end)
end

function TrustStore.applyLegacyResult(userId: number, qualifies: boolean, now: number): Logic.Record?
	return update("legacy", userId, function(record)
		record.legacyChecked = true
		if qualifies and not record.grandfathered then
			record.grandfathered = true
			record.grandfatheredAt = now
			record.grandfatherSource = "LegacyData"
		end
	end)
end

function TrustStore.setManual(
	userId: number,
	level: Logic.Level?,
	reason: string?,
	byUserId: number?,
	now: number
): Logic.Record?
	return update("manual", userId, function(record)
		record.manualLevel = level
		record.manualReason = if level then reason else nil
		record.manualBy = if level then byUserId else nil
		record.manualAt = if level then now else nil
	end)
end

-- Returns (ok, createdTimeMs). createdTimeMs is nil when the player has no
-- data in that store. ok is false only when the read itself failed.
function TrustStore.legacyKeyCreatedTime(legacy: Config.LegacyDataStore, userId: number): (boolean, number?)
	local legacyStore = DataStoreService:GetDataStore(legacy.name, legacy.scope)
	local ok, info = Retry.call("Trust:legacyRead", function()
		local value, keyInfo = legacyStore:GetAsync(string.format(legacy.keyFormat, userId))
		if value == nil or keyInfo == nil then
			return false
		end
		return (keyInfo :: DataStoreKeyInfo).CreatedTime
	end)
	if not ok then
		return false, nil
	end
	return true, if type(info) == "number" then info else nil
end

return TrustStore
