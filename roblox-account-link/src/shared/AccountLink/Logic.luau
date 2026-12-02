--!strict
-- Pure logic for AccountLink: no Roblox services, no side effects.

local Logic = {}

local DISCORD_EPOCH_MS = 1420070400000
local TWO_POW_22 = 4194304
local SECONDS_PER_DAY = 86400
-- Tolerate small clock differences between the backend and Roblox servers.
local FUTURE_TOLERANCE_SECONDS = 300

export type AgeRule = {
	minAccountAgeDays: number,
	allowUnknownAge: boolean,
}

local PROVIDERS = table.freeze({ Discord = true, Steam = true, Epic = true })

function Logic.isProvider(value: unknown): boolean
	return type(value) == "string" and PROVIDERS[value] == true
end

-- Creation time (Unix seconds) encoded in a Discord user ID (snowflake).
-- IDs exceed 2^53, so instead of tonumber() we long-divide the decimal string
-- by 2^22 to get the exact millisecond timestamp.
function Logic.discordSnowflakeToUnixSeconds(id: unknown): number?
	if type(id) ~= "string" or #id < 15 or #id > 20 or not string.match(id, "^%d+$") then
		return nil
	end

	local quotient = 0
	local remainder = 0
	for i = 1, #id do
		local current = remainder * 10 + (string.byte(id, i) - 48)
		local digit = current // TWO_POW_22
		remainder = current - digit * TWO_POW_22
		quotient = quotient * 10 + digit
	end

	return (quotient + DISCORD_EPOCH_MS) // 1000
end

function Logic.accountAgeDays(createdAt: number, now: number): number
	return (now - createdAt) / SECONDS_PER_DAY
end

-- Returns (allowed, reason, ageDays). reason is "AccountTooNew" or "AgeUnavailable".
function Logic.evaluateAge(createdAt: number?, rule: AgeRule, now: number): (boolean, string?, number?)
	if createdAt == nil or createdAt ~= createdAt or createdAt > now + FUTURE_TOLERANCE_SECONDS then
		if rule.allowUnknownAge then
			return true, nil, nil
		end
		return false, "AgeUnavailable", nil
	end

	local age = Logic.accountAgeDays(createdAt, now)
	if age < rule.minAccountAgeDays then
		return false, "AccountTooNew", age
	end
	return true, nil, age
end

-- Cleans up a player-typed code. Returns nil if it can't be a valid code.
function Logic.normalizeCode(raw: unknown, length: number, alphabet: string): string?
	if type(raw) ~= "string" or #raw > 32 then
		return nil
	end
	local code = string.upper((string.gsub(raw, "[%s%-]", "")))
	if #code ~= length then
		return nil
	end
	for i = 1, #code do
		if not string.find(alphabet, string.sub(code, i, i), 1, true) then
			return nil
		end
	end
	return code
end

return Logic
