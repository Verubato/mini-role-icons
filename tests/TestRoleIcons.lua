-- Drives the role icon swap through the CompactUnitFrame_UpdateRoleIcon hook and addon:Refresh,
-- the only two public entry points UpdateRoleIcon has.
--
-- The mock's issecretvalue always answers false (see build/Lua/WowMock.lua), so the secret
-- branches below swap it out for one that recognises a chosen sentinel as the only secret
-- value, exactly where a real secret role or class tag would arrive.

local fw = require("TestFramework")
local harness = require("AddonHarness")
local WowMock = require("WowMock")

---Overrides one or more globals for the duration of fn, restoring them even if fn raises,
---so one failing assertion can't leave a later test running against a patched global.
---@param overrides table<string, any>
---@param fn fun()
local function WithGlobals(overrides, fn)
	local reals = {}

	for name, value in pairs(overrides) do
		reals[name] = _G[name]
		_G[name] = value
	end

	local ok, err = pcall(fn)

	for name, value in pairs(reals) do
		_G[name] = value
	end

	if not ok then
		error(err, 0)
	end
end

local function NewFrame(unit, role)
	_G.UnitGroupRolesAssigned = function()
		return role
	end

	return {
		unit = unit,
		roleIcon = WowMock.NewFrame("Texture"),
	}
end

fw.describe("MiniRoleIcons - GetIconPath", function()
	local context
	local db

	fw.before_each(function()
		context = harness.Run("MiniRoleIcons")
		db = _G.MiniRoleIconsDB
	end)

	fw.it("builds the icon texture from the configured path and role", function()
		local frame = NewFrame("party1", "TANK")

		_G.CompactUnitFrame_UpdateRoleIcon(frame)

		fw.eq(frame.roleIcon:GetTexture(), db.IconsPath .. "TANK.tga", "path built from IconsPath and role")
	end)

	fw.it("reuses the same built path for a second unit sharing a role", function()
		local first = NewFrame("party1", "HEALER")
		_G.CompactUnitFrame_UpdateRoleIcon(first)

		local second = NewFrame("party2", "HEALER")
		_G.CompactUnitFrame_UpdateRoleIcon(second)

		fw.eq(second.roleIcon:GetTexture(), first.roleIcon:GetTexture(), "same role, same built path")
	end)

	fw.it("rebuilds the path once IconsPath changes", function()
		local frame = NewFrame("party1", "DAMAGER")
		_G.CompactUnitFrame_UpdateRoleIcon(frame)

		local before = frame.roleIcon:GetTexture()

		db.IconsPath = "Interface\\AddOns\\MiniRoleIcons\\Icons\\Custom\\"
		context.Addon:Refresh()

		fw.neq(frame.roleIcon:GetTexture(), before, "path rebuilt against the new IconsPath")
		fw.eq(frame.roleIcon:GetTexture(), db.IconsPath .. "DAMAGER.tga", "rebuilt path matches the new IconsPath")
	end)
end)

fw.describe("MiniRoleIcons - GetClassColor", function()
	local db

	fw.before_each(function()
		harness.Run("MiniRoleIcons")
		db = _G.MiniRoleIconsDB
		db.ClassColorsEnabled = true
	end)

	fw.it("colors the icon from RAID_CLASS_COLORS for a known class", function()
		_G.UnitClass = function()
			return "Warrior", "WARRIOR"
		end

		local frame = NewFrame("party1", "TANK")
		_G.CompactUnitFrame_UpdateRoleIcon(frame)

		local r, g, b = frame.roleIcon:GetVertexColor()
		local expected = _G.RAID_CLASS_COLORS.WARRIOR

		fw.eq(r, expected.r, "red channel matches the class color")
		fw.eq(g, expected.g, "green channel matches the class color")
		fw.eq(b, expected.b, "blue channel matches the class color")
	end)

	fw.it("falls back to white when the class tag is secret", function()
		-- The sentinel is a real class tag, so a guard that failed to fire would resolve
		-- RAID_CLASS_COLORS.WARRIOR and paint the icon warrior-red instead of white.
		local sentinel = "WARRIOR"

		_G.UnitClass = function()
			return "Warrior", sentinel
		end

		local frame = NewFrame("party1", "TANK")

		WithGlobals({
			issecretvalue = function(v)
				return v == sentinel
			end,
		}, function()
			_G.CompactUnitFrame_UpdateRoleIcon(frame)
		end)

		local r, g, b, a = frame.roleIcon:GetVertexColor()

		fw.eq(r, 1, "GetClassColor returned nil, so red stayed at white")
		fw.eq(g, 1, "green stayed at white")
		fw.eq(b, 1, "blue stayed at white")
		fw.eq(a, 1, "alpha stayed at white")
	end)
end)

