import unittest

from integration import ClientFixture
from panel import click, confirm, plain
from recovery import plain_data


class Sessions(ClientFixture, unittest.TestCase):
    def record(self, seconds=120, coins=500):
        click(self.p.play)
        self.loot(3, "x2")
        s = self.ctrl.session
        s.Record(s, "coins", "coins", coins)
        self.api.advance(seconds)
        confirm(self.p, self.p.stop)

    def open(self):
        self.g.SlashCmdList.LOOTFLOW("sessions")
        return self.ctrl.dashboard.sessions

    def test_compare_selection_sort_swap_and_refresh(self):
        self.record(100)
        s = self.open()
        self.assertFalse(s.compare.enabled)
        self.record(200, 1500)
        s = self.open()
        self.assertTrue(s.compare.enabled)
        click(s.buttons[1])
        before = plain_data(self.g.LootFlowHistoryDB)
        click(s.compare)
        self.assertTrue(s.pick.shown)
        self.assertTrue(s.buttons[1].badge.shown and s.buttons[1].letter.shown)
        self.assertFalse(s.buttons[1].candidate.shown)
        self.assertFalse(s.buttons[2].candidate.shown)
        self.assertEqual(plain(s.buttons[1].letter), "A")
        self.assertFalse(s.actions.shown)
        click(s.buttons[1])
        self.assertIsNone(s.comparison)
        click(s.sorts.rate)
        self.assertTrue(s.picking)
        self.assertEqual(s.record.id, 2)
        self.assertTrue(s.buttons[2].badge.shown)
        self.assertFalse(s.buttons[1].badge.shown)
        click(s.buttons[1])
        c = s.comparison
        self.assertFalse(s.inspector.shown or s.listFrame.shown)
        self.assertEqual(c.page, "Overview")
        self.assertFalse(c.tabs.Runs.shown)
        self.assertIn("#2", plain(c.headers[1].identity))
        self.assertEqual(c.metrics.Overview[1].gap, 6500*18-5500*36)
        click(c.total)
        self.assertEqual(plain(c.gap), "+10s 00c")
        click(c.swap)
        self.assertEqual(plain(c.gap), "-10s 00c")
        self.assertIn("#1", plain(c.headers[1].identity))
        click(c.change)
        self.assertTrue(s.picking)
        self.assertEqual(s.record.id, 1)
        click(s.cancelPick)
        self.assertTrue(s.actions.shown)
        self.assertFalse(s.buttons[1].badge.shown or s.buttons[2].candidate.shown)
        self.assertTrue(s.buttons[1].hoverFill.shown)
        click(s.compare)
        click(s.buttons[2])
        click(c.back)
        self.assertTrue(s.inspector.shown and s.listFrame.shown)
        click(s.compare)
        click(s.buttons[2])
        d = self.ctrl.dashboard
        d.filters.character = "Nobody"
        d.Refresh(d)
        self.assertFalse(c.frame.shown)
        self.assertIsNone(c.pair)
        self.assertTrue(s.empty.shown)
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB), before)

    def test_compare_candidate_follows_pointer_and_recycled_rows(self):
        for i in range(10):
            self.record()
        s = self.open()
        row = s.buttons[1]
        original = row.name.x
        click(s.compare)
        x = row.name.x
        row.Fire(row, "OnEnter")
        self.assertEqual(plain(row.letter), "A")
        self.assertFalse(row.candidate.shown)
        row.Fire(row, "OnMouseWheel", -1)
        self.assertTrue(row.candidate.shown and row.badge.shown and row.edge.shown)
        self.assertEqual(plain(row.letter), "B")
        self.assertEqual(row.edge.color[3], row.badge.color[3])
        self.assertGreater(row.badge.color[3], row.badge.color[1])
        self.assertEqual(row.name.x, x)
        row.Fire(row, "OnMouseWheel", 1)
        self.assertEqual(plain(row.letter), "A")
        self.assertFalse(row.candidate.shown)
        row.Fire(row, "OnLeave")
        self.assertTrue(row.badge.shown and row.edge.shown)
        other = s.buttons[2]
        other.Fire(other, "OnEnter")
        self.assertTrue(other.candidate.shown and other.letter.shown)
        self.assertEqual(plain(other.letter), "B")
        other.Fire(other, "OnLeave")
        self.assertFalse(other.candidate.shown or other.badge.shown or other.edge.shown)
        self.assertEqual(other.name.x, x)
        other.Fire(other, "OnEnter")
        click(s.cancelPick)
        self.assertFalse(other.candidate.shown or other.letter.shown or row.badge.shown)
        self.assertEqual(other.name.x, original)
        self.assertTrue(other.hoverFill.shown)

    def test_compare_shared_quotes_and_deductions(self):
        self.record()
        self.record(60)
        db = self.g.LootFlowHistoryDB
        db.sessions[1].deduct, db.sessions[1].costs = False, 9000
        db.sessions[2].deduct, db.sessions[2].costs = True, 8000
        s = self.open()
        before = plain_data(db)
        self.c.lua.execute("""
            local c=...
            calls=0
            function c:Prices(id,rule)
                calls=calls+1
                return rule,{vendor=3500}
            end
        """, self.ctrl)
        click(s.compare)
        click(s.buttons[2])
        c = s.comparison
        self.assertEqual(self.g.calls, 0)
        click(c.estimate)
        click(c.tabs.Breakdown)
        click(c.total)
        self.assertEqual(self.g.calls, 1)
        self.assertEqual(c.metrics.Breakdown[4].gap, 8000)
        self.assertEqual(c.metrics.Breakdown[5][1], -500)
        self.assertEqual(c.metrics.Breakdown[5][2], 7500)
        self.assertTrue(c.lines[5].zero.shown)
        self.assertTrue(c.lines[5].divider.shown)
        self.assertFalse(c.lines[4].divider.shown)
        self.assertLess(c.lines[5].sides[1].bar.x, c.lines[5].sides[2].bar.x)
        self.c.lua.execute("local c=...; function c:Prices(id,rule) return rule,{} end", self.ctrl)
        click(c.estimate)
        self.assertIn("Partial estimate", plain(c.note))
        self.assertEqual(c.metrics.Breakdown[5][1], -2500)
        click(c.recorded)
        self.assertFalse(c.pair.partial)
        self.assertEqual(plain_data(db), before)

    def test_compare_runs_outside_time_and_missing_split(self):
        self.enter()
        self.record(60)
        click(self.p.play)
        session = self.ctrl.session
        session.Record(session, "coin", "coins", 300)
        self.api.advance(40)
        session.Location(session, None)
        self.api.advance(20)
        session.Location(session, "party:Sunken Temple:2")
        self.api.advance(60)
        confirm(self.p, self.p.stop)
        s = self.open()
        click(s.compare)
        click(s.buttons[2])
        c = s.comparison
        self.assertEqual(c.metrics.Overview[1][1], 9000)
        click(c.tabs.Runs)
        self.assertFalse(c.rate.shown)
        self.assertEqual(c.pair.matched, 1)
        self.assertEqual(plain(c.lines[1].gap), "00:20 faster")
        self.assertFalse(c.lines[2].sides[2].track.shown)
        self.assertEqual(plain(c.lines[2].gap), "—")
        self.assertTrue(c.runSummary.shown)
        self.assertFalse(c.runThumb.shown)
        times = c.headers[1].times
        self.assertEqual([plain(times[k]) for k in ("average", "fastest", "slowest")],
                         ["00:50", "00:40", "01:00"])
        self.assertIn("#2", plain(c.headers[1].legend))
        click(c.swap)
        self.assertEqual(plain(times.average), "01:00")
        self.assertEqual(plain(c.headers[2].times.average), "00:50")
        self.assertIn("#1", plain(c.headers[1].runName))
        self.assertIn("00:20 slower", plain(c.note))
        self.assertFalse(c.lines[2].sides[1].track.shown)
        click(c.tabs.Overview)
        self.assertFalse(c.runSummary.shown)

    def test_compare_run_summary_limits_and_legend(self):
        self.enter()
        self.record(100)
        self.record(120)
        db = self.g.LootFlowHistoryDB
        db.sessions[1].runs[1].elapsed = 0
        s = self.open()
        s.rows[1].farm = "A very long custom farm name for the legend"
        s.rows[2].farm = "Maraudon"
        click(s.compare)
        click(s.buttons[2])
        c = s.comparison
        click(c.tabs.Runs)
        self.assertIn("#2", plain(c.headers[1].legend))
        self.assertIn("Maraudon", plain(c.headers[2].legend))
        self.assertEqual(plain(c.headers[2].times.average), "—")
        self.assertEqual(c.pair.matched, 0)
        click(c.swap)
        click(c.estimate)
        self.assertIn("Maraudon", plain(c.headers[1].runName))
        self.assertIn("#2", plain(c.headers[2].legend))
        click(c.back)
        for i in range(2, 7):
            db.sessions[2].runs[i] = self.c.lua.table(key="party:Sunken Temple", elapsed=20, coins=0, kills=0)
        click(s.compare)
        click(s.buttons[1])
        click(c.tabs.Runs)
        self.assertTrue(c.runSummary.shown and c.runThumb.shown)
        self.assertFalse(c.thumb.shown or c.lines[4].shown or c.lines[5].shown)
        self.assertEqual(plain(c.range), "1–3 / 6")
        times = c.headers[2].times
        summary = [plain(times[k]) for k in ("average", "fastest", "slowest")]
        self.assertEqual(summary, ["00:37", "00:20", "02:00"])
        top = c.runThumb.y
        c.lines[1].Fire(c.lines[1], "OnMouseWheel", -1)
        self.assertEqual(plain(c.range), "2–4 / 6")
        for _ in range(6):
            c.lines[3].Fire(c.lines[3], "OnMouseWheel", -1)
        self.assertEqual(plain(c.range), "4–6 / 6")
        self.assertEqual(plain(c.lines[3].name), "Run 6")
        self.assertGreater(c.runThumb.y, top)
        self.assertLess(c.runThumb.y + c.runThumb.h, c.runSummary.y)
        self.assertEqual([plain(times[k]) for k in ("average", "fastest", "slowest")], summary)
        click(c.swap)
        self.assertEqual(plain(c.range), "4–6 / 6")
        self.assertEqual(plain(c.headers[1].times.average), summary[0])
        click(c.tabs.Breakdown)
        self.assertFalse(c.runSummary.shown or c.runThumb.shown)
        self.assertTrue(c.lines[5].shown)
        click(c.tabs.Runs)
        self.assertEqual(plain(c.range), "1–3 / 6")
        self.assertTrue(c.runSummary.shown)

    def test_compare_loot_union_suffix_cache_and_scrollbars(self):
        for i in range(9):
            self.record()
        db = self.g.LootFlowHistoryDB
        for i in range(2, 10):
            db.sessions[9].drops[i] = self.c.lua.table(item=i, quantity=1, price=i, source="vendor", name="Saved")
        db.sessions[9].drops[10] = self.c.lua.table(item=10, quantity=2, price=8000, source="personal")
        db.sessions[9].drops[1].link = "item:8170::::::-1:123"
        db.sessions[8].drops[1].link = "item:8170::::::-2:123"
        s = self.open()
        self.assertTrue(s.listThumb.shown and s.detailThumb.shown)
        y = s.detailThumb.y
        s.lines[1].Fire(s.lines[1], "OnMouseWheel", -1)
        self.assertGreater(s.detailThumb.y, y)
        click(s.tabs.Earnings)
        self.assertFalse(s.detailThumb.shown)
        click(s.compare)
        click(s.buttons[2])
        c = s.comparison
        click(c.total)
        self.assertIn("+50s", plain(c.driver))
        positive = c.driver.color[1]
        click(c.swap)
        self.assertIn("-50s", plain(c.driver))
        self.assertNotEqual(c.driver.color[1], positive)
        click(c.swap)
        click(c.tabs.Breakdown)
        self.assertTrue(c.lines[5].divider.shown)
        click(c.tabs.Loot)
        self.assertFalse(c.lines[5].divider.shown)
        self.assertEqual(plain(c.lines[1].sides[2].text), "—")
        self.assertEqual(plain(c.lines[2].sides[1].text), "—")
        click(c.rate)
        self.assertEqual(plain(c.lines[1].sides[2].text), "—")
        click(c.total)
        self.assertTrue(c.thumb.shown)
        self.assertEqual(len(c.metrics.Loot), 10)
        self.assertEqual(c.metrics.Loot[1].gap, 5000)
        self.assertEqual(c.metrics.Loot[2].gap, -5000)
        self.assertEqual(c.metrics.Loot[1][2], 0)
        b, tip = c.lines[1], self.g.GameTooltip
        b.Fire(b, "OnEnter")
        self.assertEqual(tip.link, "item:8170::::::-1:123")
        for _ in range(8):
            b.Fire(b, "OnMouseWheel", -1)
        self.assertEqual(c.offset, 5)
        self.assertEqual(tip.link, "item:6")
        self.c.lua.execute("""
            C_Item.GetItemInfo = function(id)
                if id == 6 then return "Ring",nil,3,nil,nil,nil,nil,nil,nil,12345 end
            end
        """)
        self.api.emit("GET_ITEM_INFO_RECEIVED", 6, True)
        self.assertEqual(b.icon.icon, 12345)
        click(c.tabs.Overview)
        self.assertFalse(tip.visible or c.thumb.shown)
        click(self.ctrl.dashboard.overview)
        self.assertTrue(self.ctrl.dashboard.recent.thumb.shown)

    def test_compare_untimed_session_and_empty_loot(self):
        self.record()
        self.record()
        for i in (1, 2):
            self.g.LootFlowHistoryDB.sessions[i].drops = self.c.lua.table()
        self.g.LootFlowHistoryDB.sessions[1].seconds = 0
        s = self.open()
        click(s.compare)
        click(s.buttons[2])
        c = s.comparison
        self.assertFalse(c.hourly or c.rate.enabled)
        self.assertEqual(plain(c.headers[1].net), "5s 00c")
        click(c.tabs.Loot)
        self.assertTrue(c.empty.shown)
        self.assertFalse(c.lines[1].shown)

    def test_history_hover_scroll_and_late_item_cache(self):
        self.record()
        r = self.g.LootFlowHistoryDB.sessions[1]
        self.assertEqual(r.drops[1].link, "item:8170:::::::::")
        for i in range(2, 10):
            r.drops[i] = self.c.lua.table(item=i, quantity=1, price=100-i, source="vendor",
                                           link="item:8170", name="Saved")
        s = self.open()
        b, tip = s.lines[1], self.g.GameTooltip
        b.Fire(b, "OnEnter")
        self.assertEqual(tip.link, "item:8170:::::::::")
        self.assertEqual(tip.left, "LootFlow  x2")
        b.Fire(b, "OnMouseWheel", -1)
        self.assertEqual(tip.link, "item:2")
        self.assertEqual(b.icon.icon, 134400)
        self.assertEqual(plain(b.name), "Saved")
        self.c.lua.execute("""
            ITEM_QUALITY_COLORS[3] = {r=0,g=.44,b=1}
            C_Item.GetItemInfo = function(id)
                if id == 2 then return "Ring",nil,3,nil,nil,nil,nil,nil,nil,12345 end
            end
        """)
        self.api.emit("GET_ITEM_INFO_RECEIVED", 2, True)
        self.assertEqual(b.icon.icon, 12345)
        self.assertEqual(plain(b.name), "Ring")
        self.assertEqual(b.name.color[2], .44)
        click(s.tabs.Earnings)
        self.assertFalse(tip.visible)
        self.assertFalse(b.icon.shown)

    def test_reload_preserves_suffixes_outside_v1_snapshot(self):
        self.enter()
        click(self.p.play)
        for i in (1, 2):
            self.api.emit("CHAT_MSG_LOOT", f"You receive loot: |Hitem:8170::::::-{i}:123|h[Gear]|h.", *([None]*9), i)
        self.api.advance(10)
        self.api.emit("PLAYER_LOGOUT")
        saved = plain_data(self.g.LootFlowSessionDB)
        links = plain_data(self.g.LootFlowItemLinksDB)
        self.assertNotIn("link", saved["batches"][1])
        self.login(saved=saved)
        self.g.LootFlowItemLinksDB = self.c.lua.table_from(links)
        self.enter()
        confirm(self.p, self.p.stop)
        s = self.open()
        click(s.tabs.Loot)
        self.assertEqual(len(s.value.loot), 2)
        self.assertEqual(s.lines[1].link, "item:8170::::::-1:123")
        self.assertEqual(s.lines[2].link, "item:8170::::::-2:123")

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
        confirm(self.p, self.p.stop)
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
        self.assertEqual(plain(s.lines[6].price), "55s 00c")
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
