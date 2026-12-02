--!nocheck
-- TestEZ specs for AccountLink pure logic.

return function()
	local Logic = require(script.Parent.Logic)

	local DAY = 86400
	local RULE = { minAccountAgeDays = 10, allowUnknownAge = false }

	describe("discordSnowflakeToUnixSeconds", function()
		it("decodes the example ID from Discord's docs", function()
			-- 175928847299117063 -> 2016-04-30T11:18:25.796Z
			expect(Logic.discordSnowflakeToUnixSeconds("175928847299117063")).to.equal(1462015105)
		end)

		it("rejects non-numeric, short, long and non-string IDs", function()
			expect(Logic.discordSnowflakeToUnixSeconds("17592884729911706x")).to.equal(nil)
			expect(Logic.discordSnowflakeToUnixSeconds("123")).to.equal(nil)
			expect(Logic.discordSnowflakeToUnixSeconds("123456789012345678901")).to.equal(nil)
			expect(Logic.discordSnowflakeToUnixSeconds(175928847299117063)).to.equal(nil)
		end)
	end)

	describe("evaluateAge", function()
		local now = 2000000000

		it("allows an account exactly at the minimum age", function()
			local ok = Logic.evaluateAge(now - 10 * DAY, RULE, now)
			expect(ok).to.equal(true)
		end)

		it("rejects an account one second under the minimum age", function()
			local ok, reason, age = Logic.evaluateAge(now - 10 * DAY + 1, RULE, now)
			expect(ok).to.equal(false)
			expect(reason).to.equal("AccountTooNew")
			expect(age < 10).to.equal(true)
		end)

		it("rejects unknown age unless the rule allows it", function()
			local ok, reason = Logic.evaluateAge(nil, RULE, now)
			expect(ok).to.equal(false)
			expect(reason).to.equal("AgeUnavailable")

			local allowed = Logic.evaluateAge(nil, { minAccountAgeDays = 10, allowUnknownAge = true }, now)
			expect(allowed).to.equal(true)
		end)

		it("treats a creation date far in the future as unknown", function()
			local ok, reason = Logic.evaluateAge(now + DAY, RULE, now)
			expect(ok).to.equal(false)
			expect(reason).to.equal("AgeUnavailable")
		end)

		it("respects per-provider minimums", function()
			local ok = Logic.evaluateAge(now - 3 * DAY, { minAccountAgeDays = 2, allowUnknownAge = false }, now)
			expect(ok).to.equal(true)
		end)
	end)

	describe("normalizeCode", function()
		local ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

		it("uppercases and strips spaces and dashes", function()
			expect(Logic.normalizeCode(" abcd-efgh ", 8, ALPHABET)).to.equal("ABCDEFGH")
		end)

		it("rejects wrong length, ambiguous characters and non-strings", function()
			expect(Logic.normalizeCode("ABCDEFG", 8, ALPHABET)).to.equal(nil)
			expect(Logic.normalizeCode("ABCDEFG0", 8, ALPHABET)).to.equal(nil)
			expect(Logic.normalizeCode(12345678, 8, ALPHABET)).to.equal(nil)
			expect(Logic.normalizeCode(string.rep("A", 100), 8, ALPHABET)).to.equal(nil)
		end)
	end)

	describe("isProvider", function()
		it("accepts only known providers", function()
			expect(Logic.isProvider("Discord")).to.equal(true)
			expect(Logic.isProvider("Epic")).to.equal(true)
			expect(Logic.isProvider("discord")).to.equal(false)
			expect(Logic.isProvider(nil)).to.equal(false)
		end)
	end)
end
