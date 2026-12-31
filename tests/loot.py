import unittest

from integration import ClientFixture
from panel import click, confirm, plain
from recovery import plain_data


class Loot(ClientFixture, unittest.TestCase):
    def test_graphite_search_sort_and_change_labels(self):
        r = self.finish(2)
        s = self.open()
        self.assertEqual(plain(s.detail.change),"Vendor price")
        self.assertEqual(s.dashboard.farmsButton.symbol.symbol,"pin")
        self.assertEqual(s.dashboard.lootButton.symbol.symbol,"bag")
        self.assertEqual(s.lens.symbol,"search")
        idle = s.searchBorder.color[2]
        s.search.Fire(s.search,"OnEditFocusGained")
        self.assertEqual(s.searchBorder.color[2],self.c.addon.Graphite.mint[2])
        s.search.Fire(s.search,"OnEditFocusLost")
        self.assertEqual(s.searchBorder.color[2],idle)
        for key in ("quantity","unit","total"):
            b = s.headers[key]
            click(b)
            self.assertTrue(b.arrow.shown)
            self.assertEqual(b.arrow.x,b.caption.w+3)
        for i in (1,2):
            r.drops[i].source = "tsmMin"
        self.c.lua.execute("local c=...; function c:Prices(id,rule) return rule,{} end", self.ctrl)
        click(s.tabs.Market)
        self.assertEqual(plain(s.detail.change),"Missing quote")
        self.c.lua.execute("local c=...; function c:Prices(id,rule) return rule,{tsmMin=2500} end", self.ctrl)
        click(s.estimate)
        self.assertEqual(plain(s.detail.change),"Unchanged")

    def test_idle_editor_late_metadata_and_shared_filters(self):
        self.enter()
        self.finish(2)
        history = plain_data(self.g.LootFlowHistoryDB)
        self.login(history=history, price=None)
        s = self.open()
        click(s.detail.edit)
        self.assertIsNone(self.ctrl.editor.quality)
        self.g.price = 2500
        self.api.emit("GET_ITEM_INFO_RECEIVED",8170,True)
        self.assertEqual(self.ctrl.editor.quality,1)
        self.assertEqual(self.ctrl.editor.title.text, "Rugged Leather")
        self.ctrl.editor.frame.Hide(self.ctrl.editor.frame)
        d = self.ctrl.dashboard
        d.filters.farm = "Maraudon"
        d.Refresh(d)
        self.assertTrue(s.empty.shown)
        click(d.reset)
        self.assertEqual(s.selected.quantity,3)
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB),history)

    def open(self):
        self.g.SlashCmdList.LOOTFLOW("loot")
        return self.ctrl.dashboard.loot

    def finish(self, qty):
        click(self.p.play)
        self.loot(1, "x" + str(qty))
        self.loot(2)
        self.api.advance(60)
        confirm(self.p, self.p.stop)
        rows = self.g.LootFlowHistoryDB.sessions
        return rows[len(rows)]

    def test_group_by_source_and_reprice_without_mutation(self):
        self.enter()
        first = self.finish(2)
        first.drops[1].source = "tsmMin"
        first.drops[1].price = 5000
        self.api.advance(90)
        second = self.finish(3)
        second.drops[2].source = "personal"
        second.drops[2].price = 12300
        before = plain_data(self.g.LootFlowHistoryDB)
        s = self.open()
        self.assertEqual(len(s.list), 2)
        self.assertEqual(s.report.quantity, 7)
        self.assertEqual(s.report.Personal, 12300)
        self.assertEqual(s.report.Vendor, 10000)
        self.assertEqual(s.report.Market, 10000)
        self.assertEqual(s.selected.unit, 20000/6)
        self.assertEqual(len(s.selected.recent), 2)
        self.assertEqual(s.selected.recent[2].quantity, 3)
        self.assertIn("TSM Min", s.selected.source)
        click(s.tabs.Market)
        self.assertEqual(s.selected.quantity, 2)
        click(s.estimate)
        self.assertEqual(s.selected.total, 10000)
        self.assertTrue(s.report.partial)
        self.c.lua.execute("""
            local c = ...
            function c:Prices(id,rule) return rule,{vendor=2500,tsmMin=6500} end
        """, self.ctrl)
        click(s.estimate)
        self.assertEqual(s.selected.total, 13000)
        self.assertIn("+30s",plain(s.detail.change))
        click(s.tabs.Vendor)
        self.assertEqual(s.selected.quantity, 4)
        click(s.tabs.Personal)
        self.assertEqual(plain(s.detail.changeLabel),"Personal value")
        self.assertIn("Excluded",plain(s.detail.change))
        self.assertEqual(s.selected.total, 12300)
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB),before)

    def test_search_sort_hover_scroll_and_clear(self):
        self.assertTrue(self.open().empty.shown)
        r = self.finish(2)
        for i in range(3,14):
            r.drops[i] = self.c.lua.table(item=i,name="Sample "+str(i),quantity=i,source="vendor",price=1)
        s = self.open()
        click(s.headers.quantity)
        self.assertEqual(s.selected.quantity, 13)
        b = s.rows[1]
        b.Fire(b,"OnEnter")
        self.assertEqual(self.g.GameTooltip.link,"item:13")
        b.Fire(b,"OnMouseWheel",-1)
        self.assertEqual(self.g.GameTooltip.link,"item:12")
        click(b)
        self.assertEqual(s.selected.id,12)
        for query in ("RUGGED", "8170"):
            s.search.SetText(s.search,query)
            s.search.Fire(s.search,"OnTextChanged")
            self.assertEqual(len(s.list),1)
            self.assertEqual(s.selected.id,8170)
        s.search.SetText(s.search,"[")
        s.search.Fire(s.search,"OnTextChanged")
        self.assertTrue(s.empty.shown)
        self.assertFalse(self.g.GameTooltip.visible)
        click(s.reset)
        self.assertEqual(len(s.list),12)
        click(s.headers.unit)
        self.assertEqual(s.selected.id,8170)

    def test_recent_session_link_and_pricing(self):
        self.enter()
        self.finish(2)
        self.api.advance(180)
        self.finish(3)
        s = self.open()
        before = plain_data(self.g.LootFlowHistoryDB)
        click(s.detail.edit)
        self.assertEqual(self.ctrl.editor.item,8170)
        click(self.ctrl.editor.offers.tsmMin)
        self.assertTrue(self.ctrl.editor.inherit.enabled)
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB),before)
        self.ctrl.editor.frame.Hide(self.ctrl.editor.frame)
        click(s.detail.recent[2])
        self.assertTrue(self.ctrl.dashboard.inSessions)
        self.assertEqual(self.ctrl.dashboard.sessions.record.id,1)
