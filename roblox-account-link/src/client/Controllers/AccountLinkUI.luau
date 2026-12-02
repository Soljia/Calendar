--!strict
-- Client UI for AccountLink: shows link status per provider, lets the player
-- type a link code and unlink accounts. Renders server state only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.AccountLink.Config)
local Types = require(ReplicatedStorage.Shared.AccountLink.Types)

local AccountLinkUI = {}

local MESSAGES: { [string]: string } = {
	RateLimited = "Too many attempts. Wait a minute and try again.",
	InvalidCode = `Codes are {Config.CodeLength} letters and numbers.`,
	CodeNotFound = "That code is invalid or has expired. Get a new one.",
	UnknownProvider = "Unknown account type.",
	NotLoaded = "Your link data is still loading. Try again shortly.",
	Busy = "Still working on your last request.",
	AlreadyLinked = "You already linked a %s account. Unlink it first.",
	LinkedToAnotherPlayer = "That %s account is linked to another player.",
	AccountTooNew = "Your %s account must be at least %d days old (it's %d).",
	AgeUnavailable = "We couldn't confirm when your %s account was created. "
		.. "If it's Steam, set your profile to public and try again.",
	NotLinked = "No %s account is linked.",
	ServiceUnavailable = "Linking is unavailable right now. Try again later.",
}

local remotes: Folder
local gui: ScreenGui
local rows: { [string]: { status: TextLabel, unlink: TextButton } } = {}
local statusLabel: TextLabel
local trustLabel: TextLabel
local codeBox: TextBox
local redeemButton: TextButton
local busy = false

local function providerName(provider: string?): string
	local rule = provider and Config.Providers[provider]
	return if rule then rule.displayName else "external"
end

local function describe(result: Types.ActionResult): string
	if result.ok then
		return `{providerName(result.provider)} account linked!`
	end
	local reason = result.reason or "ServiceUnavailable"
	local template = MESSAGES[reason] or MESSAGES.ServiceUnavailable
	if reason == "AccountTooNew" then
		return string.format(template, providerName(result.provider), result.requiredDays or 0, result.accountAgeDays or 0)
	end
	if string.find(template, "%s", 1, true) then
		return string.format(template, providerName(result.provider))
	end
	return template
end

local function render(state: Types.LinkState)
	for provider, row in rows do
		local link = state.links[provider]
		if link then
			row.status.Text = `{providerName(provider)}: linked ({link.displayName})`
			row.unlink.Visible = true
		else
			local days = state.minAgeDays[provider] or 0
			row.status.Text = `{providerName(provider)}: not linked (account must be {days}+ days old)`
			row.unlink.Visible = false
		end
	end
end

local TRUST_TEXT: { [string]: string } = {
	Grandfathered = "Trusted (existing player)",
	LinkedAccount = "Verified (linked account)",
	None = "Not verified yet: link an account to get Verified",
	Loading = "Loading...",
}

local function renderTrust()
	local player = Players.LocalPlayer
	local level = player:GetAttribute("TrustLevel")
	local source = player:GetAttribute("TrustSource")
	local text = if type(source) == "string" then TRUST_TEXT[source] else nil
	if text == nil then
		text = if type(level) == "string" then level else "Loading..."
	end
	trustLabel.Text = `Trust: {text}`
end

local function setBusy(value: boolean)
	busy = value
	redeemButton.AutoButtonColor = not value
	redeemButton.Text = if value then "Linking..." else "Link"
end

local function invoke(name: string, ...: any): Types.ActionResult?
	local remote = remotes:FindFirstChild(name) :: RemoteFunction?
	if remote == nil then
		return nil
	end
	local ok, result = pcall(remote.InvokeServer, remote, ...)
	return if ok and type(result) == "table" then result :: Types.ActionResult else nil
end

local function handle(result: Types.ActionResult?)
	if result == nil then
		statusLabel.Text = MESSAGES.ServiceUnavailable
		return
	end
	statusLabel.Text = describe(result)
	if result.state then
		render(result.state)
	end
end

local function onRedeem()
	if busy then
		return
	end
	setBusy(true)
	handle(invoke("Redeem", codeBox.Text))
	setBusy(false)
	codeBox.Text = ""
end

local function onUnlink(provider: string)
	if busy then
		return
	end
	setBusy(true)
	handle(invoke("Unlink", provider))
	setBusy(false)
end

local function make<T>(className: string, props: { [string]: any }, parent: Instance?): T
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	instance.Parent = parent
	return (instance :: any) :: T
end

