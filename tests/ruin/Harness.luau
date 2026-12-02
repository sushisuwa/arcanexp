--!strict
-- Tiny test harness for the ruin specs: no packages needed, runs in Studio's
-- command bar or from the Studio MCP. Swap for TestEZ / Jest Lua later if we
-- add one through Wally; the specs only use expect/equal/yield.

export type T = {
	expect: (condition: any, message: string?) -> (),
	equal: (actual: any, expected: any, message: string?) -> (),
	yield: () -> (),
}

export type Case = { name: string, run: (t: T) -> () }

local Harness = {}

local t: T = {
	expect = function(condition: any, message: string?)
		if not condition then
			error(message or "expectation failed", 2)
		end
	end,
	equal = function(actual: any, expected: any, message: string?)
		if actual ~= expected then
			error(`{message or "values differ"}: expected {tostring(expected)}, got {tostring(actual)}`, 2)
		end
	end,
	yield = function()
		task.wait()
	end,
}

-- Runs every case; returns the number passed and a list of failure messages.
function Harness.runCases(suite: string, cases: { Case }): (number, { string })
	local passed = 0
	local failures: { string } = {}
	for _, case in cases do
		local started = os.clock()
		local ok, err = pcall(case.run, t)
		local ms = (os.clock() - started) * 1000
		if ok then
			passed += 1
			print(string.format("  PASS %s > %s (%.0f ms)", suite, case.name, ms))
		else
			local message = `{suite} > {case.name}: {tostring(err)}`
			table.insert(failures, message)
			warn("  FAIL " .. message)
		end
	end
	return passed, failures
end

return Harness
