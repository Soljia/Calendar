--!strict
-- Persistence for account links. Every write is a single UpdateAsync, so no
-- session lock is needed. If your project already has a data layer
-- (ProfileStore etc.), move the per-user record into it and keep only the
-- global index here.

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.AccountLink.Config)
local Types = require(ReplicatedStorage.Shared.AccountLink.Types)

local LinkStore = {}

local RECORD_VERSION = 1
local MAX_ATTEMPTS = 4

local records = DataStoreService:GetDataStore(Config.DataStore.Records)
local index = DataStoreService:GetDataStore(Config.DataStore.Index)

local function recordKey(userId: number): string
	return `user_{userId}`
end

local function indexKey(provider: string, externalId: string): string
	return `{provider}:{externalId}`
end

local function newRecord(): Types.LinkRecord
	return { version = RECORD_VERSION, links = {} }
end

-- Coerces whatever is stored into a valid record (handles nil / old versions).
local function migrate(raw: unknown): Types.LinkRecord
	if type(raw) ~= "table" then
		return newRecord()
	end
	local data = raw :: { [string]: unknown }
	local links = if type(data.links) == "table" then data.links :: { [string]: Types.StoredLink } else {}
	return { version = RECORD_VERSION, links = links }
end

local function withRetry(label: string, fn: () -> any): (boolean, any)
	local lastErr: any = nil
	for attempt = 1, MAX_ATTEMPTS do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		lastErr = result
		if attempt < MAX_ATTEMPTS then
			task.wait(2 ^ (attempt - 1))
		end
	end
	warn(`[AccountLink] {label} failed after {MAX_ATTEMPTS} attempts: {lastErr}`)
	return false, lastErr
end

function LinkStore.load(userId: number): (boolean, Types.LinkRecord?)
	local ok, raw = withRetry("load", function()
		return records:GetAsync(recordKey(userId))
	end)
	if not ok then
		return false, nil
	end
	return true, migrate(raw)
end

-- Reserves an external account for one Roblox user.
-- Returns "Claimed", "Taken", or "Error".
function LinkStore.claimIndex(provider: string, externalId: string, userId: number): string
	local taken = false
	local ok = withRetry("claimIndex", function()
		taken = false
		return index:UpdateAsync(indexKey(provider, externalId), function(current: unknown)
			if current == nil or current == userId then
				return userId
			end
			taken = true
			return nil -- cancel the write
		end)
	end)
	if not ok then
		return "Error"
	end
	return if taken then "Taken" else "Claimed"
end

function LinkStore.releaseIndex(provider: string, externalId: string, userId: number): boolean
	-- UpdateAsync can't delete a key, so check ownership and remove it.
	local key = indexKey(provider, externalId)
	local ok = withRetry("releaseIndex", function()
		if index:GetAsync(key) == userId then
			index:RemoveAsync(key)
		end
		return true
	end)
	return ok
end

-- Returns the updated record, or nil on failure.
function LinkStore.saveLink(userId: number, provider: string, link: Types.StoredLink): Types.LinkRecord?
	local saved: Types.LinkRecord? = nil
	local ok = withRetry("saveLink", function()
		return records:UpdateAsync(recordKey(userId), function(raw: unknown)
			local record = migrate(raw)
			record.links[provider] = link
			saved = record
			return record
		end)
	end)
	return if ok then saved else nil
end

-- Returns (updatedRecord, removedLink); updatedRecord is nil on failure.
function LinkStore.removeLink(userId: number, provider: string): (Types.LinkRecord?, Types.StoredLink?)
	local saved: Types.LinkRecord? = nil
	local removed: Types.StoredLink? = nil
	local ok = withRetry("removeLink", function()
		return records:UpdateAsync(recordKey(userId), function(raw: unknown)
			local record = migrate(raw)
			removed = record.links[provider]
			record.links[provider] = nil
			saved = record
			return record
		end)
	end)
	if not ok then
		return nil, nil
	end
	return saved, removed
end

return LinkStore
