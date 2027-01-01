import unittest

from integration import ClientFixture
from panel import click, confirm, plain
from recovery import plain_data


class Overview(ClientFixture, unittest.TestCase):
    def settings_page(self):
        self.g.SlashCmdList.LOOTFLOW("settings")
        return self.ctrl.dashboard.preferences

    def test_settings_header_tabs_keep_borders_and_show_selection(self):
        s = self.settings_page()
        for name in ("Tracking", "Appearance", "Pricing", "Expenses"):
            click(s.tabs[name])
            for key, tab in s.tabs.items():
                active = key == name
                self.assertEqual(s.pages[key].shown, active)
                self.assertEqual(tab.underline.shown, active)
                self.assertTrue(tab.border.shown)
                edge = list(tab.border.color.values())
                tab.Fire(tab, "OnEnter")
                if not active:
                    self.assertNotEqual(list(tab.border.color.values()), edge)
                tab.Fire(tab, "OnLeave")
                self.assertEqual(list(tab.border.color.values()), edge)

    def test_confirmation_settings_are_independent_and_character_local(self):
        settings = self.settings_page()
        self.assertTrue(settings.confirmStop.check.shown and settings.confirmNextRun.check.shown)
        click(settings.confirmNextRun)
        self.login(layout=plain_data(self.g.LootFlowLayoutDB))
        self.enter()
        click(self.p.play)
        self.loot(1)
        click(self.p.nextRun)
        self.assertEqual(self.p.session.current.index, 2)
        click(self.p.stop)
        click(self.p.confirmation.cancel)
        settings = self.settings_page()
        self.assertFalse(settings.confirmNextRun.check.shown)
        click(settings.confirmNextRun)
        click(settings.confirmStop)
        click(self.p.nextRun)
        self.assertEqual(self.p.confirmation.title.text, "Restart timer?")
        click(self.p.confirmation.cancel)
        click(self.p.stop)
        self.assertEqual(self.p.session.state, "stopped")
        self.assertIsNone(self.g.LootFlowPricingDB.confirmStop)
        self.login(layout={"version": 1, "confirmStop": "unknown"})
        settings = self.settings_page()
        self.assertFalse(settings.confirmStop.enabled)
        click(settings.confirmStop)
        self.assertEqual(self.g.LootFlowLayoutDB.confirmStop, "unknown")
        self.assertTrue(settings.confirmStop.check.shown)

    def test_preview_uses_isolated_state(self):
        self.enter()
        click(self.p.play)
        self.loot(1)
        s = self.settings_page()
        self.assertIsNone(s.tracker)
        click(s.tabs.Appearance)
        self.assertEqual(s.tracker.fields.zone.text, "Sunken Temple")
        self.assertEqual(s.tracker.session.total.kills, 145)
        self.assertEqual(self.ctrl.session.total.kills, 0)
        click(s.tracker.reset)
        click(s.tracker.stop)
        self.assertFalse(len(self.api.actions))
        self.assertEqual(self.ctrl.session.state, "running")
        click(s.world)
        self.assertFalse(s.sceneArt.shown or self.ctrl.dashboard.backdrop.shown)
        click(s.tabs.Tracking)
        self.assertFalse(s.well.shown or s.top.shown or s.caption.shown)
        self.assertTrue(self.ctrl.dashboard.backdrop.shown)
        click(s.toggles.autoStart)
        self.assertFalse(s.toggles.askStart.enabled)
        self.assertTrue(self.g.LootFlowPricingDB.autoStart)
        before = plain(s.tracker.fields.total)
        click(s.toggles.personal)
        click(s.tabs.Appearance)
        self.assertNotEqual(before, plain(s.tracker.fields.total))
        click(s.tabs.Expenses)
        click(s.toggles.expenses)
        self.assertEqual(self.ctrl.session.total.costs, 0)
        self.assertEqual(s.tracker.session.total.costs, 50000)
        click(s.costExampleMore)
        self.assertEqual(plain(s.example[2]), "6g 00s")
        self.assertEqual(s.tracker.session.total.costs, 50000)
        self.assertEqual(self.ctrl.session.total.costs, 0)
        click(s.manage)
        self.assertTrue(self.ctrl.editor.sessionPage)
        self.assertEqual(len(self.ctrl.history.db.sessions), 0)

    def test_search_fonts_and_release_keyboard(self):
        self.login(before_login="""
            LibStub = {GetLibrary=function()
                return {HashTable=function()
                    return {Expressway="express.ttf",["Expressway Bold"]="bold.ttf",Other="other.ttf"}
                end}
            end}
        """)
        s = self.settings_page()
        click(s.tabs.Appearance)
        search = s.fontSearch

        def query(text):
            search.SetText(search, text)
            search.Fire(search, "OnTextChanged", True)

        click(s.fontButton)
        self.assertTrue(search.focus)
        query("[")
        self.assertFalse(s.fontRows[1].shown)
        search.Fire(search, "OnEnterPressed")
        self.assertTrue(s.fontMenu.shown)
        query("eXPr")
        self.assertEqual(len(s.fontMenu.list), 2)
        self.assertEqual(plain(s.fontRows[1].caption), "Expressway")
        self.assertFalse(s.fontRows[3].shown)
        search.Fire(search, "OnEnterPressed")
        self.assertEqual(self.p.fields.rate.fontPath, "express.ttf")
        self.assertFalse(search.focus or s.fontMenu.shown)
        click(s.fontButton)
        self.assertEqual(search.text, "")
        self.assertTrue(s.fontRows[3].shown)
        query("bold")
        search.Fire(search, "OnEscapePressed")
        self.assertEqual(self.p.fields.rate.fontPath, "express.ttf")
        self.assertFalse(search.focus or s.fontMenu.shown)
        click(s.fontButton)
        query("bold")
        click(s.fontRows[1])
        self.assertEqual(self.p.fields.rate.fontPath, "bold.ttf")
        self.assertFalse(search.focus)
        click(s.fontButton)
        self.g.IsMouseButtonDown = lambda key: key == "LeftButton"
        s.fontMenu.IsMouseOver = lambda widget: False
        s.fontMenu.Fire(s.fontMenu, "OnUpdate", .1)
        self.assertFalse(search.focus or s.fontMenu.shown)

    def test_shared_font_across_views_and_reload(self):
        provider = """
            LibStub = {}
            function LibStub:GetLibrary(name, silent)
                assert(name=="LibSharedMedia-3.0" and silent)
                return {HashTable=function(_,kind)
                    assert(kind=="font")
                    local fonts = {Expressway="express.ttf"}
                    for i=1,10 do fonts["Other "..i]="other.ttf" end
                    return fonts
                end}
            end
        """
        self.login(before_login=provider)
        s = self.settings_page()
        click(s.tabs.Appearance)
        click(s.fontButton)
        box = s.fontRows[1].parent
        box.Fire(box, "OnMouseWheel", -1)
        self.assertEqual(plain(s.fontRows[2].caption), "Expressway")
        box.Fire(box, "OnMouseWheel", 1)
        self.assertEqual(plain(s.fontRows[3].caption), "Expressway")
        click(s.fontRows[3])
        self.assertFalse(s.fontMenu.shown)
        for text in (self.p.fields.rate, s.tracker.fields.zone, s.tabs.Appearance.caption, s.search):
            self.assertEqual(text.fontPath, "express.ttf")
        click(s.fontButton)
        self.assertTrue(s.resetFont.caption.fontPath.endswith("Medium.ttf"))
        click(s.fontRows[1])
        self.assertEqual(self.p.fields.zone.fontPath, "express.ttf")
        layout = plain_data(self.g.LootFlowLayoutDB)
        self.login(layout=layout)
        self.assertTrue(self.p.fields.rate.fontPath.endswith("SemiBold.ttf"))
        self.assertEqual(self.g.LootFlowLayoutDB.font, "shared:Expressway")
        self.login(layout=layout, before_login=provider)
        self.assertEqual(self.p.fields.zone.fontPath, "express.ttf")
        s = self.settings_page()
        click(s.tabs.Appearance)
        click(s.resetFont)
        self.assertIsNone(self.g.LootFlowLayoutDB.font)
        self.assertTrue(self.p.fields.rate.fontPath.endswith("SemiBold.ttf"))

    def test_highlight_preview_is_isolated_even_with_hidden_tracker(self):
        for mode in ("panel", "compact", "bar"):
            self.login(layout={"version": 1, "mode": mode})
            self.g.SlashCmdList.LOOTFLOW("hide")
            s = self.settings_page()
            click(s.tabs.Appearance)
            self.assertFalse(s.stage.shown)
            click(s.highlightsTab)
            self.assertTrue(s.stage.shown and s.effects.shown and s.triggers.shown)
            self.assertFalse(s.trackerControls.shown)
            s.tracker.frame.centerY = 1050
            for key in ("legendary", "epic", "rare", "valuable", "milestone", "fastest"):
                self.assertEqual(s.alerts[key].check.shown, key in ("epic","legendary"))
                click(s.tests[key])
                h = s.tracker.frame.halo
                self.assertTrue(h.shown)
                self.assertEqual(h.event, key)
                self.assertEqual(h.banner.shown, key in ("milestone", "fastest"))
                if h.banner.shown:
                    h.Fire(h, "OnUpdate")
                    self.assertEqual((h.banner.anchor, h.banner.x, h.banner.y), ("BOTTOM", 0, -8))
            self.assertIn("11:50", plain(h.text))
            self.assertEqual((h.banner.w, h.banner.h, h.banner.anchor), (228, 32, "BOTTOM"))
            self.assertGreater(h.text.size, 15)
            self.assertEqual(list(h.border.color.values()), list(h.strips[1].tint.values()))
            self.assertIsNone(self.g.LootFlowLayoutDB.highlights)
            self.assertFalse(self.p.frame.shown)
            self.assertIsNone(self.p.frame.halo)
            self.assertIsNone(self.ctrl.session)
            click(s.trackerTab)
            self.assertFalse(h.shown or s.stage.shown or s.effects.shown)
            self.assertTrue(s.trackerControls.shown)

    def test_highlight_controls_survive_reload_and_respect_limits(self):
        s = self.settings_page()
        click(s.tabs.Appearance)
        click(s.highlightsTab)
        click(s.alerts.epic)
        click(s.alerts.valuable)
        click(s.adjust.intensity.less)
        click(s.adjust.duration.more)
        self.g.IsShiftKeyDown = lambda: True
        click(s.adjust.threshold.more)
        click(s.edge)
        h = s.tracker.frame.halo
        self.assertEqual((h.event, h.duration, h.strength), ("valuable", 3, .7))
        self.assertTrue(h.strips[1].shown)
        self.assertFalse(h.strips[2].shown)
        layout = plain_data(self.g.LootFlowLayoutDB)
        self.assertEqual(layout["highlights"], dict(epic=False, valuable=True, intensity=70,
                                                    duration=3, threshold=60, edge=True))
        self.login(layout=layout)
        s = self.settings_page()
        click(s.tabs.Appearance)
        click(s.highlightsTab)
        self.assertFalse(s.alerts.epic.check.shown)
        self.assertTrue(s.alerts.valuable.check.shown)
        self.assertEqual(plain(s.adjust.threshold.value), "60g")
        for _ in range(7):
            click(s.adjust.duration.more)
            click(s.adjust.intensity.less)
        click(s.glow)
        h = s.tracker.frame.halo
        self.assertTrue(h.strips[2].shown)
        self.assertEqual((h.duration, h.strength), (5, .1))
        click(s.tabs.Tracking)
        self.assertFalse(h.shown)

    def test_highlight_gradients_join_and_recolor(self):
        s = self.settings_page()
        click(s.tabs.Appearance)
        click(s.highlightsTab)
        for key in ("epic", "legendary"):
            click(s.tests[key])
            strips = s.tracker.frame.halo.strips
            for first in range(5, 9):
                last = .78
                for i in range(first, len(strips)+1, 4):
                    g = strips[i].gradient
                    near, far = (g.low, g.high) if first in (5, 8) else (g.high, g.low)
                    self.assertEqual(near.a, last)
                    self.assertLess(far.a, near.a)
                    self.assertEqual([near.r, near.g, near.b], list(strips[1].tint.values()))
                    last = far.a
                self.assertEqual(last, 0)

    def test_highlight_milestone_presets_and_reload(self):
        s = self.settings_page()
        click(s.tabs.Appearance)
        click(s.highlightsTab)
        row = s.adjust.milestoneGold
        self.assertEqual(plain(row.value), "100g")
        click(row.less)
        click(row.less)
        self.assertFalse(row.less.enabled)
        for gold in (25, 50, 100, 250, 500, 1000):
            if gold != 25:
                click(row.more)
            self.assertEqual(plain(row.value), f"{gold:,}g")
            self.assertEqual(plain(s.tracker.frame.halo.text), f"{gold:,}g earned this session")
            self.assertFalse(s.alerts.milestone.check.shown)
        self.assertFalse(row.more.enabled)
        click(s.alerts.legendary)
        self.login(layout=plain_data(self.g.LootFlowLayoutDB))
        s = self.settings_page()
        click(s.tabs.Appearance)
        click(s.highlightsTab)
        self.assertFalse(s.alerts.legendary.check.shown)
        self.assertEqual(plain(s.adjust.milestoneGold.value), "1,000g")

    def test_highlight_unknown_preferences_preserved(self):
        for value in ("future", {"epic": 1}, {"unknown": True}, {"duration": 0},
                      {"legendary": "yes"}, {"milestoneGold": 0}, {"milestoneGold": 125}):
            self.login(layout={"version": 1, "highlights": value})
            s = self.settings_page()
            click(s.tabs.Appearance)
            click(s.highlightsTab)
            self.assertFalse(s.alerts.epic.enabled or s.edge.enabled or s.adjust.duration.less.enabled)
            click(s.alerts.epic)
            click(s.tests.epic)
            self.assertTrue(s.tracker.frame.halo.shown)
            self.assertEqual(plain_data(self.g.LootFlowLayoutDB)["highlights"], value)

    def test_appearance_changes_and_reload(self):
        s = self.settings_page()
        click(s.tabs.Appearance)
        click(s.rowsMore)
        click(s.opacityLess)
        click(s.list)
        click(s.layouts.compact)
        self.assertEqual(s.tracker.layout.mode, "compact")
        click(s.layouts.bar)
        self.assertEqual(s.well.w, 838)
        click(s.stack)
        click(s.segments[1])
        self.assertFalse(self.p.bar.cfg.stacked or s.tracker.bar.cfg.stacked)
        self.assertTrue(s.tracker.bar.cfg.hidden.zone)
        s.tracker.bar.cfg.hidden.zone = None
        self.assertTrue(self.p.bar.cfg.hidden.zone)
        click(s.layouts.panel)
        click(s.visible)
        self.assertFalse(self.p.frame.shown or s.stage.shown)
        self.login(layout=plain_data(self.g.LootFlowLayoutDB))
        self.assertFalse(self.p.frame.shown)
        self.g.SlashCmdList.LOOTFLOW("panel")
        self.assertEqual(self.p.count, 8)
        self.assertTrue(self.p.closed)
        self.assertEqual(self.p.layout.geometry.panel.opacity, 95)

    def test_advance_pricing_and_matrix(self):
        s = self.settings_page()
        click(s.tabs.Pricing)
        self.assertEqual(s.pages.Pricing.w, 838)
        self.assertIsNone(s.tracker)
        click(s.matrix[1].tsmMin)
        self.assertTrue(s.matrix[1].tsmMin.check.shown)
        s.search.SetText(s.search, "not an item")
        click(s.edit)
        self.assertIsNone(self.ctrl.editor)
        s.search.SetText(s.search, "|Hitem:8170:0|h[Rugged Leather]|h")
        click(s.edit)
        e = self.ctrl.editor
        self.assertEqual(e.item, 8170)
        click(e.offers.auctionator)
        e.frame.Hide(e.frame)
        self.assertIn("Rugged Leather", plain(s.override.caption))
        self.assertIsNone(self.ctrl.session)
        self.assertEqual(len(self.api.actions), 0)

    def test_bag_link_focus_and_uncached_items(self):
        self.login(before_login="""
            function ChatEdit_InsertLink() end
            local hooks = {}
            function hooksecurefunc(name, callback) table.insert(hooks, callback) end
            function bagHook(link) for _,fn in ipairs(hooks) do fn(link) end end
        """)
        s = self.settings_page()
        click(s.tabs.Pricing)
        box = s.search
        box.IsVisible = lambda widget: True
        box.HasFocus = lambda widget: False
        self.g.bagHook("|Hitem:8170:0|h[Rugged Leather]|h")
        self.assertFalse(box.text)
        box.HasFocus = lambda widget: True
        self.g.bagHook("|Hitem:8170:0|h[Rugged Leather]|h")
        self.assertEqual(box.text, "8170")
        box.SetText(box, "999")
        click(s.edit)
        self.assertEqual(s.waiting, 999)
        click(s.tabs.Tracking)
        self.api.emit("GET_ITEM_INFO_RECEIVED", 999, True)
        self.assertIsNone(self.ctrl.editor)

    def test_settings_follow_tracker_while_open(self):
        self.enter()
        s = self.settings_page()
        click(s.tabs.Expenses)
        self.assertFalse(s.manage.enabled)
        click(self.p.play)
        s.frame.Fire(s.frame, "OnUpdate", 1)
        self.assertTrue(s.manage.enabled)
        self.g.SlashCmdList.LOOTFLOW("bar")
        s.frame.Fire(s.frame, "OnUpdate", 1)
        self.assertIsNone(s.tracker)
        click(s.tabs.Appearance)
        self.assertEqual(s.tracker.layout.mode, "bar")
        click(s.order)
        self.assertTrue(self.p.bar.editing)
        self.assertFalse(self.ctrl.dashboard.frame.shown)

    def test_clear_preserves_history_and_lockouts_across_reload(self):
        self.enter()
        click(self.p.play)
        self.loot(1)
        self.api.advance(10)
        self.ctrl.Action(self.ctrl, "clear")
        self.assertEqual(self.ctrl.session.state, "running")
        click(self.p.play)
        self.ctrl.Action(self.ctrl, "clear")
        self.assertEqual(self.ctrl.session.state, "paused")
        confirm(self.p, self.p.stop)
        self.assertEqual(plain(self.p.stop.caption), "Clear")
        history = plain_data(self.g.LootFlowHistoryDB)
        entries = plain_data(self.g.LootFlowEntriesDB)
        click(self.p.stop)
        self.assertIsNone(self.ctrl.session)
        self.assertEqual(plain(self.p.fields.time), "00:00")
        self.assertFalse(self.p.stop.enabled)
        self.assertEqual(len(self.p.loot), 0)
        self.assertEqual(history, plain_data(self.g.LootFlowHistoryDB))
        self.assertEqual(entries, plain_data(self.g.LootFlowEntriesDB))
        self.login(saved=plain_data(self.g.LootFlowSessionDB), history=history, entries=entries,
                   layout=plain_data(self.g.LootFlowLayoutDB))
        self.enter()
        self.assertIsNone(self.ctrl.session)
        self.assertEqual(len(self.ctrl.history.db.sessions), 1)
        click(self.p.play)
        self.assertEqual(self.ctrl.session.total.coins, 0)
        self.assertFalse(self.p.layout.cleared)

    def test_clear_from_smaller_layouts(self):
        self.enter()
        for mode in ("bar", "compact"):
            click(self.p.play)
            self.api.advance(10)
            self.loot(1)
            confirm(self.p, self.p.stop)
            self.g.SlashCmdList.LOOTFLOW(mode)
            click(self.p.bar.stop if mode == "bar" else self.p.compact.clear)
            self.assertIsNone(self.ctrl.session)
            self.g.SlashCmdList.LOOTFLOW("panel")
        self.assertEqual(len(self.ctrl.history.db.sessions), 2)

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
        self.assertEqual(d.showTracker.caption.text, "Show tracker")
        click(self.open_dashboard().showTracker)
        self.assertTrue(self.p.frame.shown)
        self.assertTrue(d.frame.shown)
        self.assertEqual(d.showTracker.caption.text, "Hide tracker")
        self.assertEqual(len(d.view.days),7)

    def test_tracker_visibility_follows_sidebar_appearance_and_external_controls(self):
        self.g.SlashCmdList.LOOTFLOW("hide")
        s = self.settings_page()
        d = self.ctrl.dashboard
        click(s.tabs.Appearance)
        self.assertEqual(d.showTracker.caption.text, "Show tracker")
        click(d.showTracker)
        self.assertTrue(s.visible.check.shown and s.stage.shown)
        self.assertEqual(d.showTracker.caption.text, "Hide tracker")
        click(s.visible)
        self.assertEqual(d.showTracker.caption.text, "Show tracker")
        self.g.SlashCmdList.LOOTFLOW("toggle")
        self.assertEqual(d.showTracker.caption.text, "Hide tracker")
        click(self.p.hide)
        self.assertEqual(d.showTracker.caption.text, "Show tracker")
        self.g.SlashCmdList.LOOTFLOW("bar")
        self.assertEqual(d.showTracker.caption.text, "Hide tracker")
        click(d.showTracker)
        self.assertTrue(d.frame.shown and s.pages.Appearance.shown)
        self.assertFalse(s.visible.check.shown or s.stage.shown)
        self.login(layout=plain_data(self.g.LootFlowLayoutDB))
        self.assertFalse(self.p.frame.shown)
        self.assertEqual(self.open_dashboard().showTracker.caption.text, "Show tracker")

    def open_dashboard(self):
        self.g.SlashCmdList.LOOTFLOW("dashboard")
        return self.ctrl.dashboard

    def finish(self, seconds=60, coins=500):
        self.enter()
        click(self.p.play)
        s = self.ctrl.session
        s.Record(s, "coins", "coins", coins)
        self.api.advance(seconds)
        confirm(self.p, self.p.stop)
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
        self.c.lua.execute('function UnitName() return "Thorn" end')
        self.enter("Maraudon")
        click(self.p.play)
        self.api.advance(180)
        self.loot(3, "x2")
        confirm(self.p, self.p.stop)
        self.g.LootFlowHistoryDB.sessions[2].realm = "East"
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
        cell = d.graph.cells[1]
        cell.Fire(cell, "OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual((tip.title.text,tip.rows[1].left.text),(cell.tip,"No sessions"))
        cell.Fire(cell, "OnLeave")
        self.assertFalse(tip.shown)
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
        self.assertEqual(self.p.stop.caption.text,"Clear")
        click(self.p.stop)
        self.assertIsNone(self.p.confirmation)
        d = self.open_dashboard()
        self.assertEqual(len(d.view.days), 7)
        self.assertEqual(len(d.view.current.rows), 2)
        self.assertEqual(d.view.current.profit, 5500)
        click(d.settings)
        self.assertTrue(d.frame.shown and d.preferences.frame.shown)
        self.assertFalse(d.controls.farm.shown)
        click(d.overview)
        self.assertTrue(d.controls.farm.shown)
        self.assertFalse(d.preferences.frame.shown)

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
        confirm(self.p, self.p.stop)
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

    def test_history_ignores_legacy_realm_metadata(self):
        self.finish()
        self.finish(coins=700)
        self.finish(coins=100)
        db = plain_data(self.g.LootFlowHistoryDB)
        db["sessions"][1]["realm"] = "East"
        db["sessions"][2]["realm"] = ""
        del db["sessions"][3]["realm"]
        self.login(history=db)
        self.assertIsNone(self.ctrl.history.warning)
        d = self.open_dashboard()
        self.assertEqual(d.view.current.profit, 1300)
        self.assertEqual(len(d.view.choices.character), 1)
        self.assertEqual(len(d.view.farms), 1)
        self.g.SlashCmdList.LOOTFLOW("sessions")
        self.assertEqual(d.sessions.record.id, 3)
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB), db)
        self.finish(coins=800)
        saved = plain_data(self.g.LootFlowHistoryDB)
        for i, record in db["sessions"].items():
            self.assertEqual(saved["sessions"][i], record)
        self.login(history=saved)
        self.assertEqual(self.open_dashboard().view.current.profit, 2100)

    def test_record_history_never_requests_a_realm(self):
        self.login(before_login="function GetRealmName() error('unexpected realm lookup') end")
        self.finish()
        self.assertEqual(self.g.LootFlowHistoryDB.sessions[1].realm, "Unknown")
        self.login(history=plain_data(self.g.LootFlowHistoryDB))
        self.assertEqual(len(self.open_dashboard().view.current.rows), 1)

    def test_history_still_requires_farm_and_character(self):
        self.finish()
        db = plain_data(self.g.LootFlowHistoryDB)
        for field, value in (("farm", ""), ("character", ""), ("farm", False), ("character", "x"*513)):
            invalid = {**db, "sessions": {1: {**db["sessions"][1], field: value}}}
            self.login(history=invalid)
            self.assertIn("unavailable", self.ctrl.history.warning)
            self.assertEqual(plain_data(self.g.LootFlowHistoryDB), invalid)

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
        confirm(self.p, self.p.stop)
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
        confirm(self.p, self.p.stop)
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
