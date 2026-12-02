--!strict
-- Server entry point. Finds every ModuleScript directly under Services, then
-- calls Init() on each in order and Start() on each in order.
--
-- Service contract (all fields optional):
--   Priority: number   -- lower starts first; default 0
--   Init(self)          -- set up state and remotes; must not yield
--   Start(self)         -- connect events, begin loops; may yield (runs in its own thread)
-- Adding a service = dropping a file in Services/. No edits here.

type Service = {
	Priority: number?,
	Init: ((self: Service) -> ())?,
	Start: ((self: Service) -> ())?,
}

type Entry = { Name: string, Service: Service, Priority: number }

local servicesFolder = script:FindFirstChild("Services") or script

local entries: { Entry } = {}
for _, child in servicesFolder:GetChildren() do
	if not child:IsA("ModuleScript") then
		continue
	end
	local ok, result = pcall(require, child)
	if not ok then
		warn(`[Server] failed to load service {child.Name}: {result}`)
		continue
	end
	if type(result) ~= "table" then
		warn(`[Server] service {child.Name} must return a table`)
		continue
	end
	local service = result :: Service
	local priority = if type(service.Priority) == "number" then service.Priority else 0
	table.insert(entries, { Name = child.Name, Service = service, Priority = priority })
end

table.sort(entries, function(a: Entry, b: Entry): boolean
	if a.Priority ~= b.Priority then
		return a.Priority < b.Priority
	end
	return a.Name < b.Name
end)

for _, entry in entries do
	local init = entry.Service.Init
	if init then
		local ok, err = pcall(init, entry.Service)
		if not ok then
			warn(`[Server] {entry.Name}:Init() failed: {err}`)
		end
	end
end

for _, entry in entries do
	local start = entry.Service.Start
	if start then
		task.spawn(function()
			local ok, err = pcall(start, entry.Service)
			if not ok then
				warn(`[Server] {entry.Name}:Start() failed: {err}`)
			end
		end)
	end
end

print(`[Server] started {#entries} service(s)`)
