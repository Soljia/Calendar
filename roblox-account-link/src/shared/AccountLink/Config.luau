--!strict
-- Tunable settings for account linking (Discord / Steam / Epic).
-- The server is the only authority on these values; the client receives the
-- minimum ages it needs for display through the state snapshot.

export type ProviderRule = {
	displayName: string,
	-- Minimum age of the external account, in whole days, at the moment it is linked.
	minAccountAgeDays: number,
	-- What to do when the provider can't say when the account was created
	-- (private Steam profiles; Epic never exposes it). false = reject the link.
	allowUnknownAge: boolean,
}

export type RateLimit = {
	max: number,
	windowSeconds: number,
}

local Providers: { [string]: ProviderRule } = table.freeze({
	Discord = table.freeze({
		displayName = "Discord",
		minAccountAgeDays = 10,
		allowUnknownAge = false,
	}),
	Steam = table.freeze({
		displayName = "Steam",
		minAccountAgeDays = 10,
		allowUnknownAge = false,
	}),
	Epic = table.freeze({
		displayName = "Epic Games",
		minAccountAgeDays = 10,
		-- Epic doesn't return an account creation date, so with this set to
		-- false every Epic link is rejected. Set true to accept Epic links
		-- without an age check.
		allowUnknownAge = false,
	}),
})

local Config = table.freeze({
	Providers = Providers,
	-- Display order in the UI.
	ProviderOrder = table.freeze({ "Discord", "Steam", "Epic" }) :: { string },

	-- Link codes are issued by the backend after the player signs in with the
	-- provider outside Roblox, then typed into the game.
	CodeLength = 8,
	-- No 0/O, 1/I/L to avoid typos. Must match the backend's alphabet.
	CodeAlphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789",

	Backend = table.freeze({
		BaseUrl = "https://link.example.com", -- TODO: your backend
		-- Name of the secret in Game Settings > Security > Secrets (HttpService:GetSecret).
		ApiKeySecretName = "AccountLinkApiKey",
	}),

	RateLimits = table.freeze({
		Redeem = table.freeze({ max = 5, windowSeconds = 60 }) :: RateLimit,
		Unlink = table.freeze({ max = 5, windowSeconds = 60 }) :: RateLimit,
		GetState = table.freeze({ max = 20, windowSeconds = 60 }) :: RateLimit,
	}),

	DataStore = table.freeze({
		Records = "AccountLinks_v1", -- key: "user_<UserId>" -> LinkRecord
		Index = "AccountLinkIndex_v1", -- key: "<Provider>:<externalId>" -> UserId
	}),
})

return Config
