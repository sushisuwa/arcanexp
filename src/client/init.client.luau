--!strict
-- Client entry point. Same contract as the server bootstrap, for Controllers:
-- every ModuleScript directly under Controllers gets Init() then Start(),
-- ascending by optional `Priority` (default 0). Helper modules that aren't
-- controllers go in other folders (e.g. Client/Vfx).

type Controller = {
	Priority: number?,
	Init: ((self: Controller) -> ())?,
	Start: ((self: Controller) -> ())?,
}

type Entry = { Name: string, Controller: Controller, Priority: number }

local controllersFolder = script:FindFirstChild("Controllers") or script

local entries: { Entry } = {}
for _, child in controllersFolder:GetChildren() do
	if not child:IsA("ModuleScript") then
		continue
	end
	local ok, result = pcall(require, child)
	if not ok then
		warn(`[Client] failed to load controller {child.Name}: {result}`)
		continue
	end
	if type(result) ~= "table" then
		warn(`[Client] controller {child.Name} must return a table`)
		continue
	end
	local controller = result :: Controller
	local priority = if type(controller.Priority) == "number" then controller.Priority else 0
	table.insert(entries, { Name = child.Name, Controller = controller, Priority = priority })
end

table.sort(entries, function(a: Entry, b: Entry): boolean
	if a.Priority ~= b.Priority then
		return a.Priority < b.Priority
	end
	return a.Name < b.Name
end)

for _, entry in entries do
	local init = entry.Controller.Init
	if init then
		local ok, err = pcall(init, entry.Controller)
		if not ok then
			warn(`[Client] {entry.Name}:Init() failed: {err}`)
		end
	end
end

for _, entry in entries do
	local start = entry.Controller.Start
	if start then
		task.spawn(function()
			local ok, err = pcall(start, entry.Controller)
			if not ok then
				warn(`[Client] {entry.Name}:Start() failed: {err}`)
			end
		end)
	end
end