local function build(playerGui: PlayerGui)
	gui = make("ScreenGui", { Name = "AccountLink", ResetOnSpawn = false, Enabled = false }, playerGui)

	local toggleGui: ScreenGui = make("ScreenGui", { Name = "AccountLinkToggle", ResetOnSpawn = false }, playerGui)
	local toggle: TextButton = make("TextButton", {
		Name = "Toggle",
		Text = "Link accounts",
		TextScaled = true,
		Size = UDim2.fromScale(0.14, 0.05),
		Position = UDim2.fromScale(0.01, 0.45),
	}, toggleGui)
	make("UITextSizeConstraint", { MaxTextSize = 18 }, toggle)

	local panel: Frame = make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.4, 0.5),
		BackgroundColor3 = Color3.fromRGB(30, 30, 36),
	}, gui)
	make("UIAspectRatioConstraint", { AspectRatio = 1.4 }, panel)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, panel)
	make("UIPadding", {
		PaddingTop = UDim.new(0.04, 0),
		PaddingBottom = UDim.new(0.04, 0),
		PaddingLeft = UDim.new(0.04, 0),
		PaddingRight = UDim.new(0.04, 0),
	}, panel)
	make("UIListLayout", { Padding = UDim.new(0.02, 0), SortOrder = Enum.SortOrder.LayoutOrder }, panel)

	local function label(text: string, order: number, height: number): TextLabel
		local l: TextLabel = make("TextLabel", {
			Text = text,
			LayoutOrder = order,
			Size = UDim2.fromScale(1, height),
			BackgroundTransparency = 1,
			TextColor3 = Color3.new(1, 1, 1),
			TextScaled = true,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, panel)
		make("UITextSizeConstraint", { MaxTextSize = 20 }, l)
		return l
	end

	trustLabel = label("Trust: Loading...", 0, 0.1)
	label("Sign in on our website or Discord bot to get a link code, then enter it here.", 1, 0.14)

	for i, provider in Config.ProviderOrder do
		local row: Frame = make("Frame", {
			LayoutOrder = 1 + i,
			Size = UDim2.fromScale(1, 0.11),
			BackgroundTransparency = 1,
		}, panel)
		local status: TextLabel = make("TextLabel", {
			Size = UDim2.fromScale(0.75, 1),
			BackgroundTransparency = 1,
			TextColor3 = Color3.new(1, 1, 1),
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = `{providerName(provider)}: loading...`,
		}, row)
		make("UITextSizeConstraint", { MaxTextSize = 18 }, status)
		local unlink: TextButton = make("TextButton", {
			Size = UDim2.fromScale(0.22, 1),
			Position = UDim2.fromScale(0.78, 0),
			Text = "Unlink",
			TextScaled = true,
			Visible = false,
		}, row)
		make("UITextSizeConstraint", { MaxTextSize = 18 }, unlink)
		unlink.Activated:Connect(function()
			onUnlink(provider)
		end)
		rows[provider] = { status = status, unlink = unlink }
	end

	codeBox = make("TextBox", {
		LayoutOrder = 10,
		Size = UDim2.fromScale(1, 0.12),
		PlaceholderText = "Link code",
		Text = "",
		ClearTextOnFocus = false,
		TextScaled = true,
	}, panel)
	make("UITextSizeConstraint", { MaxTextSize = 22 }, codeBox)

	redeemButton = make("TextButton", {
		LayoutOrder = 11,
		Size = UDim2.fromScale(1, 0.12),
		Text = "Link",
		TextScaled = true,
	}, panel)
	make("UITextSizeConstraint", { MaxTextSize = 22 }, redeemButton)

	statusLabel = label("", 12, 0.14)

	redeemButton.Activated:Connect(onRedeem)
	codeBox.FocusLost:Connect(function(enterPressed)
		if enterPressed then
			onRedeem()
		end
	end)
	toggle.Activated:Connect(function()
		gui.Enabled = not gui.Enabled
	end)
end

function AccountLinkUI.init()
	local player = Players.LocalPlayer
	build(player:WaitForChild("PlayerGui") :: PlayerGui)
end

function AccountLinkUI.start()
	local player = Players.LocalPlayer
	renderTrust()
	player:GetAttributeChangedSignal("TrustLevel"):Connect(renderTrust)
	player:GetAttributeChangedSignal("TrustSource"):Connect(renderTrust)

	remotes = ReplicatedStorage:WaitForChild("AccountLinkRemotes") :: Folder
	local getState = remotes:WaitForChild("GetState") :: RemoteFunction

	-- Late-join safe: poll until the server finishes loading our record.
	task.spawn(function()
		for _ = 1, 10 do
			local ok, state = pcall(getState.InvokeServer, getState)
			if ok and type(state) == "table" then
				render(state :: Types.LinkState)
				if (state :: Types.LinkState).loaded then
					return
				end
			end
			task.wait(3)
		end
		statusLabel.Text = MESSAGES.NotLoaded
	end)
end

return AccountLinkUI
