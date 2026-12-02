--!strict
-- Client bootstrap: init every controller, then start them.

local Controllers = script.Controllers

local modules = {
	require(Controllers.AccountLinkUI),
}

for _, controller in modules do
	controller.init()
end
for _, controller in modules do
	controller.start()
end
