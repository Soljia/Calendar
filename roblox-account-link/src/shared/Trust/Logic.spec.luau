--!nocheck
-- TestEZ specs for trust-model pure logic.

return function()
	local Logic = require(script.Parent.Logic)

	local CUTOFF = 1798761600 -- 2027-01-01T00:00:00Z

	describe("touch", function()
		it("records first-seen once and never moves it", function()
			local record = Logic.touch(Logic.newRecord(), 100, nil)
			expect(record.firstSeenAt).to.equal(100)
			Logic.touch(record, 200, nil)
			expect(record.firstSeenAt).to.equal(100)
		end)

		it("does not grandfather while the cutoff is unset", function()
			local record = Logic.touch(Logic.newRecord(), 100, nil)
			expect(record.grandfathered).to.equal(false)
		end)

		it("grandfathers a player first seen before the cutoff, even after it is set later", function()
			local record = Logic.touch(Logic.newRecord(), CUTOFF - 1, nil)
			Logic.touch(record, CUTOFF + 999, CUTOFF)
			expect(record.grandfathered).to.equal(true)
			expect(record.grandfatherSource).to.equal("FirstSeen")
		end)

		it("does not grandfather a player first seen at or after the cutoff", function()
			local record = Logic.touch(Logic.newRecord(), CUTOFF, CUTOFF)
			expect(record.grandfathered).to.equal(false)
		end)

		it("keeps grandfathering if the cutoff later moves earlier", function()
			local record = Logic.touch(Logic.newRecord(), CUTOFF - 10, CUTOFF)
			Logic.touch(record, CUTOFF + 10, CUTOFF - 100)
			expect(record.grandfathered).to.equal(true)
		end)
	end)

	describe("qualifiesByLegacyKey", function()
		it("compares key creation time in milliseconds against the cutoff", function()
			expect(Logic.qualifiesByLegacyKey((CUTOFF - 1) * 1000, CUTOFF)).to.equal(true)
			expect(Logic.qualifiesByLegacyKey(CUTOFF * 1000, CUTOFF)).to.equal(false)
			expect(Logic.qualifiesByLegacyKey(nil, CUTOFF)).to.equal(false)
			expect(Logic.qualifiesByLegacyKey(1000, nil)).to.equal(false)
		end)
	end)

	describe("computeLevel", function()
		it("ranks manual > grandfathered > linked > none", function()
			local record = Logic.newRecord()
			expect(Logic.computeLevel(record, false)).to.equal("Untrusted")
			expect(Logic.computeLevel(record, true)).to.equal("Verified")

			record.grandfathered = true
			local level, source = Logic.computeLevel(record, false)
			expect(level).to.equal("Trusted")
			expect(source).to.equal("Grandfathered")

			record.manualLevel = "Untrusted"
			level, source = Logic.computeLevel(record, true)
			expect(level).to.equal("Untrusted")
			expect(source).to.equal("Manual")
		end)

		it("reports Loading when there is no record yet", function()
			local level, source = Logic.computeLevel(nil, true)
			expect(level).to.equal("Untrusted")
			expect(source).to.equal("Loading")
		end)
	end)

	describe("migrate", function()
		it("drops invalid fields", function()
			local record = Logic.migrate({ grandfathered = "yes", manualLevel = "Admin", firstSeenAt = "x" })
			expect(record.grandfathered).to.equal(false)
			expect(record.manualLevel).to.equal(nil)
			expect(record.firstSeenAt).to.equal(nil)
		end)
	end)

	describe("meets", function()
		it("compares levels by rank", function()
			expect(Logic.meets("Trusted", "Verified")).to.equal(true)
			expect(Logic.meets("Verified", "Verified")).to.equal(true)
			expect(Logic.meets("Untrusted", "Verified")).to.equal(false)
		end)
	end)
end
