import unittest

from integration import ClientFixture
from panel import click, confirm, plain
from recovery import plain_data


class Farms(ClientFixture, unittest.TestCase):
    def test_compare_picker_backdrop_covers_visible_choices(self):
        for i in range(10):
            self.enter("Farm " + str(i))
            click(self.p.play)
            self.finish()
            if i + 1 not in (2, 7, 10):
                continue
            s = self.open()
            click(s.tabs.Compare)
            for side in (1, 2):
                click(s.pair[side].choose)
                menu = s.dropdown.choices[1].parent
                height = 6 + 30 * min(i + 1, 8)
                self.assertEqual((menu.w, menu.h), (315, height))
                textures = [t for t in menu.children.values() if t.kind == "texture" and t.shown]
                sizes = {(t.layer, t.w, t.h) for t in textures}
                self.assertIn(("BACKGROUND", menu.w, height), sizes)
                self.assertIn(("BORDER", menu.w - 2, height - 2), sizes)
                click(s.dropdown)
                self.assertFalse(s.dropdown.shown)
            self.ctrl.dashboard.frame.Hide(self.ctrl.dashboard.frame)

    def test_sort_scroll_and_compare_picker(self):
        for i in range(10):
            self.enter("Farm "+str(i))
            click(self.p.play)
            self.finish(10+i, 100+i)
        s = self.open()
        click(s.headers.seconds)
        self.assertEqual(s.list[1].seconds, 19)
        click(s.headers.seconds)
        self.assertEqual(s.list[1].seconds, 10)
        s.rank.Fire(s.rank,"OnMouseWheel",-1)
        self.assertEqual(s.rows[1].index, 2)
        click(s.tabs.Compare)
        f = s.pair[1]
        click(f.choose)
        self.assertTrue(s.dropdown.shown)
        choice = s.dropdown.choices[3]
        choice.Fire(choice,"OnMouseWheel",-1)
        click(choice)
        self.assertFalse(s.dropdown.shown)
        self.assertEqual(s.first, 4)
        self.assertEqual(f.rate.color[2], 0.97)
        self.assertEqual(s.pair[2].rate.color[2], self.c.addon.Graphite.mint[2])
        click(f.choose)
        click(s.dropdown.choices[1])
        self.assertNotEqual(s.first,s.second)

    def test_remove_unused_only_and_preserve_ids(self):
        self.enter()
        s = self.open()
        click(s.tabs["Manage farms"])
        m = s.manage
        self.create(m,"Unused")
        self.create(m,"Route")
        click(m.rows[2].delete)
        click(m.keep)
        self.assertEqual(m.rows[2].id,1)
        click(m.rows[3].use)
        click(self.p.play)
        click(m.rows[3].delete)
        self.assertFalse(m.confirm.shown)
        self.finish()
        self.assertFalse(m.rows[3].delete.shown)
        click(m.rows[2].delete)
        click(m.remove)
        self.assertEqual(m.rows[2].id,2)
        self.assertFalse(m.rows[3].shown)
        self.login(history=plain_data(self.g.LootFlowHistoryDB))
        self.assertIn("Route",self.open().list[1].name)

    def open(self):
        self.g.SlashCmdList.LOOTFLOW("farms")
        return self.ctrl.dashboard.farms

    def finish(self, seconds=100, coins=500):
        self.ctrl.session.Record(self.ctrl.session, "money", "coins", coins)
        self.api.advance(seconds)
        confirm(self.p, self.p.stop)

    def create(self, m, name="Skinning"):
        click(m.new)
        m.input.SetText(m.input, name)
        click(m.save)

    def test_rank_compare_and_filter(self):
        click(self.p.play)
        self.finish(600, 500)
        self.enter()
        for i in [1, 2]:
            click(self.p.play)
            self.loot(i)
            self.finish(i*100)
        self.g.price = 3500
        self.c.lua.execute("local c=...; c.options.items={}", self.ctrl)
        before = plain_data(self.g.LootFlowHistoryDB)
        s = self.open()
        self.assertEqual(len(s.list), 2)
        g = s.list[1]
        self.assertEqual(g.name, "Sunken Temple")
        self.assertEqual(g.rate, 72000)
        self.assertEqual(g.today, 96000)
        self.assertEqual(g.runs, 2)
        self.assertEqual(g.delta, 2000)
        click(s.rows[2])
        click(s.detail.compare)
        self.assertEqual(plain(s.pair[1].name), "Swamp of Sorrows")
        self.assertFalse(s.pair[1]["values"][5].shown)
        click(s.pair[1].next)
        self.assertEqual(plain(s.pair[1].name), "Sunken Temple")
        click(s.kinds.Outdoor)
        self.assertTrue(s.compareEmpty.shown)
        click(s.tabs.Rankings)
        self.assertEqual(len(s.list), 1)
        self.assertEqual(s.list[1].kind, "Outdoor")
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB), before)

    def test_defaults_rename_and_history(self):
        self.enter()
        s = self.open()
        self.assertTrue(s.empty.shown)
        click(s.tabs["Manage farms"])
        m = s.manage
        self.create(m)
        click(m.rows[2].use)
        self.assertIn("Skinning", plain(m.next))
        self.assertEqual(len(s.list), 0)
        click(self.p.play)
        self.assertEqual(self.ctrl.session.profile, 1)
        click(m.rows[1].use)
        self.assertEqual(self.ctrl.session.profile, 1)
        self.finish()
        click(self.p.play)
        self.assertEqual(self.ctrl.session.profile, 0)
        click(self.p.profile)
        self.assertEqual(self.ctrl.session.profile, 1)
        click(self.p.profile)
        self.finish()
        self.assertEqual(len(s.list), 2)
        d = self.ctrl.dashboard
        d.filters.farm = "Skinning · Sunken Temple"
        click(m.rows[2].rename)
        m.input.SetText(m.input, "Dragonkin")
        click(m.save)
        self.assertEqual(d.filters.farm, "Dragonkin · Sunken Temple")
        click(d.sessionsButton)
        self.assertEqual(len(d.sessions.rows), 1)
        self.assertIn("Dragonkin", plain(d.sessions.name))
        history = plain_data(self.g.LootFlowHistoryDB)
        self.assertEqual(history["sessions"][1]["farm"], "Sunken Temple")
        self.login(history=history)
        self.assertEqual(len(self.open().list), 2)

    def test_invalid_profiles_and_recovery(self):
        self.enter()
        s = self.open()
        click(s.tabs["Manage farms"])
        m = s.manage
        self.create(m)
        for text in (" skinning ", "Bad|r", " ", "Sunken Temple", "X"*41):
            self.create(m, text)
            self.assertTrue(m.editor.shown)
            click(m.cancel)
        self.assertEqual(len(self.g.LootFlowHistoryDB.profiles), 1)
        click(m.rows[2].use)
        self.g.dungeon = None
        self.api.emit("ZONE_CHANGED_NEW_AREA")
        click(self.p.play)
        self.enter()
        self.assertEqual(self.ctrl.session.profile, 1)
        click(m.rows[1].use)
        self.api.emit("PLAYER_LOGOUT")
        links = plain_data(self.g.LootFlowItemLinksDB)
        self.login(history=plain_data(self.g.LootFlowHistoryDB), saved=plain_data(self.g.LootFlowSessionDB))
        self.g.LootFlowItemLinksDB = self.c.lua.table_from(links)
        self.enter()
        self.assertEqual(self.ctrl.session.profile, 1)
        self.finish()
        self.assertIn("Skinning", self.open().list[1].name)

    def test_missing_market_prices_and_personal_value(self):
        click(self.p.play)
        self.finish()
        r = self.g.LootFlowHistoryDB.sessions[1]
        r.market = 5000
        r.drops[1] = self.c.lua.table(item=12, price=5000, source="tsmMin", quantity=1)
        r.drops[2] = self.c.lua.table(item=13, price=11000, source="personal", quantity=1)
        s = self.open()
        self.assertTrue(s.list[1].partial)
        self.assertEqual(s.list[1].profit, 5500)
        self.assertEqual(s.list[1].delta, 0)
        self.assertEqual(len(s.list[1].changes), 1)
