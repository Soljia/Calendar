--!strict
-- Server bootstrap: init every system, then start them.

local Systems = script.Systems

local modules = {
	require(Systems.AccountLink),
	require(Systems.Trust), -- after AccountLink: listens to LinksChanged
}

for _, system in modules do
	system.init()
end
for _, system in modules do
	system.start()
end
