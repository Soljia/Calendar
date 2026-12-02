# AccountLink (Roblox / Luau)

Links a Roblox player to a **Discord**, **Steam** or **Epic** account. Each
provider has its own minimum account age, which defaults to **10 days**. The
settings live in `src/shared/AccountLink/Config.luau`:

```lua
Discord = { minAccountAgeDays = 10, allowUnknownAge = false },
Steam   = { minAccountAgeDays = 10, allowUnknownAge = false },
Epic    = { minAccountAgeDays = 10, allowUnknownAge = false },
```

## Trust model

Account linking feeds a trust level. Every player has one of three levels:

| Level | Who gets it |
| --- | --- |
| **Trusted** | Existing players (grandfathered), or set by an admin |
| **Verified** | Has at least one linked account that passed its age check |
| **Untrusted** | Everyone else |

An admin override always wins, so it can also pull a grandfathered player
down to Untrusted. The level is published as the player attributes
`TrustLevel` and `TrustSource`. Gate features on the server with
`Trust.meets(player, "Verified")`.

### Grandfathering existing players

Players who were already playing before `GrandfatherCutoff` (in
`src/shared/Trust/Config.luau`) become **Trusted** automatically and
permanently. They never need to link anything. A player qualifies in either
of two ways:

1. **First seen before the cutoff.** The trust system records when it first
   sees each player. Ship it **before** the cutoff, ideally with the cutoff
   still `nil`. Everyone who plays during that window gets recorded, and they
   are grandfathered on their next join once the cutoff is set.
2. **Existing game data from before the cutoff.** This covers players who
   don't come back until after the cutoff. List the DataStore(s) your game
   already saves player data to in `LegacyDataStores`. A player qualifies if
   their key there was created before the cutoff (`DataStoreKeyInfo.CreatedTime`).
   Each player is checked once, and the result is saved.

Grandfathering is sticky: moving the cutoff later never takes it away. If a
DataStore read fails, nobody is downgraded. The player just reads as
`Untrusted / Loading` until the record loads, and consumers can check
`Trust.isLoaded(player)`.

## How it works

Roblox can't run OAuth sign-in in-game, and in-game links to outside websites
are restricted. So the sign-in happens outside Roblox and the game only takes a
code:

1. The player signs in with Discord, Steam or Epic on your website or through
   your Discord bot. The backend issues a one-time code (8 characters from
   `ABCDEFGHJKMNPQRSTUVWXYZ23456789`, valid for about 10 minutes) tied to that
   verified account.
2. The player types the code into the in-game panel.
3. The Roblox server redeems the code with the backend, then:
   - works out how old the external account is
     - **Discord:** decoded from the user ID itself, so the backend doesn't need to send it.
     - **Steam:** `createdAt` from the backend, i.e. `timecreated` from
       `ISteamUser/GetPlayerSummaries`. Only present on public profiles.
     - **Epic:** not available from Epic, so it's treated as unknown.
   - rejects the link if the account is younger than that provider's
     `minAccountAgeDays`, or if the age is unknown and `allowUnknownAge` is false
   - makes sure the external account isn't linked to another Roblox user (global DataStore index)
   - saves the link

> With the defaults, **Epic links are always rejected**, and so are Steam
> links from private profiles. Set `allowUnknownAge = true` on a provider
> to accept those accounts without an age check.

## Backend contract (you need to build this)

One endpoint, called only by Roblox game servers:

```
POST {BaseUrl}/v1/link-codes/{code}/redeem
Authorization: Bearer <API key>
Content-Type: application/json

{ "robloxUserId": 12345 }
```

The redeem must be atomic: a code can only be used once.

| Status | Meaning |
| --- | --- |
| `200` | `{ "provider": "Discord" \| "Steam" \| "Epic", "externalId": "...", "displayName": "...", "createdAt": 1700000000 \| null }` (`createdAt` in Unix seconds) |
| `404` / `410` | Unknown, expired or already-used code |
| anything else | Treated as "service unavailable" |

`externalId`: the Discord user ID, SteamID64, or Epic account ID.

## Setup

1. Set `Config.Backend.BaseUrl`.
2. Game Settings → Security: turn on **Allow HTTP Requests** and add a secret
   named `AccountLinkApiKey`. Its value is the backend API key, and its allowed
   domain is your backend's host.
3. Game Settings → Security: turn on **Enable Studio Access to API Services**
   so DataStores work in Studio.
4. Sync with Rojo (`default.project.json`), or copy the modules into your
   existing layout and call `AccountLink.init()` / `AccountLink.start()` from
   your server bootstrap.

## Files

| Path | Role |
| --- | --- |
| `src/shared/AccountLink/Config.luau` | Per-provider minimum ages, rate limits, backend URL |
| `src/shared/AccountLink/Types.luau` | Shared types |
| `src/shared/AccountLink/Logic.luau` | Pure logic: Discord ID → creation date, age check, code cleanup |
| `src/shared/AccountLink/Logic.spec.luau` | TestEZ specs for the logic |
| `src/server/Systems/AccountLink/init.luau` | Server system: remotes, validation, linking |
| `src/server/Systems/AccountLink/LinkBackend.luau` | HTTP client for the backend |
| `src/server/Systems/AccountLink/LinkStore.luau` | DataStore persistence and the global uniqueness index |
| `src/shared/Trust/Config.luau` | Grandfather cutoff, legacy DataStores |
| `src/shared/Trust/Logic.luau` | Pure trust logic: level rules, grandfathering |
| `src/shared/Trust/Logic.spec.luau` | TestEZ specs for the trust logic |
| `src/server/Systems/Trust/init.luau` | Trust system: computes and publishes levels |
| `src/server/Systems/Trust/TrustStore.luau` | Trust record persistence and legacy-key lookup |
| `src/server/Util/Retry.luau` | Retry with backoff for DataStore calls |
| `src/client/Controllers/AccountLinkUI.luau` | Panel: status per provider, code entry, unlink |

## Server API

```lua
AccountLink.isLinked(player, "Discord") --> boolean
AccountLink.getLinks(player)            --> { [provider]: StoredLink }
AccountLink.linkVerified(player, account, trustCreatedAt?) -- still enforces age + uniqueness
AccountLink.unlink(player, "Steam")

Trust.getLevel(player)                  --> "Trusted" | "Verified" | "Untrusted", source
Trust.meets(player, "Verified")         --> boolean
Trust.isLoaded(player)                  --> boolean
Trust.setManual(userId, "Trusted", "reason", adminUserId) -- nil level clears; no remote, wire to your admin tools
Trust.Changed:Connect(function(player, level, source) end)
```

## QA (Studio only)

The server creates a `Dev` RemoteFunction only when `RunService:IsStudio()` is
true. From the command bar on the client:

```lua
local dev = game.ReplicatedStorage.AccountLinkRemotes.Dev
print(dev:InvokeServer("forceLink", "Discord", 3))   -- 3-day-old account: rejected
print(dev:InvokeServer("forceLink", "Discord", 30))  -- 30 days: linked
print(dev:InvokeServer("unlink", "Discord"))
```
