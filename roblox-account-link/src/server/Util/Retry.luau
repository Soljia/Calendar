--!strict
-- Retries a yielding call (DataStore, HTTP) with exponential backoff.

local Retry = {}

function Retry.call(label: string, fn: () -> any, maxAttempts: number?): (boolean, any)
	local attempts = maxAttempts or 4
	local lastErr: any = nil
	for attempt = 1, attempts do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		lastErr = result
		if attempt < attempts then
			task.wait(2 ^ (attempt - 1))
		end
	end
	warn(`[{label}] failed after {attempts} attempts: {lastErr}`)
	return false, lastErr
end

return Retry
