--!strict
-- Shared types for the AccountLink system.

export type Provider = "Discord" | "Steam" | "Epic"

export type FailReason =
	"RateLimited"
	| "InvalidCode"
	| "CodeNotFound"
	| "UnknownProvider"
	| "NotLoaded"
	| "Busy"
	| "AlreadyLinked"
	| "LinkedToAnotherPlayer"
	| "AccountTooNew"
	| "AgeUnavailable"
	| "NotLinked"
	| "ServiceUnavailable"

-- An external account the backend has proven the player controls (OAuth).
export type VerifiedAccount = {
	provider: Provider,
	externalId: string,
	displayName: string,
	-- Unix seconds, or nil when the provider doesn't expose it.
	createdAt: number?,
}

-- Persisted per Roblox user.
export type StoredLink = {
	externalId: string,
	displayName: string,
	createdAt: number?,
	linkedAt: number,
}

export type LinkRecord = {
	version: number,
	links: { [string]: StoredLink }, -- keyed by Provider
}

-- What the client is allowed to see.
export type PublicLink = {
	displayName: string,
	linkedAt: number,
}

export type LinkState = {
	loaded: boolean,
	links: { [string]: PublicLink }, -- keyed by Provider
	minAgeDays: { [string]: number }, -- keyed by Provider
}

export type ActionResult = {
	ok: boolean,
	reason: FailReason?,
	provider: string?,
	requiredDays: number?,
	accountAgeDays: number?,
	state: LinkState?,
}

return {}
