import unittest

from integration import ClientFixture
from panel import click, plain
from recovery import plain_data


class Feed(ClientFixture, unittest.TestCase):
    def settings(self):
        self.g.SlashCmdList.LOOTFLOW("settings")
        s = self.ctrl.dashboard.preferences
        click(s.tabs.Appearance)
        click(s.feedTab)
        return s.feedView

    def tick(self, dt):
        self.api.advance(dt)
        f = self.ctrl.feed.frame
        f.Fire(f, "OnUpdate", dt)

    def test_feed_defaults_personal_only_merges_fades_and_never_opens_session(self):
        f = self.ctrl.feed.frame
        self.assertFalse(f.shown or f.mouse)
        self.api.emit("CHAT_MSG_LOOT", "Friend receives loot: item.")
        self.assertFalse(f.shown)
        self.loot(1, "x3")
        self.loot(1, "x3")
        self.loot(2)
        r = f.pool[1]
        self.assertEqual((r.name.text, r.count.text, plain(r.money)), ("Rugged Leather", "×4", "1g 00s"))
        self.assertTrue(f.shown and not r.mouse)
        self.tick(1)
        self.api.emit("CHAT_MSG_MONEY", "You loot 42 Silver")
        self.assertEqual(plain(f.pool[1].money), "42s 00c")
        self.tick(4.2)
        self.assertAlmostEqual(f.pool[2].alpha, .5)
        self.tick(.3)
        self.assertTrue(f.shown and not f.pool[2].shown)
        self.tick(1)
        self.assertFalse(f.shown)
        self.assertIsNone(f.scripts.OnUpdate)
        self.assertIsNone(self.ctrl.session)

    def test_feed_active_only_pause_stop_and_hidden_tracker(self):
        self.login(layout={"version": 1, "hidden": True, "feed": {"sessionsOnly": True}})
        f = self.ctrl.feed.frame
        self.loot(1)
        self.assertFalse(f.shown or self.p.frame.shown)
        click(self.p.play)
        self.loot(2, "x2")
        self.assertTrue(f.shown)
        self.assertEqual(self.ctrl.session.total.vendor, 5000)
        self.tick(6)
        click(self.p.play)
        self.loot(3)
        self.api.emit("CHAT_MSG_MONEY", "You loot 1 Gold")
        self.assertFalse(f.shown)
        self.g.LootFlowLayoutDB.feed.sessionsOnly = False
        self.loot(4)
        self.api.emit("CHAT_MSG_MONEY", "You loot 1 Gold")
        self.assertEqual(len(self.ctrl.feed.stream.rows), 2)
        self.assertEqual(self.ctrl.session.total.coins, 0)
        self.assertEqual(len(self.ctrl.session.batches), 1)
        self.ctrl.session.Stop(self.ctrl.session)
        self.tick(6)
        self.loot(5)
        self.assertTrue(f.shown)
        self.assertEqual(len(self.ctrl.session.batches), 1)

    def test_feed_deferred_item_and_protected_messages(self):
        self.login(price=None, restricted=True)
        f = self.ctrl.feed.frame
        self.api.emit("CHAT_MSG_LOOT", "opaque")
        self.assertFalse(f.shown)
        self.loot("opaque")
        self.assertEqual(f.pool[1].money.text, "…")
        self.tick(4)
        self.g.price = 2500
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8170, True)
        self.assertEqual(plain(f.pool[1].money), "25s 00c")
        self.tick(2)
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8170, True)
        self.assertFalse(f.shown)

    def test_feed_settings_preview_opt_out_and_reload(self):
        v = self.settings()
        f = self.ctrl.feed.frame
        click(v.checks.enabled)
        for style in ["Slim", "Icons", "Ledger"]:
            click(v.styles[style])
            click(v.views.Burst)
            click(v.views.Idle)
            click(v.views.Still)
        self.loot(1)
        self.assertFalse(f.shown)
        self.assertIsNone(self.ctrl.session)
        click(self.ctrl.dashboard.preferences.highlightsTab)
        self.assertFalse(v.frame.shown)
        self.login(layout=plain_data(self.g.LootFlowLayoutDB))
        self.loot(2)
        self.assertFalse(self.ctrl.feed.frame.shown)
        click(self.p.play)
        self.loot(3)
        self.assertEqual(len(self.ctrl.session.batches), 1)
        self.assertFalse(self.ctrl.feed.frame.shown)

    def test_feed_capacity_filters_and_bounded_pool(self):
        self.login(layout={"version": 1, "feed": {"rows": 2, "duration": 2, "coins": False,
                                                  "style": "Icons", "up": False, "value": False}})
        f = self.ctrl.feed.frame
        self.api.emit("CHAT_MSG_MONEY", "You loot 30 Silver")
        self.assertFalse(f.shown)
        for line in range(90):
            self.loot(line)
            self.tick(.8)
        self.assertEqual(len(f.pool), 2)
        self.assertEqual(len(self.ctrl.feed.stream.rows), 2)
        self.assertEqual(len(self.ctrl.feed.stream.recent), 64)
        self.assertFalse(f.pool[1].name.shown or f.pool[1].money.shown)
        self.assertEqual(f.pool[1].y, 0)
        self.tick(2)
        self.assertFalse(f.shown)

    def test_feed_sample_yields_to_real_drops_and_expires_when_disabled(self):
        v = self.settings()
        f = self.ctrl.feed.frame
        click(v.checks.enabled)
        click(v.test)
        self.assertTrue(f.shown)
        self.assertFalse(self.ctrl.dashboard.frame.shown)
        self.assertIsNone(self.ctrl.session)
        self.tick(7)
        self.assertFalse(f.shown)
        click(self.settings().checks.enabled)
        click(self.settings().test)
        self.loot(3)
        self.assertEqual(f.pool[1].name.text, "Rugged Leather")
        self.assertFalse(f.pool[2].shown)
        self.ctrl.feed.Test(self.ctrl.feed)
        self.assertEqual(f.pool[1].name.text, "Rugged Leather")

    def test_feed_unlock_undo_cancel_save_and_reset(self):
        self.login(layout={"version": 1, "hidden": True, "feed": {"duration": 7}})
        f = self.ctrl.feed.frame
        click(self.settings().unlock)
        t = self.p.tools
        self.assertTrue(t.editingFeed and f.shown)
        click(t.widthMore)
        self.assertEqual(f.w, 326)
        click(t.undo)
        self.assertEqual(f.w, 316)
        click(t.opacityLess)
        click(t.cancel)
        self.assertFalse(f.shown or self.p.frame.shown)
        self.assertIsNone(self.g.LootFlowLayoutDB.feed.opacity)
        self.g.SlashCmdList.LOOTFLOW("unlock")
        click(t.feed)
        click(t.widthMore)
        click(t.scaleMore)
        click(t.Up)
        click(t.save)
        db = self.g.LootFlowLayoutDB
        self.assertEqual((db.feed.width, db.feed.scale, db.feed.duration), (326, 105, 7))
        self.assertTrue(db.hidden and not self.p.frame.shown)
        self.loot(1)
        self.assertTrue(f.shown)
        self.g.SlashCmdList.LOOTFLOW("unlock")
        click(t.feed)
        click(t.reset)
        click(t.save)
        self.assertIsNone(db.feed.width)
        self.assertEqual(db.feed.duration, 7)

    def test_feed_native_mode_drag_cancel_and_commit(self):
        self.login(before_login="""
            callbacks = {}
            EventRegistry = { RegisterCallback=function(self,key,fn,owner)
                callbacks[key]=function() fn(owner) end
            end }
            cursor = 50
            function GetCursorPosition() return cursor,100 end
        """)
        cb,feed = self.g.callbacks,self.ctrl.feed
        for save in [False, True]:
            cb["EditMode.Enter"]()
            h = feed.handle
            self.assertTrue(h.shown and feed.frame.shown)
            self.g.cursor = 50
            h.Fire(h, "OnDragStart")
            self.g.cursor = 120
            h.Fire(h, "OnUpdate", .1)
            h.Fire(h, "OnDragStop")
            if save:
                cb["EditMode.SavedLayouts"]()
            cb["EditMode.Exit"]()
            self.assertFalse(h.shown or feed.frame.shown)
            if not save:
                self.assertIsNone(self.g.LootFlowLayoutDB.feed)
        self.assertEqual(self.g.LootFlowLayoutDB.feed.x, 70)
        cb["EditMode.Enter"]()
        click(h.save)
        self.assertFalse(h.shown)
        self.loot(1)
        self.assertEqual(feed.frame.x, 70)

    def test_feed_invalid_options_stay_intact(self):
        for bad in ["future", {"style": "future"}, {"rows": -3}, {"enabled": 1}]:
            self.login(layout={"version": 1, "feed": bad})
            self.loot(1)
            self.assertFalse(self.ctrl.feed.frame.shown)
            self.assertFalse(self.settings().checks.enabled.enabled)
            self.g.SlashCmdList.LOOTFLOW("unlock")
            self.assertFalse(self.p.tools.feed.enabled)
            click(self.p.tools.save)
            self.assertEqual(plain_data(self.g.LootFlowLayoutDB).get("feed"), bad)
