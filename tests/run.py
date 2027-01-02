"""Run source tests or run the same suite against the extracted versioned ZIP."""
import unittest

from lupa.lua51 import LuaError

from client import Client, ROOT
from calculations import Calculations
from panel import Panel
from integration import Integration
from feed import Feed
from recovery import Recovery
from pricing import Pricing
from tracking import Tracking
from updates import UpdateNotices
from overview import Overview
from sessions import Sessions
from dungeon_stats import Statistics
from farms import Farms
from trinkets import Trinkets
from loot import Loot
from expenses import Expenses


def replay(source):
    client = Client(source)
    clock = client.start()
    clock.Resume(clock)
    for seconds in (491, 514, 496, 522):
        client.api.advance(seconds)
    client.api.advance(192)  # Outside the instance, still on the session clock.
    return clock.Elapsed(clock)


class Foundation(unittest.TestCase):
    source = ROOT / "src"

    def test_idle_load_and_duplicate_events(self):
        c = Client(self.source)
        self.assertEqual(c.loaded, [
            "Core/Clock.lua", "Core/Valuation.lua", "Core/Session.lua", "Core/Statistics.lua", "Core/Lockouts.lua", "Core/Updates.lua",
            "Storage/Session.lua", "Storage/History.lua", "Core/Overview.lua", "Core/Inspection.lua", "Core/Dungeons.lua", "Core/Farms.lua", "Core/Feed.lua", "Core/Loot.lua",
            "Pricing/Providers.lua", "Pricing/Rules.lua", "Core/Expenses.lua", "UI/PanelModel.lua",
            "UI/Panel.lua", "UI/Minimap.lua", "UI/Bar.lua", "UI/Unlock.lua", "UI/PriceEditor.lua", "UI/Values.lua", "UI/Dashboard.lua", "UI/Statistics.lua", "UI/Sessions.lua", "UI/FarmPicker.lua", "UI/RouteBuilder.lua", "UI/Companion.lua", "UI/Farms.lua", "UI/Feed.lua", "UI/Loot.lua", "UI/CategoryBrowser.lua", "UI/Expenses.lua", "UI/Settings.lua", "Client/Messages.lua",
            "Client/Kills.lua", "Client/Resets.lua", "Client/Updates.lua", "Client/Trinkets.lua", "Client/Controller.lua", "Bootstrap.lua",
        ])
        c.api.emit("ADDON_LOADED", "AnotherAddon")
        self.assertIsNone(c.addon.sessionClock)
        clock = c.start()
        c.api.advance(30)
        self.assertEqual(clock.Elapsed(clock), 0)
        clock.Resume(clock)
        c.api.advance(5)
        again = c.start()
        self.assertEqual(again.Elapsed(again), 5)
        self.assertEqual(len(c.api.actions), 0)
        self.assertIsNone(c.lua.globals().LootFlow)

    def test_pause_resume_idempotent(self):
        c = Client(self.source)
        clock = c.start()
        clock.Resume(clock)
        c.api.advance(2.5)
        clock.Resume(clock)
        c.api.advance(1)
        clock.Pause(clock)
        c.api.advance(900)
        clock.Pause(clock)
        self.assertEqual(clock.Elapsed(clock), 3.5)
        clock.Resume(clock)
        c.api.advance(10)
        self.assertEqual(clock.Elapsed(clock), 13.5)

    def test_offline_gap_excluded_on_fresh_client(self):
        first = Client(self.source)
        old = first.start()
        old.Resume(old)
        first.api.advance(1200)
        elapsed = old.Elapsed(old)
        second = Client(self.source)
        second.start()
        second.api.advance(1800)
        restored = second.addon.NewClock(second.lua.globals().GetTime, elapsed)
        restored.Resume(restored)
        second.api.advance(600)
        self.assertEqual(restored.Elapsed(restored), 1800)

    def test_isolated_clocks_and_actions(self):
        a, b = Client(self.source), Client(self.source)
        a.api.advance(10)
        a.lua.globals().ResetInstances()
        self.assertEqual(len(a.api.actions), 1)
        self.assertEqual(len(b.api.actions), 0)
        self.assertEqual(b.lua.globals().GetTime(), 0)
        with self.assertRaises(LuaError):
            b.api.advance(-1)

    def test_repeated_reference_timing(self):
        self.assertEqual([replay(self.source) for _ in range(2)], [2215, 2215])


if __name__ == "__main__":
    unittest.main(verbosity=2)
