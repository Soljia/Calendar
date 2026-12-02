--!strict
-- HTTP client for the external link backend. The backend runs the Discord /
-- Steam / Epic sign-in (OAuth / OpenID) outside Roblox and issues a one-time
-- code bound to the verified account. See README.md for the contract.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.AccountLink.Config)
local Logic = require(ReplicatedStorage.Shared.AccountLink.Logic)
local Types = require(ReplicatedStorage.Shared.AccountLink.Types)

local LinkBackend = {}

local apiKey: Secret? = nil

function LinkBackend.init()
	local ok, secretOrErr = pcall(function()
		return HttpService:GetSecret(Config.Backend.ApiKeySecretName)
	end)
	if ok then
		apiKey = secretOrErr
	else
		warn(`[AccountLink] Secret "{Config.Backend.ApiKeySecretName}" unavailable; linking disabled: {secretOrErr}`)
	end
end

local function parseAccount(body: unknown): Types.VerifiedAccount?
	if type(body) ~= "table" then
		return nil
	end
	local data = body :: { [string]: unknown }
	local provider = data.provider
	local externalId = data.externalId
	local displayName = data.displayName
	local createdAt = data.createdAt

	if not Logic.isProvider(provider) then
		return nil
	end
	if type(externalId) ~= "string" or #externalId == 0 or #externalId > 40 then
		return nil
	end
	if not string.match(externalId, "^[%w_%-]+$") then
		return nil
	end
	if type(displayName) ~= "string" then
		displayName = ""
	end
	if createdAt ~= nil and type(createdAt) ~= "number" then
		createdAt = nil
	end

	return {
		provider = provider :: Types.Provider,
		externalId = externalId,
		displayName = string.sub(displayName :: string, 1, 64),
		createdAt = createdAt :: number?,
	}
end

-- Atomically consumes a link code on the backend.
-- Returns (account, nil) on success or (nil, reason) on failure.
function LinkBackend.redeem(code: string, robloxUserId: number): (Types.VerifiedAccount?, Types.FailReason?)
	local key = apiKey
	if key == nil then
		return nil, "ServiceUnavailable"
	end

	local ok, response = pcall(function()
		return HttpService:RequestAsync({
			Url = `{Config.Backend.BaseUrl}/v1/link-codes/{HttpService:UrlEncode(code)}/redeem`,
			Method = "POST",
			Headers = {
				["Content-Type"] = "application/json",
				["Authorization"] = key:AddPrefix("Bearer "),
			},
			Body = HttpService:JSONEncode({ robloxUserId = robloxUserId }),
		})
	end)

	if not ok then
		warn(`[AccountLink] Backend request failed: {response}`)
		return nil, "ServiceUnavailable"
	end

	if response.StatusCode == 404 or response.StatusCode == 410 then
		return nil, "CodeNotFound"
	end
	if not response.Success then
		warn(`[AccountLink] Backend returned {response.StatusCode}`)
		return nil, "ServiceUnavailable"
	end

	local decodedOk, body = pcall(function()
		return HttpService:JSONDecode(response.Body)
	end)
	local account = if decodedOk then parseAccount(body) else nil
	if account == nil then
		warn("[AccountLink] Backend returned a malformed account")
		return nil, "ServiceUnavailable"
	end
	return account, nil
end

return LinkBackend
