import unittest

from integration import ClientFixture
from panel import click, plain
from recovery import plain_data


class Sessions(ClientFixture, unittest.TestCase):
    def record(self, seconds=120, coins=500):
        click(self.p.play)
        self.loot(3, "x2")
        s = self.ctrl.session
        s.Record(s, "coins", "coins", coins)
        self.api.advance(seconds)
        click(self.p.stop)

    def open(self):
        self.g.SlashCmdList.LOOTFLOW("sessions")
        return self.ctrl.dashboard.sessions

    def test_runs_estimate_and_recorded_chat(self):
        self.enter()
        self.record()
        s = self.open()
        self.assertEqual(s.page, "Runs")
        click(s.lines[1])
        self.assertIn("Vendor", plain(s.lines[1].sub))
        click(s.tabs.Loot)
        self.assertEqual(s.value.loot[1].quantity, 2)
        before = plain_data(self.g.LootFlowHistoryDB)
        self.c.lua.execute("""
            function ChatFrame_OpenChat(text) draft = text end
            local c = ...
            function c:Prices(id,rule) return rule,{vendor=3500} end
        """, self.ctrl)
        click(s.estimate)
        self.assertEqual(s.value.profit, 7500)
        self.assertIn("Change", plain(s.lines[1].sub))
        click(s.share)
        self.assertIn("[LootFlow] Sunken Temple", self.g.draft)
        self.assertIn("55s 00c", self.g.draft)
        self.assertIn("1 run", self.g.draft)
        self.c.lua.execute("local c=...; function c:Prices(id,rule) return rule,{} end", self.ctrl)
        click(s.estimate)
        self.assertTrue(s.value.partial)
        self.assertEqual(s.value.profit, 5500)
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB), before)

    def test_between_runs_personal_and_expenses(self):
        self.enter()
        click(self.p.play)
        session = self.ctrl.session
        session.Record(session, "coin", "coins", 300)
        self.api.advance(40)
        session.Location(session, None)
        self.api.advance(20)
        session.Location(session, "party:Sunken Temple:2")
        session.Record(session, "runes", "loot", 3, 12662, self.c.lua.table(personal=1000), self.c.lua.table())
        self.api.advance(60)
        click(self.p.stop)
        r = self.g.LootFlowHistoryDB.sessions[1]
        r.deduct, r.costs = True, 100
        s = self.open()
        self.assertEqual(s.value.between, 20)
        self.assertEqual(s.value.personal, 3000)
        self.assertEqual(s.value.profit, 200)
        self.assertEqual(s.value.rate, 6000)
        self.assertEqual(s.value.runs[2].gross, 0)
        self.assertEqual(s.value.runs[2].quantity, 3)

    def test_outdoor_and_empty(self):
        s = self.open()
        self.assertTrue(s.empty.shown)
        self.record()
        self.assertFalse(s.tabs.Runs.shown)
        self.assertEqual(s.page, "Loot")
        click(s.tabs.Earnings)
        self.assertEqual(plain(s.lines[6].amount), "55s 00c")
        self.c.lua.execute("function ChatFrame_OpenChat(text) draft = text end")
        click(s.share)
        self.assertNotIn(" run", self.g.draft)
        click(s.delete)
        click(s.remove)
        self.assertTrue(s.empty.shown)
        self.assertEqual(self.ctrl.history.details, 0)

    def test_selection_scroll_and_delete_rebuild_history(self):
        self.enter()
        for i in range(10):
            self.record(100-i, i*100)
        s = self.open()
        d = self.ctrl.dashboard
        self.assertFalse(d.graph.shown)
        s.buttons[1].Fire(s.buttons[1], "OnMouseWheel", -1)
        self.assertEqual(s.buttons[1].row.data.id, 9)
        self.assertEqual(s.record.id, 10)
        click(s.sorts.seconds)
        self.assertEqual(s.record.id, 1)
        click(s.buttons[1])
        self.assertEqual(s.record.id, 1)
        click(s.delete)
        click(s.cancel)
        self.assertEqual(len(d.db.sessions), 10)
        click(s.delete)
        click(s.sorts.profit)
        self.assertFalse(s.confirm.shown)
        click(self.p.play)
        entries = plain_data(self.g.LootFlowEntriesDB)
        click(s.delete)
        click(s.remove)
        self.assertEqual(len(d.db.sessions), 9)
        self.assertEqual(self.ctrl.session.state, "running")
        self.assertEqual(plain_data(self.g.LootFlowEntriesDB), entries)
        click(d.overview)
        self.assertTrue(d.graph.shown)
        self.assertEqual(len(d.view.current.rows), 9)
        self.login(history=plain_data(self.g.LootFlowHistoryDB))
        self.assertIsNone(self.ctrl.history.warning)
        self.assertEqual(len(self.open().rows), 9)
