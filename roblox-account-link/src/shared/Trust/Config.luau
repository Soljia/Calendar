--!strict
-- Trust model settings.
--
-- Levels, highest first:
--   Trusted    - existing players (grandfathered) or set by an admin
--   Verified   - has at least one linked account that passed its age check
--   Untrusted  - everyone else
--
-- Grandfathering: anyone who was already playing before GrandfatherCutoff is
-- Trusted automatically and permanently. They never have to link anything.

export type LegacyDataStore = {
	-- Name of a DataStore your game ALREADY writes player data to.
	name: string,
	-- DataStore scope, or nil for the default scope.
	scope: string?,
	-- Key pattern; %d is replaced with the player's UserId.
	keyFormat: string,
}

local Config = table.freeze({
	-- Unix seconds (UTC). Players first seen before this moment are
	-- grandfathered as Trusted. nil = not decided yet: nobody is grandfathered,
	-- but first-seen times are still recorded so they qualify once it's set.
	-- Example: 1798761600 = 2027-01-01T00:00:00Z
	GrandfatherCutoff = nil :: number?,

	-- Existing player-data stores used to prove a player existed before the
	-- cutoff even if they don't join again until after it. A player
	-- qualifies if their key in any of these stores was created before the
	-- cutoff. Each player is checked once; the result is saved.
	LegacyDataStores = table.freeze({
		-- { name = "PlayerData", scope = nil, keyFormat = "Player_%d" },
	}) :: { LegacyDataStore },

	DataStoreName = "PlayerTrust_v1", -- key: "user_<UserId>"

	-- Retry loading a player's trust record if DataStores are down at join.
	LoadRetries = 3,
	LoadRetryDelaySeconds = 30,
})

return Config
