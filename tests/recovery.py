"""Round-trip synthetic SavedVariables through independent Lua runtimes."""
import copy
import unittest

from lupa.lua51 import lua_type
from integration import ClientFixture
from panel import click, confirm, plain


def plain_data(value):
    if lua_type(value) == "table":
        return {plain_data(k): plain_data(v) for k, v in value.items()}
    if not isinstance(value, (str, bool, int, float, type(None))):
        raise AssertionError("Unexpected value in saved data")
    return value


class Recovery(ClientFixture, unittest.TestCase):
    def test_browsing_does_not_change_checkpoint_or_entries(self):
        self.start()
        p = self.p
        confirm(p, p.nextRun)
        self.loot(13)
        self.api.advance(20)
        click(p.play)
        before = self.save()
        entries = plain_data(self.g.LootFlowEntriesDB)
        click(p.runsTab)
        click(p.runList.rows[2])
        self.assertEqual(p.rows[1].count,3)
        self.assertEqual(self.save(),before)
        self.assertEqual(plain_data(self.g.LootFlowEntriesDB), entries)
        s = self.restore(before,reload=True,entries=entries)
        p = self.p
        self.assertTrue(p.runTab.underline.shown)
        self.assertEqual((s.current.index,p.rows[1].count),(2,1))
        click(p.runsTab)
        click(p.runList.rows[2])
        self.assertEqual(p.detail.duration.text,"20:00")
        confirm(p, p.stop)
        click(p.runsTab)
        self.assertEqual(p.runList.best.text,"Fastest  Run 2 · 00:20")
        click(p.stop)
        self.assertFalse(p.runList.shown or p.runsTab.shown or p.detail.shown)

    def test_empty_third_run_restarts_only_its_clock(self):
        s = self.start()
        p = self.p
        confirm(p, p.nextRun)
        self.loot(3)
        self.enter(None)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.enter()
        self.api.advance(517)
        click(p.sessionTab)
        self.assertEqual((p.fields.run.text, p.fields.runTime.text), ("RUN 3", "08:37"))
        self.assertIn("Restart", p.nextRun.hint)
        before = (p.fields.time.text, p.fields.rate.text, p.fields.total.text, p.rows[1].count)
        entries = plain_data(self.g.LootFlowEntriesDB)
        confirm(p, p.nextRun)
        self.assertEqual((p.fields.run.text, p.fields.runTime.text), ("RUN 3", "00:00"))
        self.assertTrue(p.whole)
        self.assertEqual((p.fields.time.text, p.fields.rate.text, p.fields.total.text, p.rows[1].count), before)
        self.assertEqual(plain_data(self.g.LootFlowEntriesDB), entries)
        self.assertEqual(len(self.api.actions), 0)
        self.api.advance(4)
        s = self.restore(self.save(), reload=True, entries=entries)
        self.assertEqual((len(s.runs), s.current.index, s.current.clock.Elapsed(s.current.clock)), (3, 3, 4))
        self.assertEqual(s.total.clock.Elapsed(s.total.clock), 1721)

    def test_empty_run_paused_with_expenses_and_repeated_clicks(self):
        self.enter()
        click(self.p.play)
        s = self.ctrl.session
        s.SetExpense(s, "buff", 500, 1)
        self.api.advance(31)
        click(self.p.play)
        self.g.SlashCmdList.LOOTFLOW("compact")
        confirm(self.p, self.p.compact.nextRun)
        self.api.advance(10)
        self.assertEqual((s.state, s.current.clock.Elapsed(s.current.clock)), ("paused", 0))
        self.assertEqual((s.current.costs, s.total.costs), (500,500))
        self.g.SlashCmdList.LOOTFLOW("bar")
        confirm(self.p, self.p.bar.nextRun)
        click(self.p.bar.play)
        self.api.advance(3)
        self.assertEqual((len(s.runs), s.current.clock.Elapsed(s.current.clock)), (1, 3))
        self.assertEqual(s.total.clock.Elapsed(s.total.clock), 34)

    def test_any_kill_coin_or_item_advances_even_without_gold_value(self):
        self.enter()
        click(self.p.play)
        s = self.ctrl.session
        s.Record(s, "kill", "kills", 1)
        confirm(self.p, self.p.nextRun)
        self.assertEqual(s.current.index, 2)
        s.Record(s, "coin", "coins", 1)
        confirm(self.p, self.p.nextRun)
        self.assertEqual(s.current.index, 3)
        self.g.price = 0
        self.loot(1)
        confirm(self.p, self.p.nextRun)
        self.assertEqual(s.current.index, 4)
        self.login(price=None)
        self.enter()
        click(self.p.play)
        self.loot(2)
        self.assertTrue(self.ctrl.session.current.pending)
        confirm(self.p, self.p.nextRun)
        self.assertEqual(self.ctrl.session.current.index, 2)

    def test_manual_run_inside_preserves_totals_pause_and_entry_across_reload(self):
        s = self.start()
        p = self.p
        before = plain_data(self.g.LootFlowEntriesDB)
        click(p.sessionTab)
        confirm(p, p.nextRun)
        self.assertEqual((s.current.index, s.current.coins, s.current.kills), (2, 0, 0))
        self.assertEqual((p.fields.runTime.text, p.fields.time.text), ("00:00", "20:00"))
        self.assertFalse(p.whole or p.rows[1].shown)
        self.assertEqual((s.total.coins, s.total["items"][8170].quantity), (20000, 3))
        self.loot(3)
        self.api.advance(10)
        click(p.play)
        self.g.SlashCmdList.LOOTFLOW("compact")
        confirm(p, p.compact.nextRun)
        self.assertEqual(s.state, "paused")
        self.assertEqual(s.current.index, 3)
        self.assertEqual(plain_data(self.g.LootFlowEntriesDB), before)
        self.assertEqual(len(self.api.actions), 0)
        s = self.restore(self.save(), reload=True, entries=before)
        self.assertEqual((s.state, s.current.index, len(s.runs)), ("paused", 3, 3))
        self.assertEqual((s.runs[1]["items"][8170].quantity, s.runs[2]["items"][8170].quantity), (3, 1))
        self.assertEqual(s.runs[2].clock.Elapsed(s.runs[2].clock), 10)
        self.assertEqual(plain_data(self.g.LootFlowEntriesDB), before)
        self.enter(None)
        self.enter()
        self.assertEqual(s.current.index, 3)
        self.enter(None)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.enter()
        self.assertEqual(s.current.index, 4)

    def test_manual_outdoor_run_follows_entry_without_double_advancing(self):
        self.enter(None)
        self.assertFalse(self.p.nextRun.enabled)
        click(self.p.nextRun)
        self.assertIsNone(self.ctrl.session)
        click(self.p.play)
        self.g.SlashCmdList.LOOTFLOW("bar")
        b = self.p.bar
        confirm(self.p, b.nextRun)
        self.loot(1)
        self.api.advance(7)
        s = self.restore(self.save(), zone=None, reload=True, layout=plain_data(self.g.LootFlowLayoutDB))
        self.assertEqual(s.current.index, 1)
        self.assertEqual(s.current.clock.Elapsed(s.current.clock), 7)
        self.assertEqual(s.current["items"][8170].quantity, 1)
        self.enter()
        self.assertEqual(s.current.index, 1)
        self.enter(None)
        self.assertIsNone(s.current)
        confirm(self.p, self.p.bar.nextRun)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.enter()
        self.assertEqual((s.current.index, len(s.runs)), (2, 2))
        confirm(self.p, self.p.bar.stop)
        self.assertFalse(self.p.bar.nextRun.enabled)
        click(self.p.bar.nextRun)
        self.assertEqual((s.state, len(s.runs), len(self.api.actions)), ("stopped", 2, 0))

    def test_unlock_cancel_and_undo_preserve_session_and_saved_layout(self):
        self.start()
        p = self.p
        before = plain_data(self.g.LootFlowLayoutDB)
        click(p.settings)
        click(self.ctrl.editor.unlock)
        t = p.tools
        self.assertTrue(t.box.shown and t.cover.shown and not self.ctrl.editor.frame.shown)
        click(t.panel)
        click(t.widthMore)
        click(t.scaleMore)
        click(t.opacityLess)
        self.assertEqual(t.frames.panel.w, 330)
        self.assertAlmostEqual(t.frames.panel.scale, .88*1.05)
        self.assertAlmostEqual(t.preview.body.alpha, .95)
        self.assertIsNone(t.frames.panel.alpha)
        self.assertEqual(t.preview.rows[1].title.w, 151)
        self.assertEqual(p.frame.w, 320)
        self.assertFalse(p.frame.shown)
        click(t.undo)
        self.assertEqual(t.preview.body.alpha, 1)
        click(t.bar)
        click(t.widthMore)
        self.api.advance(10)
        self.loot(3)
        self.assertEqual(plain_data(self.g.LootFlowLayoutDB), before)
        click(t.cancel)
        self.assertFalse(t.box.shown or t.cover.shown)
        self.assertEqual(plain_data(self.g.LootFlowLayoutDB), before)
        self.assertEqual((p.frame.w, p.frame.scale, p.fields.time.text), (320, .88, "20:10"))
        self.assertEqual(p.rows[1].count, 4)
        click(p.layoutButton)
        click(self.p.layoutMenu.choices.bar)
        click(p.bar.editor.inline)
        self.assertFalse(self.g.LootFlowLayoutDB.segments.stacked)

    def test_unlock_toolbar_defaults_above_action_bars_and_clears_bar_sample(self):
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        box, bar = t.box, t.frames.bar
        self.assertEqual((box.anchor, box.x, box.y), ("TOP", 0, 14))
        for top in (5, 32):
            bar.center = 960/bar.scale
            bar.centerY = (1080-top)/bar.scale-bar.h/2
            self.api.emit("DISPLAY_SIZE_CHANGED")
            bottom = top+bar.h*bar.scale+(23 if top < 26 else 0)
            self.assertEqual(box.anchor, "TOP")
            self.assertAlmostEqual(box.y, bottom+12)
        click(t.save)
        self.assertIsNone(self.g.LootFlowLayoutDB.unlockToolbar)

    def test_unlock_toolbar_drag_survives_cancel_escape_save_and_reload(self):
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        for i,close in enumerate(("cancel", "escape", "save"), 1):
            click(t.panel)
            click(t.widthMore)
            t.box.Fire(t.box, "OnDragStart")
            t.box.center, t.box.centerY = 960-80*i, 540+100*i
            t.box.Fire(t.box, "OnDragStop")
            if close == "escape":
                t.box.Hide(t.box)
            else:
                click(t[close])
            data = plain_data(self.g.LootFlowLayoutDB)
            self.login(layout=data)
            self.assertEqual(self.p.frame.w, 330 if close == "save" else 320)
            self.g.SlashCmdList.LOOTFLOW("unlock")
            t = self.p.tools
            self.assertEqual(t.box.anchor, "CENTER")
            self.assertAlmostEqual(t.box.x, -80*i)
            self.assertAlmostEqual(t.box.y, -100*i)

    def test_unlock_toolbar_edges_survive_scale_and_row_changes(self):
        self.g.SlashCmdList.LOOTFLOW("unlock")
        box = self.p.tools.box
        box.center, box.centerY = 1920-box.w/2, box.h/2
        box.Fire(box, "OnDragStop")
        for width in (800, 480, 1920):
            self.g.UIParent.w = width
            self.api.emit("UI_SCALE_CHANGED")
            self.assertEqual(box.h, 85 if width < 926 else 48)
            self.assertAlmostEqual((box.x+box.w/2)*box.scale, width/2)
            self.assertAlmostEqual((box.y+box.h/2)*box.scale, 540)

    def test_unlock_toolbar_invalid_position_preserves_other_settings(self):
        for value in ("future", {"x": 1}, {"x": 3, "y": 0}):
            self.login(layout={"version": 1, "grid": True, "unlockToolbar": value})
            self.g.SlashCmdList.LOOTFLOW("unlock")
            t = self.p.tools
            self.assertEqual(t.box.anchor, "TOP")
            self.assertTrue(t.grid.shown)
            t.box.Fire(t.box, "OnDragStop")
            click(t.save)
            self.assertEqual(plain_data(self.g.LootFlowLayoutDB.unlockToolbar), value)

    def test_unlock_save_layout_isolation_and_reset(self):
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        click(t.panel)
        click(t.widthLess)
        click(t.gridButton)
        click(t.snapButton)
        click(t.compact)
        click(t.scaleLess)
        click(t.opacityLess)
        click(t.widthMore)
        click(t.bar)
        w = t.frames.bar.w
        click(t.widthMore)
        click(t.scaleMore)
        click(t.Up)
        click(t.save)
        self.assertFalse(t.grid.shown or t.cover.shown)
        data = plain_data(self.g.LootFlowLayoutDB)
        self.assertTrue(data["grid"] and data["snap"])
        self.login(layout=data)
        self.assertEqual((self.p.layout.mode,self.p.frame.w), ("panel",310))
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        self.assertTrue(t.grid.shown and t.gridButton.check.shown and t.snapButton.check.shown)
        self.assertTrue(t.panel.underline.shown and not t.bar.underline.shown)
        self.assertEqual(t.frames.bar.w, w+10)
        self.assertAlmostEqual(t.frames.bar.scale, .88*1.05)
        click(t.bar)
        click(t.resetWide)
        self.assertEqual(t.frames.bar.w, w)
        self.assertIsNone(t.work.bar)
        click(t.compact)
        self.assertEqual((t.frames.compact.w, t.preview.compact.body.alpha), (276,.95))
        self.assertAlmostEqual(t.frames.compact.scale, .88*.95)
        click(t.panel)
        self.assertEqual((t.frames.panel.w, t.frames.panel.scale, t.preview.body.alpha), (310,.88,1))
        click(t.save)
        self.assertNotIn("bar", plain_data(self.g.LootFlowLayoutDB)["geometry"])

    def test_unlock_drag_slider_snap_and_hide(self):
        self.c.lua.execute("mx,my=100,100; function GetCursorPosition() return mx,my end")
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        click(t.snapButton)
        t.cover.Fire(t.cover,"OnDragStart")
        self.g.mx = 242
        t.cover.Fire(t.cover,"OnUpdate",.01)
        t.cover.Fire(t.cover,"OnDragStop")
        self.assertAlmostEqual(t.work.panel.x*.88, 30)
        t.grip.Fire(t.grip,"OnDragStart")
        self.g.mx = 285
        t.cover.Fire(t.cover,"OnUpdate",.01)
        t.grip.Fire(t.grip,"OnDragStop")
        self.assertEqual(t.frames.panel.w,370)
        slider = t.sliders.opacity
        self.g.mx = slider.x+54
        slider.Fire(slider,"OnMouseDown","LeftButton")
        slider.Fire(slider,"OnMouseUp","LeftButton")
        self.assertEqual(t.preview.body.alpha,.5)
        self.g.SlashCmdList.LOOTFLOW("hide")
        self.assertFalse(self.p.frame.shown or t.box.shown or t.grid.shown)
        self.g.SlashCmdList.LOOTFLOW("")
        self.assertEqual(self.p.frame.w,320)
        self.assertEqual(self.p.body.alpha,1)

    def test_unlock_rejects_malformed_geometry_without_overwriting(self):
        for bad in [{"scale": 0}, {"width": 999999}, {"opacity": "invalid"}]:
            layout = {"version":1,"geometry":{"panel":bad}}
            self.login(layout=layout)
            self.g.SlashCmdList.LOOTFLOW("unlock")
            click(self.p.tools.panel)
            click(self.p.tools.widthMore)
            click(self.p.tools.save)
            self.assertEqual(plain_data(self.g.LootFlowLayoutDB),layout)

    def test_drag_visible_blocks_and_restore_inline(self):
        self.g.SlashCmdList.LOOTFLOW("bar")
        b = self.p.bar
        click(b.settings)
        click(b.editor.inline)
        click(b.editor.rows[3])
        click(b.editor.edit)
        click(b.cells.loot)
        self.assertFalse(b.loot.box.shown)
        self.c.lua.execute("function GetCursorPosition() return cursorX, cursorY end")

        def drag(cell, x, dy=0, cancel=False):
            cell.Fire(cell, "OnDragStart")
            scale = b.frame.GetEffectiveScale(b.frame)
            self.g.cursorX = (960 - b.frame.w/2 + x) * scale
            self.g.cursorY = (540 + dy) * scale
            cell.Fire(cell, "OnLeave")
            cell.Fire(cell, "OnUpdate", .02)
            self.assertEqual(b.marker.shown, dy == 0)
            if cancel:
                click(b.settings)
            cell.Fire(cell, "OnDragStop")
            self.assertFalse(b.marker.shown)
            self.assertEqual(cell.alpha, 1)

        drag(b.cells.rate, b.endX - 2)
        self.assertEqual((b.cfg.order[3], b.cfg.order[7]), ("total", "rate"))
        drag(b.cells.run, 22)
        self.assertEqual(b.cfg.order[1], "run")
        drag(b.cells.rate, 22, dy=100)
        self.assertEqual(b.cfg.order[7], "rate")
        drag(b.cells.rate, 22, cancel=True)
        self.assertFalse(b.editing)
        self.assertEqual(b.cfg.order[7], "rate")
        click(b.settings)
        click(b.editor.edit)
        click(b.editor.edit)
        click(b.cells.loot)
        self.assertTrue(b.loot.box.shown)
        self.login(layout=plain_data(self.g.LootFlowLayoutDB))
        b = self.p.bar
        self.assertFalse(b.editing)
        self.assertEqual((b.frame.h, b.cfg.order[1], b.cfg.order[7]), (36, "run", "rate"))
        self.assertFalse(b.cells.total.shown)

    def test_custom_bar_reloads_while_paused(self):
        self.start()
        self.g.SlashCmdList.LOOTFLOW("bar")
        b = self.p.bar
        click(b.play)
        click(b.settings)
        click(b.editor.stacked)
        click(b.editor.rows[1])
        click(b.editor.rows[4].earlier)
        b.move.Fire(b.move, "OnDragStart")
        self.assertTrue(b.frame.moving and not b.editor.shown)
        b.move.Fire(b.move, "OnDragStop")
        self.c.lua.execute("cursor=100; function GetCursorPosition() return cursor, 0 end")
        w = b.frame.w
        b.resize.Fire(b.resize, "OnDragStart")
        self.g.cursor = 188
        b.resize.Fire(b.resize, "OnUpdate", .03)
        b.resize.Fire(b.resize, "OnDragStop")
        self.assertEqual(b.frame.w, w+100)
        layout = plain_data(self.g.LootFlowLayoutDB)
        self.login(self.save(), offline=500, layout=layout)
        self.enter()
        b = self.p.bar
        self.assertEqual((b.frame.w, b.frame.h), (w+100, 52))
        self.assertFalse(b.cells.zone.shown)
        self.assertLess(b.cells.run.x, b.cells.total.x)
        self.assertEqual(plain(b.cells.total.value), "2g 75s")
        self.assertEqual(b.play.hint, "Resume")
        self.assertEqual(b.cells.session.title.text, "Paused")
        self.assertEqual(plain(b.cells.session.value), "20:00")
        click(b.play)
        self.api.advance(10)
        self.g.SlashCmdList.LOOTFLOW("compact")
        self.assertEqual(self.p.compact.time.text, "20:10")

    def test_bad_segment_order_preserves_saved_data(self):
        data = {"version": 1, "mode": "bar", "segments":
                {"order": {i: "rate" for i in range(1, 11)}, "stacked": True, "hidden": {}}}
        self.login(layout=data)
        self.assertTrue(self.p.full.shown)
        click(self.p.layoutButton)
        click(self.p.layoutMenu.choices.bar)
        self.assertEqual(self.p.bar.active, 7)
        self.assertEqual(plain_data(self.g.LootFlowLayoutDB), data)

    def test_compact_paused_reload_and_independent_placement(self):
        self.start()
        p = self.p
        p.full.center = 300
        p.full.Fire(p.full, "OnDragStop")
        click(p.layoutButton)
        click(self.p.layoutMenu.choices.compact)
        c = p.compact
        c.frame.center = 1400
        c.frame.Fire(c.frame, "OnDragStop")
        click(c.play)
        layout = plain_data(self.g.LootFlowLayoutDB)
        self.assertEqual(layout["mode"], "compact")
        self.assertNotEqual(layout["panel"]["x"], layout["compact"]["x"])
        self.login(self.save(), offline=1200, layout=layout)
        self.g.dungeon = "Sunken Temple"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        c = self.p.compact
        self.assertTrue(c.frame.shown and not self.p.full.shown)
        self.assertEqual(c.frame.x, layout["compact"]["x"])
        self.assertEqual((c.status.text, c.time.text, plain(c.total)), ("Paused", "20:00", "2g 75s"))
        click(c.layoutButton)
        click(self.p.layoutMenu.choices.panel)
        self.assertEqual(self.p.frame.x, layout["panel"]["x"])
        self.assertEqual(self.p.play.caption.text, "Resume")

    def test_unrecognized_layout_is_preserved(self):
        for layout in ({"version": 2}, {"version": 1, "compact": {"x": "bad"}}):
            self.login(layout=layout)
            self.assertTrue(self.p.full.shown)
            click(self.p.layoutButton)
            click(self.p.layoutMenu.choices.compact)
            self.assertEqual(plain_data(self.g.LootFlowLayoutDB), layout)

    def save(self):
        self.api.emit("PLAYER_LOGOUT")
        return plain_data(self.g.LootFlowSessionDB)

    def restore(self, data, zone="Sunken Temple", reload=False, price=2500, **saved):
        self.login(data, offline=1800, price=price, **saved)
        self.g.dungeon = zone
        self.api.emit("PLAYER_ENTERING_WORLD", not reload, reload)
        return self.ctrl.session

    def start(self):
        self.enter()
        click(self.p.play)
        self.api.advance(1200)
        self.loot(12, "x3")
        self.api.emit("CHAT_MSG_MONEY", "You loot 2 Gold")
        return self.ctrl.session

    def test_reload_preserves_clocks_prices_and_duplicate_guard(self):
        self.start()
        saved = self.save()
        s = self.restore(saved, reload=True, price=100)
        self.loot(12, "x3")
        self.api.advance(600)
        self.enter()
        self.assertEqual(self.p.fields.time.text, "30:00")
        self.assertEqual(self.p.fields.runTime.text, "30:00")
        self.assertEqual(len(s.runs), 1)
        self.assertEqual(s.total.coins, 20000)
        self.assertEqual(s.total.vendor, 7500)
        self.assertEqual(self.p.rows[1].title.text, "Rugged Leather")
        self.loot(13)
        self.assertEqual(s.total.vendor, 7600)
        self.assertEqual(self.save()["total"]["elapsed"], 1800)

    def test_manual_pause_and_character_switch(self):
        self.start()
        click(self.p.play)
        first = self.save()
        self.login()
        self.assertIsNone(self.ctrl.session)
        self.enter("Maraudon")
        click(self.p.play)
        self.loot(12)
        self.api.advance(10)
        second = self.save()
        s = self.restore(first)
        self.assertEqual(self.p.play.caption.text, "Resume")
        self.api.advance(300)
        self.loot(21)
        click(self.p.play)
        self.api.advance(15)
        self.assertEqual(s.total.vendor, 7500)
        self.assertEqual(self.save()["runs"][1]["elapsed"], 1215)
        other = self.restore(second, "Maraudon")
        self.assertEqual(other.total.vendor, 2500)
        self.assertEqual(self.p.fields.time.text, "00:10")
        self.loot(12)
        self.assertEqual(other.total.vendor, 5000)

    def test_exit_reset_and_changed_location(self):
        self.start()
        s = self.restore(self.save(), None)
        self.api.advance(60)
        self.assertIsNone(s.current)
        self.assertEqual(s.runs[1].clock.Elapsed(s.runs[1].clock), 1200)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        s = self.restore(self.save())
        self.assertEqual(len(s.runs), 2)
        self.assertEqual(self.p.fields.time.text, "21:00")
        self.assertEqual(self.p.fields.runTime.text, "00:00")
        s = self.restore(self.save())
        self.assertEqual(len(s.runs), 2)
        s = self.restore(self.save(), "Maraudon")
        self.assertEqual(len(s.runs), 3)
        self.assertEqual(s.runs[1].vendor, 7500)

    def test_late_price_resolves_once_in_original_run(self):
        self.g.price = None
        self.start()
        s = self.restore(self.save(), "Maraudon", price=None)
        self.assertEqual(s.total.pending, 3)
        p = self.p
        click(p.runsTab)
        click(p.runList.rows[2])
        self.assertEqual(p.rows[1].price.text,"Pending")
        self.assertIn("?",plain(p.detail.gold))
        self.g.price = 300
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8170, True)
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8170, True)
        self.assertEqual(plain(p.rows[1].price),"9s 00c")
        self.assertEqual(plain(p.detail.gold),"2g 09s")
        self.assertEqual(s.runs[1].vendor, 900)
        self.assertEqual(s.current.vendor, 0)
        self.assertEqual(s.total.pending, 0)
        s = self.restore(self.save())
        self.assertEqual(s.total.vendor, 900)

    def test_repricing_and_expenses_survive_multiple_reloads(self):
        s = self.start()
        s.SetExpense(s, "supplies", 10000, 1)
        s.Reprice(s, 8170, self.c.lua.table(personal=100000), None, None)
        s.Record(s, "kills", "kills", 84)
        for _ in range(3):
            s = self.restore(self.save(), reload=True)
            self.assertEqual(s.total.personal, 300000)
            self.assertEqual(s.total.vendor, 0)
            self.assertEqual(s.current.kills, 84)
            self.assertEqual(s.total.costs, 10000)
            self.assertEqual(s.current.costs, 10000)
            self.assertEqual(s.batches[1].observedPrice, 2500)
            self.assertEqual(s.batches[1].source, "personal")
        s.SetExpense(s, "supplies", 12000, 1)
        self.assertEqual(s.total.costs, 12000)
        self.loot(99)
        self.assertEqual(s.total.personal, 400000)

    def test_stopped_result_never_resumes(self):
        self.start()
        confirm(self.p, self.p.stop)
        s = self.restore(self.save(), "Maraudon")
        self.api.advance(90)
        self.loot(42)
        self.assertEqual(s.state, "stopped")
        self.assertEqual(len(s.runs), 1)
        self.assertEqual(self.p.fields.runTime.text, "20:00")
        self.assertEqual(self.p.fields.run.text, "RUN 1")
        self.assertEqual(self.p.fields.zone.text, "Sunken Temple")
        self.assertEqual(plain(self.p.fields.total), "2g 75s")
        self.assertEqual(self.save()["total"]["elapsed"], 1200)
        click(self.p.play)
        self.assertEqual(self.ctrl.session.total.vendor, 0)
        self.assertEqual(self.p.fields.zone.text, "Maraudon")

    def test_invalid_or_newer_save_remains_untouched(self):
        self.start()
        valid = self.save()
        for path, value in [
            (("version",), 2), (("future",), True), (("total", "elapsed"), -1),
            (("runs", 1, "elapsed"), 1300), (("runs", 1, "key"), False),
            (("batches", 1, "run"), 4), (("batches", 1, "price"), -1),
            (("batches", 1, "quantity"), 1.5), (("batches", 3), {}),
            (("overrides",), {8170: {1: "futureSource"}}),
            (("overrides",), "bad"), (("costs",), None),
        ]:
            with self.subTest(path=path):
                data = copy.deepcopy(valid)
                target = data
                for field in path[:-1]:
                    target = target[field]
                if value is None:
                    del target[path[-1]]
                else:
                    target[path[-1]] = value
                self.assertIsNone(self.restore(data))
                self.assertTrue(self.ctrl.readOnly)
                self.assertIn("Saving disabled", self.g.DEFAULT_CHAT_FRAME.last)
                click(self.p.play)
                self.assertEqual(self.save(), data)

    def test_unsupported_price_source_preserved(self):
        self.start()
        saved = self.save()
        row = saved["batches"][1]
        row["observedSource"] = row["source"] = "futureSource"
        self.assertIsNone(self.restore(saved))
        self.assertTrue(self.ctrl.readOnly)
        self.assertEqual(self.save(), saved)

    def test_high_volume_recovery(self):
        self.enter()
        click(self.p.play)
        self.c.lua.execute("""
            local c = ...
            C_Item.GetItemInfo = function(id)
                return "Test"..id, nil, 1, nil, nil, nil, nil, nil, nil, 123, 100
            end
            for i = 1, 5000 do
                local link = "|Hitem:" .. (i % 90 + 1) .. "|h[loot]|h"
                c:Chat("CHAT_MSG_LOOT", "You receive loot: " .. link .. ".", i)
            end
        """, self.ctrl)
        saved = self.save()
        s = self.restore(saved, reload=True)
        self.assertEqual(len(s.batches), 5000)
        self.assertEqual(len(self.p.loot), 90)
        self.assertEqual(s.total.vendor, 500000)
        self.assertEqual(s.current.vendor, 500000)
        self.assertEqual(len(self.api.actions), 0)

    def test_interrupted_restore_and_failed_save_preserve_last_snapshot(self):
        self.assertIsNone(self.save())
        self.start()
        saved = self.save()
        self.login(saved)
        self.assertEqual(self.save(), saved)
        s = self.restore(saved)
        s.total.coins = -1
        self.assertEqual(self.save(), saved)
        self.assertIn("Unable to save", self.g.DEFAULT_CHAT_FRAME.last)

    def test_outdoor_session_and_no_logout_event(self):
        click(self.p.play)
        self.loot(3)
        self.api.advance(10)
        previous = self.save()
        s = self.restore(previous, None)
        self.assertEqual(len(s.runs), 0)
        self.loot(4)
        self.assertEqual(s.total.vendor, 5000)
        # Simulate losing a runtime without a logout. Only the prior save survives.
        s = self.restore(plain_data(self.g.LootFlowSessionDB), None)
        self.assertEqual(s.total.vendor, 2500)
        self.assertEqual(self.p.fields.time.text, "00:10")
