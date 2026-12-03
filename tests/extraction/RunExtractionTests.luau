--!strict
-- Runs every *.spec module in this folder with the ruin tests' tiny harness.
-- Studio command bar:  require(game.ServerStorage.Tests.extraction.RunExtractionTests)()

local Harness = require(script.Parent.Parent.ruin.Harness)

return function(): boolean
	local specs: { ModuleScript } = {}
	for _, child in script.Parent:GetChildren() do
		if child:IsA("ModuleScript") and string.sub(child.Name, -5) == ".spec" then
			table.insert(specs, child)
		end
	end
	table.sort(specs, function(a: ModuleScript, b: ModuleScript): boolean
		return a.Name < b.Name
	end)

	local passed, failures = 0, {} :: { string }
	for _, spec in specs do
		local cases = require(spec) :: { Harness.Case }
		local p, f = Harness.runCases(spec.Name, cases)
		passed += p
		for _, message in f do
			table.insert(failures, message)
		end
	end

	local summary = `[ExtractionTests] {passed} passed, {#failures} failed`
	if #failures == 0 then
		print(summary)
	else
		warn(summary)
	end
	return #failures == 0
end
