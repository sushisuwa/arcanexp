--!strict
--[[
	Unraveling: runs an UnravelingSchedule against a built ruin on the server.

	- Keeps the raid clock (server time x timeScale, so tests can speed it up).
	- Applies each event's greybox effects: warnings tint rooms red and add glowing
	  cracks; collapses unanchor the rooms so they fall into the void; the final
	  portal lights up at 10:00.
	- Mirrors state onto the Ruin model's attributes so clients can read it:
	  RaidStartServerTime, RaidDuration, TimeScale, UnravelSeed,
	  Wing_North/East/South/West and RuinState ("Stable" | "Warning" | "Collapsed"),
	  FinalPortalOpen.
	- Calls onEvent after each event so RuinService can kill players and fire signals.
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local RuinTypes = require(Shared.RuinTypes)
local SeededRandom = require(Shared.SeededRandom)
local RoomBuilder = require(script.Parent.RoomBuilder)

type Layout = RuinTypes.Layout
type Schedule = RuinTypes.UnravelingSchedule
type Event = RuinTypes.UnravelingEvent
type RaidConfig = RuinTypes.RaidConfig
type BuiltRuin = RoomBuilder.BuiltRuin

local EFFECT_SALT = 0x00EFFEC7

local Unraveling = {}
Unraveling.__index = Unraveling

type UnravelingData = {
	layout: Layout,
	built: BuiltRuin,
	schedule: Schedule,
	raid: RaidConfig,
	timeScale: number,
	onEvent: (Event) -> (),
	startServerTime: number,
	nextEventIndex: number,
	collapsed: { [number]: boolean },
	connection: RBXScriptConnection?,
	rng: SeededRandom.SeededRandom,
}

export type Unraveling = typeof(setmetatable({} :: UnravelingData, Unraveling))

function Unraveling.new(
	layout: Layout,
	built: BuiltRuin,
	schedule: Schedule,
	raid: RaidConfig,
	timeScale: number,
	onEvent: (Event) -> ()
): Unraveling
	assert(timeScale > 0, "timeScale must be positive")
	local self: UnravelingData = {
		layout = layout,
		built = built,
		schedule = schedule,
		raid = raid,
		timeScale = timeScale,
		onEvent = onEvent,
		startServerTime = 0,
		nextEventIndex = 1,
		collapsed = {},
		connection = nil,
		rng = SeededRandom.new(SeededRandom.derive(layout.seed, EFFECT_SALT)),
	}
	return setmetatable(self, Unraveling)
end

function Unraveling.Start(self: Unraveling)
	assert(self.connection == nil, "Unraveling already started")
	self.startServerTime = Workspace:GetServerTimeNow()
	local model = self.built.model
	model:SetAttribute("RaidStartServerTime", self.startServerTime)
	model:SetAttribute("RaidDuration", self.schedule.duration)
	model:SetAttribute("TimeScale", self.timeScale)
	model:SetAttribute("UnravelSeed", self.schedule.seed)
	for _, wing in self.schedule.wingOrder do
		model:SetAttribute(`Wing_{wing}`, "Stable")
	end
	model:SetAttribute("RuinState", "Stable")
	model:SetAttribute("FinalPortalOpen", false)

	self.connection = RunService.Heartbeat:Connect(function()
		self:_step()
	end)
end

function Unraveling.Stop(self: Unraveling)
	if self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
end

-- Seconds of raid time since Start.
function Unraveling.GetTime(self: Unraveling): number
	if self.startServerTime == 0 then
		return 0
	end
	return (Workspace:GetServerTimeNow() - self.startServerTime) * self.timeScale
end

function Unraveling.IsCellCollapsed(self: Unraveling, index: number): boolean
	return self.collapsed[index] == true
end

function Unraveling.IsFinished(self: Unraveling): boolean
	return self.nextEventIndex > #self.schedule.events
end

function Unraveling._step(self: Unraveling)
	local t = self:GetTime()
	local events = self.schedule.events
	while self.nextEventIndex <= #events and events[self.nextEventIndex].time <= t do
		local event = events[self.nextEventIndex]
		self.nextEventIndex += 1
		self:_apply(event)
	end
	if self:IsFinished() then
		self:Stop()
	end
end

function Unraveling._cellsFor(self: Unraveling, event: Event): { number }
	local list: { number } = {}
	for _, cell in self.layout.cells do
		if not self.collapsed[cell.index] then
			if event.wing == nil or cell.wing == event.wing then
				table.insert(list, cell.index)
			end
		end
	end
	return list
end

function Unraveling._warnRoom(self: Unraveling, room: Model)
	local tint = Color3.fromRGB(self.raid.WarningTint[1], self.raid.WarningTint[2], self.raid.WarningTint[3])
	for _, descendant in room:GetDescendants() do
		if descendant:IsA("BasePart") and descendant.Material ~= Enum.Material.Neon then
			descendant.Color = descendant.Color:Lerp(tint, self.raid.WarningTintAlpha)
		end
	end
	local floor = room:FindFirstChild("Floor")
	if not (floor and floor:IsA("BasePart")) then
		return
	end
	local top = floor.Position + Vector3.new(0, floor.Size.Y / 2 + 0.05, 0)
	local reach = floor.Size.X / 2 - 6
	for _ = 1, self.raid.CracksPerRoom do
		local crack = Instance.new("Part")
		crack.Name = "Crack"
		crack.Size = Vector3.new(0.4, 0.1, self.rng:NextNumber(6, 16))
		crack.CFrame = CFrame.new(top + Vector3.new(self.rng:NextNumber(-reach, reach), 0, self.rng:NextNumber(-reach, reach)))
			* CFrame.Angles(0, self.rng:NextNumber(0, math.pi), 0)
		crack.Color = Color3.fromRGB(255, 60, 40)
		crack.Material = Enum.Material.Neon
		crack.Anchored = true
		crack.CanCollide = false
		crack.CanQuery = false
		crack.CanTouch = false
		crack.Parent = room
	end
	local light = Instance.new("PointLight")
	light.Name = "WarningLight"
	light.Color = tint
	light.Range = 28
	light.Brightness = 1.5
	light.Parent = floor
end

function Unraveling._collapseRoom(self: Unraveling, room: Model)
	for _, descendant in room:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.AssemblyLinearVelocity =
				Vector3.new(self.rng:NextNumber(-6, 6), -self.rng:NextNumber(8, 30), self.rng:NextNumber(-6, 6))
			descendant.AssemblyAngularVelocity =
				Vector3.new(self.rng:NextNumber(-1, 1), self.rng:NextNumber(-1, 1), self.rng:NextNumber(-1, 1))
		end
	end
	Debris:AddItem(room, self.raid.DebrisLifetime)
end

function Unraveling._apply(self: Unraveling, event: Event)
	local model = self.built.model
	local cells = self:_cellsFor(event)

	if event.kind == "WingWarning" or event.kind == "RuinWarning" then
		for _, index in cells do
			local room = self.built.rooms[index]
			if room then
				self:_warnRoom(room)
			end
		end
		if event.wing then
			model:SetAttribute(`Wing_{event.wing}`, "Warning")
		else
			model:SetAttribute("RuinState", "Warning")
		end
	elseif event.kind == "WingCollapse" or event.kind == "RuinCollapse" then
		for _, index in cells do
			self.collapsed[index] = true
		end
		for _, waystone in self.built.waystoneParts do
			local index = waystone:GetAttribute("CellIndex")
			if type(index) == "number" and self.collapsed[index] then
				waystone:SetAttribute("Lost", true)
			end
		end
		if event.wing then
			model:SetAttribute(`Wing_{event.wing}`, "Collapsed")
		else
			model:SetAttribute("RuinState", "Collapsed")
		end
		-- Kill first (onEvent), then let the rooms fall.
		self.onEvent(event)
		for _, index in cells do
			local room = self.built.rooms[index]
			if room then
				self:_collapseRoom(room)
			end
		end
		return
	elseif event.kind == "FinalPortalOpen" then
		local portal = self.built.finalPortal
		portal.Transparency = 0.15
		portal:SetAttribute("Open", true)
		local light = portal:FindFirstChildOfClass("PointLight")
		if light then
			light.Enabled = true
		end
		model:SetAttribute("FinalPortalOpen", true)
	end

	self.onEvent(event)
end

return Unraveling
