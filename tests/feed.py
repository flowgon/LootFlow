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
        self.assertEqual((r.name.flags, r.count.flags, r.money.flags), ("OUTLINE",)*3)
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

    def test_feed_coin_row_refreshes_across_items_without_recounting(self):
        self.enter("Maraudon")
        click(self.p.play)
        feed, session = self.ctrl.feed, self.ctrl.session
        rows = feed.frame.pool

        def money(text, line):
            self.api.emit("CHAT_MSG_MONEY", "You loot " + text, *([None] * 9), line)

        money("13 Silver, 36 Copper", 101)
        self.tick(2)
        money("19 Silver, 99 Copper", 102)
        self.loot(103)
        self.tick(3)
        money("28 Silver, 91 Copper", 104)
        self.assertEqual(len(feed.stream.rows), 2)
        self.assertEqual((rows[1].name.text, plain(rows[1].money)), ("Coins", "62s 26c"))
        self.assertEqual((rows[1].alpha, rows[2].name.text), (1, "Rugged Leather"))
        self.tick(4.9)
        self.assertEqual(rows[1].alpha, 1)
        self.assertFalse(rows[2].shown)
        money("28 Silver, 91 Copper", 104)
        self.assertEqual((session.total.coins, session.current.coins), (6226, 6226))
        self.tick(.3)
        self.assertAlmostEqual(rows[1].alpha, .5)
        money("1 Copper", 105)
        self.assertEqual((rows[1].alpha, plain(rows[1].money)), (1, "62s 27c"))
        self.tick(5.5)
        self.assertFalse(feed.frame.shown)
        money("2 Silver", 106)
        self.assertEqual(plain(rows[1].money), "2s 00c")

    def test_feed_coin_expiry_before_tick_and_unchanged_item_window(self):
        self.login(layout={"version": 1, "feed": {"style": "Slim", "duration": 2}})
        feed = self.ctrl.feed
        self.api.emit("CHAT_MSG_MONEY", "You loot 1 Silver")
        self.api.advance(2.5)
        self.api.emit("CHAT_MSG_MONEY", "You loot 3 Silver")
        self.assertEqual(plain(feed.frame.pool[1].money), "3s 00c")
        self.loot(1)
        self.tick(1)
        self.loot(2)
        self.api.emit("CHAT_MSG_MONEY", "You loot 4 Silver")
        self.assertEqual(len(feed.stream.rows), 3)
        self.assertEqual(plain(feed.frame.pool[1].money), "7s 00c")
        self.assertIsNone(self.ctrl.session)

    def test_feed_fade_in_merge_and_staggered_sample(self):
        f = self.ctrl.feed.frame
        self.loot(1)
        self.assertEqual(f.pool[1].alpha, 0)
        self.tick(.075)
        self.assertAlmostEqual(f.pool[1].alpha, .75, places=5)
        self.tick(.075)
        self.loot(2)
        self.assertAlmostEqual(f.pool[1].alpha, 1)
        self.tick(6)
        click(self.settings().test)
        self.assertEqual(f.pool[5].alpha, 0)
        self.tick(.075)
        self.assertAlmostEqual(f.pool[5].alpha, .75, places=5)
        self.assertEqual(f.pool[4].alpha, 0)
        self.tick(.175)
        self.assertAlmostEqual(f.pool[4].alpha, .75, places=5)
        self.tick(7)
        self.assertFalse(f.shown)
        self.assertIsNone(f.scripts.OnUpdate)

    def test_feed_retired_icons_display_as_ledger_without_rewriting(self):
        prefs = {"style": "Icons", "rows": 3, "duration": 8}
        self.login(layout={"version": 1, "feed": prefs})
        self.loot(1)
        row = self.ctrl.feed.frame.pool[1]
        self.assertTrue(row.name.shown and row.icon.shown)
        self.assertEqual(plain_data(self.g.LootFlowLayoutDB.feed), prefs)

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
        self.assertIsNone(v.styles.Icons)
        for style in ["Slim", "Ledger"]:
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

    def test_feed_background_slider_changes_only_row_fill_and_preserves_receipts(self):
        self.c.lua.execute("mx=0; function GetCursorPosition() return mx,0 end")
        v = self.settings()
        self.assertEqual(v.percent.text, "100%")
        self.assertIsNone(self.g.LootFlowLayoutDB.feed)
        click(v.views.Burst)
        self.loot(1)
        self.tick(.075)
        row = self.ctrl.feed.frame.pool[1]
        self.assertEqual(row.fill.alpha, 1)
        slide = v.opacity
        self.g.mx = slide.x-20
        slide.Fire(slide,"OnMouseDown","LeftButton")
        self.assertEqual((row.fill.alpha, v.percent.text), (0, "0%"))
        self.assertTrue(row.name.shown and row.icon.shown and row.money.shown)
        self.assertAlmostEqual(row.alpha, .75, places=5)
        self.assertTrue(v.views.Burst.underline.shown)
        for fraction in (1.2, .5):
            self.g.mx = slide.x+slide.w*fraction
            slide.Fire(slide,"OnUpdate",.01)
            self.assertEqual(row.fill.alpha, min(1,fraction))
        slide.Fire(slide,"OnMouseUp","LeftButton")
        self.assertIsNone(slide.scripts.OnUpdate)
        self.assertEqual(self.g.LootFlowLayoutDB.feed.opacity, 50)
        self.tick(5.125)
        self.assertAlmostEqual(row.alpha, .5)
        self.login(layout=plain_data(self.g.LootFlowLayoutDB))
        v = self.settings()
        self.assertEqual(v.percent.text, "50%")
        click(v.styles.Slim)
        click(v.unlock)
        t = self.p.tools
        self.assertEqual(t.opacity.text, "50%")
        click(t.opacityLess)
        self.assertEqual(t.frames.feed.pool[1].fill.alpha, .45)
        click(t.save)
        self.assertEqual(self.settings().percent.text, "45%")

    def test_feed_outline_changes_live_rows_and_burst_without_restarting_fades(self):
        self.login(layout={"version": 1, "feed": {"opacity": 40}})
        v = self.settings()
        self.assertTrue(v.outlines.Thin.underline.shown)
        self.assertIsNone(self.g.LootFlowLayoutDB.feed.outline)
        click(v.views.Burst)
        self.loot(1, "x3")
        self.tick(.075)
        row = self.ctrl.feed.frame.pool[1]
        self.assertEqual(row.name.flags, "OUTLINE")
        for choice, flags in [("Off", ""), ("Thin", "OUTLINE"), ("Thick", "THICKOUTLINE")]:
            click(v.outlines[choice])
            self.assertTrue(v.outlines[choice].underline.shown and v.views.Burst.underline.shown)
            for r in (row, v.preview.sample.pool[4]):
                self.assertEqual((r.name.flags, r.count.flags, r.money.flags), (flags,)*3)
                self.assertEqual(r.fill.alpha, .4)
            self.assertEqual(v.preview.sample.pool[2].money.flags, flags)
            self.assertEqual(self.p.fields.rate.flags, "")
            self.assertEqual(v.test.caption.flags, "")
            self.assertAlmostEqual(row.alpha, .75, places=5)
        self.tick(5.125)
        self.assertAlmostEqual(row.alpha, .5)

    def test_feed_explicit_off_survives_reload_and_layout_reset(self):
        v = self.settings()
        click(v.outlines.Off)
        self.login(layout=plain_data(self.g.LootFlowLayoutDB))
        v = self.settings()
        self.assertTrue(v.outlines.Off.underline.shown)
        click(v.unlock)
        click(self.p.tools.reset)
        click(self.p.tools.save)
        self.loot(1, "x3")
        row = self.ctrl.feed.frame.pool[1]
        self.assertEqual((row.name.flags, row.count.flags, row.money.flags), ("",)*3)
        self.assertEqual(self.g.LootFlowLayoutDB.feed.outline, "Off")

    def test_feed_outline_follows_font_style_and_edit_previews(self):
        v = self.settings()
        click(v.outlines.Thick)
        click(v.styles.Slim)
        self.assertEqual(v.preview.sample.pool[1].name.flags, "THICKOUTLINE")
        click(v.test)
        row = self.ctrl.feed.frame.pool[1]
        self.assertFalse(row.icon.shown)
        self.assertEqual(row.name.flags, "THICKOUTLINE")
        self.c.addon.Graphite.selectFont("game")
        self.assertEqual((row.name.fontPath, row.money.fontPath), ("test", "test"))
        self.assertEqual((row.name.flags, row.money.flags), ("THICKOUTLINE", "THICKOUTLINE"))
        self.login(layout=plain_data(self.g.LootFlowLayoutDB), before_login="failCustomFonts = true")
        v = self.settings()
        self.assertTrue(v.outlines.Thick.underline.shown)
        click(v.unlock)
        feed = self.ctrl.feed
        row = feed.frame.pool[1]
        self.assertEqual((row.name.fontPath, row.name.flags), ("test", "THICKOUTLINE"))
        click(self.p.tools.save)
        feed.NativeEnter(feed)
        self.assertEqual(row.name.flags, "THICKOUTLINE")
        click(feed.handle.cancel)
        self.loot(2, "x3")
        self.assertEqual(row.count.flags, "THICKOUTLINE")

    def test_feed_capacity_filters_and_bounded_pool(self):
        self.login(layout={"version": 1, "feed": {"rows": 2, "duration": 2, "coins": False,
                                                  "style": "Slim", "up": False, "value": False}})
        f = self.ctrl.feed.frame
        self.api.emit("CHAT_MSG_MONEY", "You loot 30 Silver")
        self.assertFalse(f.shown)
        for line in range(90):
            self.loot(line)
            self.tick(.8)
        self.assertEqual(len(f.pool), 2)
        self.assertEqual(len(self.ctrl.feed.stream.rows), 2)
        self.assertEqual(len(self.ctrl.feed.stream.recent), 64)
        self.assertFalse(f.pool[1].icon.shown or f.pool[1].money.shown)
        self.assertTrue(f.pool[1].name.shown)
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
        self.assertTrue(t.mode=="feed" and t.editor.shown and f.shown)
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

    def test_unified_unlock_all_targets_hidden_tracker_and_disabled_feed(self):
        self.login(layout={"version": 1, "mode": "bar", "hidden": True, "feed": {"enabled": False}})
        p, db = self.p, self.g.LootFlowLayoutDB
        before = plain_data(db)
        for root in (p.full, p.compact.frame, p.bar.frame, p.companion):
            self.assertEqual(root.strata, "LOW")
        self.assertEqual(self.ctrl.feed.frame.strata, "HIGH")
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = p.tools
        self.assertFalse(t.editor.shown)
        self.assertEqual(t.box.strata, "FULLSCREEN_DIALOG")
        for name in ("panel", "compact", "bar", "feed"):
            self.assertTrue(t.frames[name].shown and t.covers[name].shown)
            click(t.covers[name])
            self.assertTrue(t.editor.shown)
            self.assertEqual((t.mode, t.frames[name].strata), (name, "FULLSCREEN"))
            click(t.close)
            self.assertFalse(t.editor.shown)
        click(t.panel)
        click(t.rowsMore)
        click(t.pairB)
        click(t.bar)
        click(t.pairA)
        click(t.pairB)
        click(t.feed)
        click(t.pairB)
        click(t.secondsMore)
        click(t.down)
        click(t.test)
        self.tick(8)
        self.assertTrue(t.frames.feed.shown)
        self.assertIsNone(t.frames.feed.scripts.OnUpdate)
        self.api.emit("UI_SCALE_CHANGED")
        self.assertEqual(plain_data(db), before)
        click(t.compact)
        click(t.undo)
        self.assertTrue(t.mode=="feed" and t.up.underline.shown)
        click(t.save)
        self.assertEqual((db.mode, db.lootRows, db.collapsed), ("bar", 8, True))
        self.assertTrue(db.segments.hidden.entries)
        self.assertEqual((db.feed.style, db.feed.duration), ("Slim", 6))
        self.assertFalse(db.feed.enabled or p.frame.shown or t.frames.feed.shown)
        self.assertEqual(t.frames.feed.strata, "HIGH")
        self.assertIsNone(self.ctrl.session)
        self.g.SlashCmdList.LOOTFLOW("unlock")
        click(t.feed)
        click(t.pairA)
        t.box.Hide(t.box)
        self.assertEqual(db.feed.style, "Slim")
        self.assertFalse(t.editor.shown or t.frames.feed.shown or p.frame.shown)

    def test_unlock_focus_hover_switch_drag_and_cleanup(self):
        self.login(layout={"version": 1, "feed": {"opacity": 32}})
        self.c.lua.execute("function GetCursorPosition() return 20,20 end")
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        f, c = t.frames.feed, t.covers.feed
        def animate(dt=.15):
            t.box.Fire(t.box,"OnUpdate",dt)
        self.assertFalse(t.covers.panel.emphasis.shown)
        click(t.panel)
        self.assertTrue(t.covers.panel.emphasis.shown)
        animate(.075)
        self.assertAlmostEqual(f.alpha,.65)
        animate(.075)
        self.assertAlmostEqual(f.alpha,.3)
        self.assertEqual(c.alpha,.5)
        self.assertIsNone(t.box.scripts.OnUpdate)
        c.tag.Fire(c.tag,"OnEnter")
        animate()
        self.assertEqual(f.alpha,.75)
        c.tag.Fire(c.tag,"OnLeave")
        animate(.05)
        click(c)
        animate()
        self.assertEqual((f.alpha, f.pool[1].fill.alpha), (1,.32))
        self.assertTrue(c.emphasis.shown and not t.covers.panel.emphasis.shown)
        for h in (c, c.grip):
            h.Fire(h,"OnDragStart")
            animate()
            self.assertTrue(c.emphasis.shown)
            self.assertAlmostEqual(t.frames.compact.alpha,.3)
            h.Fire(h,"OnDragStop")
            self.assertTrue(t.editor.shown)
        click(t.close)
        animate()
        self.assertEqual((t.frames.panel.alpha,t.covers.panel.alpha), (1,1))
        self.assertFalse(c.emphasis.shown)
        click(t.bar)
        animate(.08)
        click(t.cancel)
        self.assertEqual(f.alpha,1)
        self.assertIsNone(t.box.scripts.OnUpdate)
        self.loot(1)
        self.assertEqual(f.pool[1].fill.alpha,.32)

    def test_unlock_editor_prefers_clear_side_then_avoids_toolbar(self):
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        def center(frame,x,y):
            frame.center = x/(frame.scale or 1)
            frame.centerY = (1080-y)/(frame.scale or 1)
        center(t.frames.feed,900,540)
        center(t.frames.panel,1220,540)
        center(t.frames.compact,1240,520)
        center(t.frames.bar,960,50)
        center(t.box,960,1040)
        click(t.feed)
        e = t.editor
        self.assertLess(e.x+e.w,900-158)
        center(t.box,450,540)
        t.box.Fire(t.box,"OnDragStop")
        self.assertTrue(e.y+e.h<450 or e.y>630)
        center(t.frames.feed,160,91)
        self.api.emit("DISPLAY_SIZE_CHANGED")
        self.assertTrue(6<=e.x<=1920-e.w-6 and 6<=e.y<=1080-e.h-6)
        self.assertTrue(e.x>=318 or e.y>=181)

    def test_feed_native_controls_clear_rows_and_cancel_unlock(self):
        for y in [300, -300]:
            self.login(layout={"version": 1, "feed": {"y": y, "scale": 120}})
            self.g.SlashCmdList.LOOTFLOW("unlock")
            t, feed = self.p.tools, self.ctrl.feed
            click(t.feed)
            click(t.widthMore)
            feed.NativeEnter(feed)
            self.assertFalse(t.box.shown)
            self.assertEqual(feed.frame.w, 316)
            top = feed.handle.actions.y
            if y>0:
                self.assertGreater(top, 540-y*1.2+feed.frame.h*.6)
            else:
                self.assertLess(top+32, 540-y*1.2-feed.frame.h*.6)
            click(feed.handle.cancel)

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
        for bad in ["future", {"style": "future"}, {"rows": -3}, {"enabled": 1}, {"opacity": 101},
                    {"outline": "future"}, {"outline": True}]:
            self.login(layout={"version": 1, "feed": bad})
            self.loot(1)
            self.assertFalse(self.ctrl.feed.frame.shown)
            self.assertFalse(self.settings().checks.enabled.enabled)
            self.assertFalse(self.ctrl.dashboard.preferences.feedView.opacity.enabled)
            self.assertFalse(self.ctrl.dashboard.preferences.feedView.outlines.Thin.enabled)
            self.g.SlashCmdList.LOOTFLOW("unlock")
            self.assertFalse(self.p.tools.feed.enabled)
            click(self.p.tools.save)
            self.assertEqual(plain_data(self.g.LootFlowLayoutDB).get("feed"), bad)
