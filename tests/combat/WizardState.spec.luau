--!nonstrict
-- TestEZ spec for the pure mana/cooldown/rate-limit logic. Nonstrict only
-- because TestEZ injects describe/it/expect as globals the type checker can't see.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local WizardState = require(ServerScriptService.Server.Combat.WizardState)

return function()
	local bolt = SpellsConfig.Definitions.ArcaneBolt
	local fireball = SpellsConfig.Definitions.Fireball
	local ward = SpellsConfig.Definitions.Ward

	describe("new", function()
		it("starts with full mana and the default loadout", function()
			local state = WizardState.new(0)
			expect(state.Mana).to.equal(SpellsConfig.Mana.Max)
			expect(state.Loadout[1]).to.equal("ArcaneBolt")
			expect(state.Loadout[4]).to.equal("Ward")
		end)
	end)

	describe("casting", function()
		it("spends mana and starts the cooldown", function()
			local state = WizardState.new(0)
			local ok = WizardState.canCast(state, fireball, 0)
			expect(ok).to.equal(true)
			WizardState.commitCast(state, fireball, 0)
			expect(state.Mana).to.equal(70)
			local again, reason = WizardState.canCast(state, fireball, 1)
			expect(again).to.equal(false)
			expect(reason).to.equal("Cooldown")
			expect((WizardState.canCast(state, fireball, 4))).to.equal(true)
		end)

		it("forgives a little latency on cooldown checks", function()
			local state = WizardState.new(0)
			WizardState.commitCast(state, bolt, 0)
			local graceTime = bolt.Cooldown - SpellsConfig.Casting.CooldownGrace / 2
			expect((WizardState.canCast(state, bolt, graceTime))).to.equal(true)
		end)

		it("refuses casts without enough mana", function()
			local state = WizardState.new(0)
			state.Mana = ward.ManaCost - 1
			local ok, reason = WizardState.canCast(state, ward, 0)
			expect(ok).to.equal(false)
			expect(reason).to.equal("NoMana")
		end)
	end)

	describe("mana regen", function()
		it("waits RegenDelay after a cast, then regens RegenPerSecond", function()
			local state = WizardState.new(0)
			WizardState.commitCast(state, fireball, 0) -- 70 mana
			WizardState.tick(state, 1.0, 1.0)
			expect(state.Mana).to.equal(70)
			-- From 1.0 to 2.5: only 1.0 of this 1.5 s window is past the 1.5 s delay.
			WizardState.tick(state, 2.5, 1.5)
			expect(math.abs(state.Mana - (70 + SpellsConfig.Mana.RegenPerSecond * 1.0)) < 1e-6).to.equal(true)
		end)

		it("never exceeds max mana", function()
			local state = WizardState.new(0)
			state.Mana = 99
			WizardState.tick(state, 100, 10)
			expect(state.Mana).to.equal(SpellsConfig.Mana.Max)
		end)

		it("a potion restores 50, capped at max", function()
			local state = WizardState.new(0)
			state.Mana = 20
			WizardState.restoreMana(state, SpellsConfig.Mana.PotionRestore)
			expect(state.Mana).to.equal(70)
			WizardState.restoreMana(state, SpellsConfig.Mana.PotionRestore)
			expect(state.Mana).to.equal(100)
		end)
	end)

	describe("rate limit", function()
		it("allows a burst, then refuses until tokens refill", function()
			local state = WizardState.new(0)
			for _ = 1, SpellsConfig.Casting.RequestBurst do
				expect(WizardState.takeRequestToken(state, 0)).to.equal(true)
			end
			expect(WizardState.takeRequestToken(state, 0)).to.equal(false)
			expect(WizardState.takeRequestToken(state, 1 / SpellsConfig.Casting.MaxRequestsPerSecond)).to.equal(true)
		end)
	end)

	describe("loadout", function()
		it("drops unknown spell ids", function()
			local state = WizardState.new(0)
			WizardState.setLoadout(state, { "Fireball", "NotASpell" })
			expect(state.Loadout[1]).to.equal("Fireball")
			expect(state.Loadout[2]).to.equal("")
			expect(WizardState.spellInSlot(state, 2)).to.equal(nil)
		end)
	end)
end