fw.describe("MiniRoleIcons - UpdateRoleIcon enable/disable round trip", function()
	local context
	local db

	fw.before_each(function()
		context = harness.Run("MiniRoleIcons")
		db = _G.MiniRoleIconsDB
	end)

	fw.it("captures the original texture before swapping and restores it once disabled", function()
		local frame = NewFrame("party1", "TANK")
		frame.roleIcon:SetTexture("Interface\\Blizzard\\OriginalRoleIcon")
		frame.roleIcon:SetSize(20, 20)

		_G.CompactUnitFrame_UpdateRoleIcon(frame)

		fw.eq(frame.roleIcon:GetTexture(), db.IconsPath .. "TANK.tga", "swapped to our own icon")

		db.IconsEnabled = false
		context.Addon:Refresh()

		fw.eq(frame.roleIcon:GetTexture(), "Interface\\Blizzard\\OriginalRoleIcon", "restored to blizzard's texture")

		local width, height = frame.roleIcon:GetSize()

		fw.eq(width, 20, "restored width")
		fw.eq(height, 20, "restored height")
	end)

	fw.it("does not restore an icon that was never swapped", function()
		db.IconsEnabled = false

		local frame = NewFrame("party1", "TANK")
		frame.roleIcon:SetTexture("Interface\\Blizzard\\OriginalRoleIcon")

		_G.CompactUnitFrame_UpdateRoleIcon(frame)

		fw.eq(frame.roleIcon:GetTexture(), "Interface\\Blizzard\\OriginalRoleIcon", "never touched, so nothing to restore")
	end)
end)

fw.describe("MiniRoleIcons - secret role guard", function()
	fw.it("leaves the icon untouched when the role is secret", function()
		local sentinel = {}
		harness.Run("MiniRoleIcons")
		local db = _G.MiniRoleIconsDB

		db.IconsEnabled = true

		_G.UnitGroupRolesAssigned = function()
			return sentinel
		end

		local frame = {
			unit = "party1",
			roleIcon = WowMock.NewFrame("Texture"),
		}
		frame.roleIcon:SetTexture("Interface\\Blizzard\\OriginalRoleIcon")

		WithGlobals({
			issecretvalue = function(v)
				return v == sentinel
			end,
		}, function()
			_G.CompactUnitFrame_UpdateRoleIcon(frame)
		end)

		fw.eq(frame.roleIcon:GetTexture(), "Interface\\Blizzard\\OriginalRoleIcon", "secret role returned before any swap")
	end)

	fw.it("still skips the icon on a later refresh while the role stays secret", function()
		local sentinel = {}
		local context = harness.Run("MiniRoleIcons")
		local db = _G.MiniRoleIconsDB

		db.IconsEnabled = true

		_G.UnitGroupRolesAssigned = function()
			return sentinel
		end

		local frame = {
			unit = "party1",
			roleIcon = WowMock.NewFrame("Texture"),
		}
		frame.roleIcon:SetTexture("Interface\\Blizzard\\OriginalRoleIcon")

		WithGlobals({
			issecretvalue = function(v)
				return v == sentinel
			end,
		}, function()
			fw.no_error(function()
				_G.CompactUnitFrame_UpdateRoleIcon(frame)
				context.Addon:Refresh()
			end, "a secret role on both the hook call and the refresh it queues")
		end)

		fw.eq(frame.roleIcon:GetTexture(), "Interface\\Blizzard\\OriginalRoleIcon", "still untouched after the refresh")
	end)
end)

