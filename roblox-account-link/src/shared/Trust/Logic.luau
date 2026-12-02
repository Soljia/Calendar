--!strict
-- Pure trust-model logic: no Roblox services, no side effects.

local Logic = {}

export type Level = "Untrusted" | "Verified" | "Trusted"
export type Source = "Manual" | "Grandfathered" | "LinkedAccount" | "None" | "Loading"
export type GrandfatherSource = "FirstSeen" | "LegacyData"

export type Record = {
	version: number,
	firstSeenAt: number?,
	grandfathered: boolean,
	grandfatheredAt: number?,
	grandfatherSource: GrandfatherSource?,
	-- True once the legacy DataStores were checked (result can't change later).
	legacyChecked: boolean,
	-- Admin override; beats everything else, including grandfathering.
	manualLevel: Level?,
	manualReason: string?,
	manualBy: number?,
	manualAt: number?,
}

local RANK: { [string]: number } = table.freeze({ Untrusted = 0, Verified = 1, Trusted = 2 })

Logic.RECORD_VERSION = 1

function Logic.isLevel(value: unknown): boolean
	return type(value) == "string" and RANK[value] ~= nil
end

function Logic.newRecord(): Record
	return { version = Logic.RECORD_VERSION, grandfathered = false, legacyChecked = false }
end

-- Coerces whatever is stored into a valid record (handles nil / old versions).
function Logic.migrate(raw: unknown): Record
	local record = Logic.newRecord()
	if type(raw) ~= "table" then
		return record
	end
	local data = raw :: { [string]: any }
	record.firstSeenAt = if type(data.firstSeenAt) == "number" then data.firstSeenAt else nil
	record.grandfathered = data.grandfathered == true
	record.grandfatheredAt = if type(data.grandfatheredAt) == "number" then data.grandfatheredAt else nil
	record.grandfatherSource = data.grandfatherSource
	record.legacyChecked = data.legacyChecked == true
	record.manualLevel = if Logic.isLevel(data.manualLevel) then data.manualLevel else nil
	record.manualReason = if type(data.manualReason) == "string" then data.manualReason else nil
	record.manualBy = if type(data.manualBy) == "number" then data.manualBy else nil
	record.manualAt = if type(data.manualAt) == "number" then data.manualAt else nil
	return record
end

function Logic.qualifiesByFirstSeen(firstSeenAt: number?, cutoff: number?): boolean
	return cutoff ~= nil and firstSeenAt ~= nil and firstSeenAt < cutoff
end

-- createdTimeMs is DataStoreKeyInfo.CreatedTime (milliseconds).
function Logic.qualifiesByLegacyKey(createdTimeMs: number?, cutoff: number?): boolean
	return cutoff ~= nil and createdTimeMs ~= nil and createdTimeMs / 1000 < cutoff
end

-- Records a first sighting and grandfathers if it qualifies. Mutates and
-- returns the record; used inside an UpdateAsync transform.
function Logic.touch(record: Record, now: number, cutoff: number?): Record
	if record.firstSeenAt == nil then
		record.firstSeenAt = now
	end
	if not record.grandfathered and Logic.qualifiesByFirstSeen(record.firstSeenAt, cutoff) then
		record.grandfathered = true
		record.grandfatheredAt = now
		record.grandfatherSource = "FirstSeen"
	end
	return record
end

function Logic.computeLevel(record: Record?, hasVerifiedLink: boolean): (Level, Source)
	if record == nil then
		return "Untrusted", "Loading"
	end
	if record.manualLevel ~= nil then
		return record.manualLevel, "Manual"
	end
	if record.grandfathered then
		return "Trusted", "Grandfathered"
	end
	if hasVerifiedLink then
		return "Verified", "LinkedAccount"
	end
	return "Untrusted", "None"
end

function Logic.meets(level: Level, required: Level): boolean
	return RANK[level] >= RANK[required]
end

return Logic
