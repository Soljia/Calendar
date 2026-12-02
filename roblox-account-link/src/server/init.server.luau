--!strict
-- Server bootstrap: init every system, then start them.

local Systems = script.Systems

local modules = {
	require(Systems.AccountLink),
}

for _, system in modules do
	system.init()
end
for _, system in modules do
	system.start()
end
