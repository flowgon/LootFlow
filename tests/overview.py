import unittest

from integration import ClientFixture
from panel import click, plain
from recovery import plain_data


class Overview(ClientFixture, unittest.TestCase):
    def test_sidebar_uses_installed_version(self):
        for api, version in (("C_AddOns.GetAddOnMetadata", "0.1.1-dev"), ("GetAddOnMetadata", "v1.2.3")):
            self.login(before_login=f"""
                C_AddOns = {{}}
                {api} = function(name, key)
                    assert(name == "LootFlow" and key == "Version")
                    return "{version}"
                end
            """)
            d = self.open_dashboard()
            self.assertEqual(plain(d.version), "v" + version.lstrip("v"))
            self.assertGreaterEqual(d.version.y, d.unlock.y + d.unlock.h)
            self.assertLessEqual(d.version.y + d.version.h, d.frame.h)

    def test_dashboard_formats_large_values_without_changing_tracker(self):
        self.finish(seconds=157*3600+37*60+12, coins=172331500)
        d = self.open_dashboard()
        self.assertEqual(plain(d.cards[2].value), "17,233g 15s")
        self.assertEqual(plain(d.cards[3].value), "157h 37m")
        self.assertEqual(plain(d.recent.rows[1].time), "157:37:12")
        self.assertEqual(plain(d.earnings["values"][5]), "17,233g 15s")
        self.assertNotIn(",", self.c.addon.PanelMoney(172331500))

    def test_filter_states_and_dashboard_actions(self):
        self.finish()
        d = self.open_dashboard()
        farm = d.controls.farm
        self.assertFalse(d.reset.enabled)
        idle = farm.border.color[2]
        farm.Fire(farm, "OnEnter")
        self.assertGreater(farm.border.color[2], idle)
        click(farm)
        farm.Fire(farm, "OnLeave")
        self.assertTrue(farm.open)
        self.assertEqual(farm.arrow.tint[2], self.c.addon.Graphite.mint[2])
        click(d.controls.period)
        self.assertFalse(farm.open)
        self.assertEqual(farm.border.color[2], idle)
        click(d.choices[2])
        self.assertFalse(d.reset.enabled)
        click(farm)
        click(d.choices[2])
        self.assertTrue(d.reset.enabled)
        click(d.reset)
        self.assertFalse(d.reset.enabled)
        self.assertEqual(len(d.view.days),7)
        self.assertIsNone(d.recent.rows[1].stripe)
        self.assertIsNotNone(d.recent.rows[2].stripe)
        click(d.close)
        self.assertFalse(d.frame.shown)
        self.g.SlashCmdList.LOOTFLOW("hide")
        click(self.open_dashboard().showTracker)
        self.assertTrue(self.p.frame.shown)
        self.assertFalse(d.frame.shown)

    def open_dashboard(self):
        self.g.SlashCmdList.LOOTFLOW("dashboard")
        return self.ctrl.dashboard

    def finish(self, seconds=60, coins=500):
        self.enter()
        click(self.p.play)
        s = self.ctrl.session
        s.Record(s, "coins", "coins", coins)
        self.api.advance(seconds)
        click(self.p.stop)
        return s

    def test_calendar_and_login(self):
        d = self.open_dashboard()
        self.assertTrue(d.frame.shown)
        self.assertTrue(d.recent.empty.shown)
        self.assertGreater(len(d.view.days), 145)
        self.assertEqual(len(d.view.current.rows), 0)
        self.finish()
        self.assertEqual(len(d.view.current.rows), 1)
        self.assertEqual(d.view.current.rate, 30000)
        self.assertEqual(plain(d.cards[1].value), "3g 00s")
        self.assertEqual(d.highlights.rows[1].sub.text.split("  ")[0], "Sunken Temple")

    def test_calendar_filters_metrics_and_recovery(self):
        self.finish()
        self.c.lua.execute('function UnitName() return "Thorn" end; function GetRealmName() return "East" end')
        self.enter("Maraudon")
        click(self.p.play)
        self.api.advance(180)
        self.loot(3, "x2")
        click(self.p.stop)
        d = self.open_dashboard()
        self.assertEqual(d.view.current.profit, 5500)
        self.assertEqual(d.view.current.rate, 82500)
        self.assertEqual(d.view.active, 1)
        click(d.highlights.tabs.Drops)
        self.assertEqual(d.highlights.rows[1].name.text, "Rugged Leather")
        self.assertEqual(plain(d.highlights.rows[1].value), "25s 00c")
        click(d.highlights.rows[1])
        self.assertEqual(d.selected.data.character, "Thorn")
        self.assertEqual(plain(d.earnings["values"][5]), "50s 00c")
        click(d.recent.clear)
        self.assertIsNone(d.day)
        click(d.controls.period)
        click(d.choices[2])
        self.assertEqual(len(d.view.days), 7)
        self.assertFalse(d.graph.cells[8].shown)
        click(d.graph.tabs.seconds)
        self.assertEqual(d.metric, "seconds")
        click(d.graph.cells[1])
        self.assertTrue(d.recent.empty.shown)
        self.assertEqual(plain(d.earnings["values"][5]), "0c")
        click(d.graph.cells[7])
        self.assertEqual(len(d.day.rows), 2)
        self.assertEqual(set(d.controls.keys()), {"period", "character", "farm"})
        self.assertNotIn("realm", d.view.choices)
        self.assertEqual(d.recent.rows[1].tip.split("  ·  ")[0], "Thorn")
        self.assertNotIn("East", d.recent.rows[1].tip)
        click(d.controls.farm)
        self.assertEqual((d.menu.x, d.menu.w), (d.controls.farm.x, d.controls.farm.w))
        self.assertLess(d.menu.x + d.menu.w, d.close.x)
        click(d.choices[2])
        self.assertEqual(d.view.current.profit, 5000)
        click(d.controls.character)
        click(d.choices[3])
        self.assertEqual(len(d.view.current.rows), 0)
        click(d.controls.character)
        click(d.choices[1])
        click(d.highlights.tabs.Farms)
        click(d.highlights.rows[1])
        self.assertEqual(d.filters.farm, "Maraudon")
        self.api.emit("PLAYER_LOGOUT")
        self.login(history=plain_data(self.g.LootFlowHistoryDB), saved=plain_data(self.g.LootFlowSessionDB))
        self.enter()
        click(self.p.stop)
        d = self.open_dashboard()
        self.assertEqual(len(d.view.days), 7)
        self.assertEqual(len(d.view.current.rows), 2)
        self.assertEqual(d.view.current.profit, 5500)
        click(d.settings)
        self.assertTrue(self.ctrl.editor.frame.shown)
        self.assertFalse(d.frame.shown)

    def test_net_losses_and_frozen_item_values(self):
        self.enter()
        click(self.p.play)
        s = self.ctrl.session
        self.api.advance(30)
        self.loot(1)
        s.SetExpense(s, 1, 5500)
        self.ctrl.options.expenses = True
        self.ctrl.options.personal = True
        self.c.lua.execute("""
            local s = ...
            s:Record("personal", "loot", 3, 10, {personal=80000}, {})
            s:Record("market", "loot", 1, 12, {"tsmMin"}, {tsmMin=1000})
        """, s)
        self.enter(None)
        click(self.p.stop)
        self.ctrl.options.expenses = False
        self.g.price = 100
        d = self.open_dashboard()
        self.assertEqual(d.view.current.profit, -2000)
        self.assertEqual(d.view.current.rate, -240000)
        self.assertEqual(d.view.current.market, 1000)
        self.assertEqual(d.view.richest.data.personal, 240000)
        self.assertEqual(d.view.richest.data.farm, "Sunken Temple")
        self.assertEqual(len(d.view.drops), 2)
        self.assertEqual(d.view.drops[1].price, 2500)
        click(d.controls.period)
        click(d.choices[3])
        self.assertEqual(len(d.view.days), 14)
        click(d.graph.tabs.rate)
        self.assertGreater(d.graph.cells[14].fill.h, 1)
        click(d.highlights.rows[3])
        self.assertEqual(d.day.profit, -2000)

    def test_previous_period_and_scrolling(self):
        self.finish()
        self.api.advance(8 * 86400)
        for i in range(7):
            self.finish(coins=100+i)
        d = self.open_dashboard()
        click(d.controls.period)
        click(d.choices[2])
        self.assertEqual(d.view.prior.profit, 500)
        self.assertIn("+44%", d.cards[2].change.text)
        self.assertEqual(d.recent.rows[1].row.profit, 106)
        box = d.recent
        box.Fire(box, "OnMouseWheel", -1)
        self.assertEqual(box.rows[1].row.profit, 105)
        click(box.rows[2])
        self.assertEqual(plain(d.earnings["values"][5]), "1s 04c")
        click(box.rows[2])
        self.assertIsNone(d.selected)
        click(d.graph.peak)
        self.assertEqual(d.day.profit, 721)

    def test_missing_and_future_history_stay_isolated(self):
        for db in ({"version": 9}, {"version": 1, "period": 7, "sessions": {1: {"id": 55}}}):
            self.login(history=db)
            self.finish()
            d = self.open_dashboard()
            self.assertIn("unavailable", d.status.text)
            self.assertEqual(plain_data(self.g.LootFlowHistoryDB), db)
            self.assertEqual(self.ctrl.session.state, "stopped")

    def test_empty_stops_and_capacity_do_not_overwrite_results(self):
        self.enter()
        click(self.p.play)
        click(self.p.stop)
        self.assertEqual(len(self.g.LootFlowHistoryDB.sessions), 0)
        self.finish()
        self.ctrl.history.details = 50000
        before = plain_data(self.g.LootFlowHistoryDB)
        self.finish()
        self.assertIn("full", self.ctrl.history.warning)
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB), before)

    def test_period_crossing_year_and_leap_day(self):
        db = self.g.LootFlowHistoryDB
        stamp = self.c.lua.eval("time({year=2024,month=3,day=1,hour=12})")
        v = self.c.addon.Overview(db, stamp, self.c.lua.table())
        self.assertEqual(len(v.days), 153)
        self.assertEqual(v.days[len(v.days)-1].day, 29)
        stamp = self.c.lua.eval("time({year=2024,month=12,day=31,hour=12})")
        v = self.c.addon.Overview(db, stamp, self.c.lua.table())
        self.assertEqual(len(v.days), 184)

    def test_outdoor_farm_survives_reload_and_pending_is_visible(self):
        self.login(price=None)
        self.enter(None)
        click(self.p.play)
        self.loot(3)
        self.api.advance(10)
        self.api.emit("PLAYER_LOGOUT")
        self.login(saved=plain_data(self.g.LootFlowSessionDB), price=None,
                   before_login='function GetZoneText() return "Town" end')
        self.enter(None)
        click(self.p.stop)
        d = self.open_dashboard()
        self.assertEqual(d.view.richest.data.farm, "Swamp of Sorrows")
        self.assertEqual(d.view.current.pending, 1)
        self.assertIn("unpriced", d.status.text)
        self.assertEqual(d.view.current.profit, 0)

    def test_repeated_opens_and_period_changes_reuse_frames(self):
        self.finish()
        d = self.open_dashboard()
        n = len(self.g.UIParent.children)
        for i in [3, 2, 1]:
            click(d.controls.period)
            click(d.choices[i])
            d.frame.Hide(d.frame)
            self.g.SlashCmdList.LOOTFLOW("overview")
            self.assertTrue(d.frame.shown)
            self.assertEqual(len(self.g.UIParent.children), n)
        self.assertTrue(d.graph.legend.shown)
        self.assertFalse(d.graph.axis.shown)