fw.describe("MiniRoleIcons - icon position", function()
	local context
	local db

	local function NewPositionFrame(unit, role)
		_G.UnitGroupRolesAssigned = function()
			return role
		end

		local frame = WowMock.NewFrame("Frame")
		frame.unit = unit
		frame.roleIcon = frame:CreateTexture()
		frame.name = frame:CreateFontString()

		return frame
	end

	local function LayoutLegacy(frame)
		frame.roleIcon:ClearAllPoints()
		frame.roleIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -2)
		frame.name:ClearAllPoints()
		frame.name:SetPoint("TOPLEFT", frame.roleIcon, "TOPRIGHT", 0, -1)
		frame.name:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -3)
	end

	local function LayoutCentred(frame)
		frame.roleIcon:ClearAllPoints()
		frame.roleIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -2)
		frame.name:ClearAllPoints()
		frame.name:SetPoint("CENTER", frame, "CENTER", 0, 0)
	end

	local function AssertPoint(region, index, point, relativeTo, relativePoint, x, y, label)
		local p, r, rp, px, py = region:GetPoint(index)

		fw.eq(p, point, label .. " point")
		fw.eq(r, relativeTo, label .. " relativeTo")
		fw.eq(rp, relativePoint, label .. " relativePoint")
		fw.eq(px, x, label .. " x")
		fw.eq(py, y, label .. " y")
	end

	local function AssertLegacy(frame, label)
		fw.eq(frame.roleIcon:GetNumPoints(), 1, label .. " icon point count")
		AssertPoint(frame.roleIcon, 1, "TOPLEFT", frame, "TOPLEFT", 3, -2, label .. " icon")
		fw.eq(frame.name:GetNumPoints(), 2, label .. " name point count")
		AssertPoint(frame.name, 1, "TOPLEFT", frame.roleIcon, "TOPRIGHT", 0, -1, label .. " name 1")
		AssertPoint(frame.name, 2, "TOPRIGHT", frame, "TOPRIGHT", -3, -3, label .. " name 2")
	end

	local function AssertCentred(frame, label)
		fw.eq(frame.name:GetNumPoints(), 1, label .. " name point count")
		AssertPoint(frame.name, 1, "CENTER", frame, "CENTER", 0, 0, label .. " name")
	end

	local function Hook(frame)
		LayoutLegacy(frame)
		_G.CompactUnitFrame_UpdateRoleIcon(frame)
	end

	fw.before_each(function()
		context = harness.Run("MiniRoleIcons")
		db = _G.MiniRoleIconsDB

		-- the saved variables outlive a harness run, so put back what earlier cases changed
		db.IconsEnabled = true
		db.IconsAnchor = "DEFAULT"
		db.IconsOffsetX = 0
		db.IconsOffsetY = 0
	end)

	fw.it("leaves blizzard's points alone with the default anchor", function()
		local frame = NewPositionFrame("party1", "TANK")

		Hook(frame)

		AssertLegacy(frame, "default")
	end)

	fw.it("moves the icon and frees a chained name from it", function()
		db.IconsAnchor = "RIGHT"
		db.IconsOffsetX = -2
		db.IconsOffsetY = 0

		local frame = NewPositionFrame("party1", "TANK")

		Hook(frame)

		fw.eq(frame.roleIcon:GetNumPoints(), 1, "icon point count")
		AssertPoint(frame.roleIcon, 1, "RIGHT", frame, "RIGHT", -2, 0, "icon")
		fw.eq(frame.name:GetNumPoints(), 2, "name point count")
		AssertPoint(frame.name, 1, "TOPLEFT", frame, "TOPLEFT", 3, -3, "name 1")
		AssertPoint(frame.name, 2, "TOPRIGHT", frame, "TOPRIGHT", -3, -3, "name 2")
	end)

	fw.it("keeps the name chained to the icon when the anchor is the icon's own corner", function()
		db.IconsAnchor = "TOPLEFT"
		db.IconsOffsetX = 5
		db.IconsOffsetY = -5

		local frame = NewPositionFrame("party1", "TANK")

		Hook(frame)

		AssertPoint(frame.roleIcon, 1, "TOPLEFT", frame, "TOPLEFT", 5, -5, "icon")
		AssertPoint(frame.name, 1, "TOPLEFT", frame.roleIcon, "TOPRIGHT", 0, -1, "name 1")
	end)

	fw.it("does not touch a name that is not chained to the icon", function()
		db.IconsAnchor = "BOTTOMRIGHT"

		local frame = NewPositionFrame("party1", "TANK")
		LayoutCentred(frame)
		_G.CompactUnitFrame_UpdateRoleIcon(frame)

		AssertPoint(frame.roleIcon, 1, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0, "icon")
		AssertCentred(frame, "name")
	end)

	fw.it("restores blizzard's points when the anchor returns to default", function()
		db.IconsAnchor = "RIGHT"

		local frame = NewPositionFrame("party1", "TANK")
		Hook(frame)

		db.IconsAnchor = "DEFAULT"
		context.Addon:Refresh()

		AssertLegacy(frame, "restored")
	end)

	fw.it("restores blizzard's points when custom icons are turned off", function()
		db.IconsAnchor = "RIGHT"

		local frame = NewPositionFrame("party1", "TANK")
		Hook(frame)

		db.IconsEnabled = false
		context.Addon:Refresh()

		AssertLegacy(frame, "disabled")
	end)

	fw.it("recaptures after blizzard lays the frame out again", function()
		db.IconsAnchor = "RIGHT"

		local frame = NewPositionFrame("party1", "TANK")
		Hook(frame)

		LayoutCentred(frame)
		_G.CompactUnitFrame_UpdateRoleIcon(frame)

		db.IconsAnchor = "DEFAULT"
		context.Addon:Refresh()

		AssertCentred(frame, "relayout")
	end)

	fw.it("re-applies a changed offset and still restores blizzard's points", function()
		db.IconsAnchor = "RIGHT"
		db.IconsOffsetX = -2

		local frame = NewPositionFrame("party1", "TANK")
		Hook(frame)

		db.IconsOffsetX = -8
		context.Addon:Refresh()

		AssertPoint(frame.roleIcon, 1, "RIGHT", frame, "RIGHT", -8, 0, "icon")

		db.IconsAnchor = "DEFAULT"
		context.Addon:Refresh()

		AssertLegacy(frame, "restored")
	end)

	fw.it("moves the icon for a NONE role", function()
		db.IconsAnchor = "RIGHT"

		local frame = NewPositionFrame("party1", "NONE")
		Hook(frame)

		AssertPoint(frame.roleIcon, 1, "RIGHT", frame, "RIGHT", 0, 0, "icon")
	end)

	fw.it("moves the icon for a secret role", function()
		local sentinel = {}
		db.IconsAnchor = "RIGHT"

		local frame = NewPositionFrame("party1", sentinel)

		WithGlobals({
			issecretvalue = function(v)
				return v == sentinel
			end,
		}, function()
			Hook(frame)
		end)

		AssertPoint(frame.roleIcon, 1, "RIGHT", frame, "RIGHT", 0, 0, "icon")
	end)

	fw.it("treats an unknown anchor as default", function()
		db.IconsAnchor = "NOWHERE"

		local frame = NewPositionFrame("party1", "TANK")
		Hook(frame)

		AssertLegacy(frame, "invalid")
	end)

	fw.it("moves a chained name back onto the icon when the anchor becomes the icon's own corner", function()
		db.IconsAnchor = "RIGHT"

		local frame = NewPositionFrame("party1", "TANK")
		Hook(frame)

		db.IconsAnchor = "TOPLEFT"
		context.Addon:Refresh()

		AssertPoint(frame.name, 1, "TOPLEFT", frame.roleIcon, "TOPRIGHT", 0, -1, "name 1")
		AssertPoint(frame.name, 2, "TOPRIGHT", frame, "TOPRIGHT", -3, -3, "name 2")
	end)

	fw.it("keeps the saved originals when the current points are secret", function()
		db.IconsAnchor = "RIGHT"

		local frame = NewPositionFrame("party1", "TANK")
		Hook(frame)

		local sentinel = {}
		local points = frame.roleIcon.__points[1]
		local x = points[4]
		points[4] = sentinel

		WithGlobals({
			issecretvalue = function(v)
				return v == sentinel
			end,
		}, function()
			context.Addon:Refresh()
		end)

		points[4] = x

		db.IconsAnchor = "DEFAULT"
		context.Addon:Refresh()

		AssertLegacy(frame, "after secret")
	end)

	fw.it("does not touch a name that has no point on the icon", function()
		db.IconsAnchor = "RIGHT"

		local frame = NewPositionFrame("party1", "TANK")
		LayoutCentred(frame)

		local clears = 0
		local clearAllPoints = frame.name.ClearAllPoints

		frame.name.ClearAllPoints = function(self)
			clears = clears + 1
			clearAllPoints(self)
		end

		_G.CompactUnitFrame_UpdateRoleIcon(frame)

		fw.eq(clears, 0, "name was never cleared")
	end)
end)

fw.describe("MiniRoleIcons - position defaults", function()
	fw.it("seeds the position settings on a fresh DB and builds the panel", function()
		_G.MiniRoleIconsDB = nil

		fw.no_error(function()
			harness.Run("MiniRoleIcons")
		end, "addon load with a fresh DB")

		local db = _G.MiniRoleIconsDB

		fw.eq(db.IconsAnchor, "DEFAULT", "anchor default")
		fw.eq(db.IconsOffsetX, 0, "x default")
		fw.eq(db.IconsOffsetY, 0, "y default")
	end)
end)
