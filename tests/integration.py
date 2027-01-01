import unittest

from client import Client, ROOT
from panel import click, confirm, plain

LINK = "|cffffffff|Hitem:8170:::::::::|h[Rugged Leather]|h|r"


class ClientFixture:
    source = ROOT / "src"

    def setUp(self):
        self.login()

    def login(self, saved=None, offline=0, price=2500, pricing=None, entries=None, combat=False,
              unavailable=None, restricted=False, layout=None, before_login="", history=None, categories=None,
              expenses=None, links=None):
        self.c = Client(self.source)
        self.api = self.c.api
        self.g = self.c.lua.globals()
        self.c.lua.execute((ROOT / "tests" / "frames.lua").read_text("utf-8"))
        self.c.lua.execute("""
            SlashCmdList = {}
            function GetServerTime() return 1800000000 + math.floor(GetTime()) end
            DEFAULT_CHAT_FRAME = { AddMessage = function(self, msg) self.last = msg end }
            LOOT_ITEM_SELF = "You receive loot: %s."
            LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
            YOU_LOOT_MONEY = "You loot %s"
            YOU_LOOT_MONEY_GUILD = "You loot %s (%s deposited to guild bank)"
            GOLD_AMOUNT, SILVER_AMOUNT, COPPER_AMOUNT = "%d Gold", "%d Silver", "%d Copper"
            INSTANCE_RESET_SUCCESS = "%s has been reset."
            function GetInstanceInfo() return dungeon, dungeon and "party" or "none" end
            function GetZoneText() return "Swamp of Sorrows" end
            ITEM_QUALITY_COLORS = { [1] = {r=1, g=1, b=1} }
            price = 2500
            C_Item = { GetItemInfo = function(id)
                if id == 8170 and price then
                    return "Rugged Leather", nil, 1, nil, nil, nil, nil, nil, nil, 123, price
                end
            end }
        """)
        if combat:
            self.c.lua.execute("""
                function UnitGUID(unit) return unit == "player" and "Player-1" or "Pet-1" end
                function CombatLogGetCurrentEventInfo()
                    return GetTime(), kind, false, source, nil, 0, 0, target, nil, 0, 0,
                           42, swing, 1, 150, overkill
                end
            """)
        if restricted:
            self.c.lua.execute("""
                function issecretvalue(value) return value == "opaque" end
            """)
        if entries is not None:
            self.g.LootFlowEntriesDB = self.c.lua.table_from(entries, recursive=True)
        if links is not None:
            self.g.LootFlowItemLinksDB = self.c.lua.table_from(links, recursive=True)
        if layout is not None:
            self.g.LootFlowLayoutDB = self.c.lua.table_from(layout, recursive=True)
        if saved is not None:
            self.g.LootFlowSessionDB = self.c.lua.table_from(saved, recursive=True)
        if history is not None:
            self.g.LootFlowHistoryDB = self.c.lua.table_from(history, recursive=True)
        if categories is not None:
            self.g.LootFlowCategoryDB = self.c.lua.table_from(categories, recursive=True)
        if expenses is not None:
            self.g.LootFlowExpenseDB = self.c.lua.table_from(expenses, recursive=True)
        if pricing is not None:
            self.g.LootFlowPricingDB = self.c.lua.table_from(pricing, recursive=True)
        self.api.advance(offline)
        self.g.price = price
        self.c.start()
        self.api.unavailable = unavailable
        self.c.lua.execute(before_login)
        self.api.emit("PLAYER_LOGIN")
        self.ctrl = self.c.addon.controller
        self.p = self.ctrl.panel

    def enter(self, name="Sunken Temple"):
        self.g.dungeon = name
        self.api.emit("PLAYER_ENTERING_WORLD")
        self.api.emit("ZONE_CHANGED_NEW_AREA")

    def loot(self, line, suffix=""):
        self.api.emit("CHAT_MSG_LOOT", f"You receive loot: {LINK}{suffix}.", *([None] * 9), line)


class Integration(ClientFixture, unittest.TestCase):
    def highlight_session(self, mode="panel", **options):
        layout = dict(version=1, mode=mode)
        if options:
            layout["highlights"] = options
        self.login(layout=layout, restricted=True, before_login="""
            local fallback = C_Item.GetItemInfo
            C_Item.GetItemInfo = function(id)
                if id == 901 or (id == 902 and ready) or id == 903 or id == 904 or (id == 905 and ready) then
                    return "Sample gear", nil, id >= 904 and 5 or id == 903 and 3 or 4,
                        nil, nil, nil, nil, nil, nil, 123, 250000
                end
                return fallback(id)
            end
        """)
        self.enter()
        click(self.p.play)
        return self.ctrl.session

    def gear(self, item, line):
        self.api.emit("CHAT_MSG_LOOT", f"You receive loot: |Hitem:{item}|h[Sample gear]|h.", *([None]*9), line)

    def test_highlight_defaults_fade_and_legendary_priority_on_all_layouts(self):
        for mode in ("panel", "compact", "bar"):
            session = self.highlight_session(mode)
            f = self.p.frame
            size = f.w, f.h
            self.gear(903, 1)
            self.loot(2, "x250")
            self.api.emit("CHAT_MSG_MONEY", "You loot 200 Gold")
            self.assertIsNone(f.halo)
            self.gear(901, 3)
            h = f.halo
            self.assertEqual((h.event, h.duration, h.alpha, h.mouse), ("epic", 2.5, 0, False))
            self.assertFalse(h.banner.shown)
            self.api.advance(.5)
            h.Fire(h, "OnUpdate")
            self.assertAlmostEqual(h.alpha, .8)
            self.api.advance(1.6)
            h.Fire(h, "OnUpdate")
            self.assertTrue(0 < h.alpha < .8)
            self.api.advance(.5)
            h.Fire(h, "OnUpdate")
            self.assertFalse(h.shown)
            self.assertIsNone(h.scripts.OnUpdate)
            self.gear(901, 3)
            self.api.emit("CHAT_MSG_LOOT", "opaque")
            self.api.emit("GET_ITEM_INFO_RECEIVED", 901, True)
            self.assertFalse(h.shown)
            self.assertEqual((f.w, f.h), size)
            self.assertEqual(len(session.batches), 3)
            self.gear(901, 4)
            self.gear(904, 5)
            self.gear(901, 6)
            self.assertEqual(h.event, "legendary")
            self.assertEqual(list(h.strips[1].tint.values()), [1, .5, 0])
            self.assertFalse(h.banner.shown)

    def test_highlight_delayed_legendary_and_opt_out(self):
        self.highlight_session(epic=False)
        self.gear(905, 1)
        self.assertIsNone(self.p.frame.halo)
        self.g.ready = True
        self.api.emit("GET_ITEM_INFO_RECEIVED", 905, True)
        self.assertEqual(self.p.frame.halo.event, "legendary")
        self.highlight_session(legendary=False)
        self.gear(904, 1)
        self.assertIsNone(self.p.frame.halo)
        self.gear(901, 2)
        self.assertEqual(self.p.frame.halo.event, "epic")

    def test_highlight_milestone_interval_changes_during_session(self):
        self.highlight_session(milestone=True, milestoneGold=25)
        self.api.emit("CHAT_MSG_MONEY", "You loot 99 Gold")
        h = self.p.frame.halo
        self.assertEqual(plain(h.text), "75g earned this session")
        self.g.SlashCmdList.LOOTFLOW("settings")
        s = self.ctrl.dashboard.preferences
        click(s.tabs.Appearance)
        click(s.highlightsTab)
        click(s.adjust.milestoneGold.more)
        self.assertFalse(h.shown)
        self.api.emit("CHAT_MSG_MONEY", "You loot 1 Gold")
        self.assertEqual(plain(h.text), "100g earned this session")
        click(s.adjust.milestoneGold.less)
        self.api.emit("CHAT_MSG_MONEY", "You loot 24 Gold")
        self.assertFalse(h.shown)
        self.p.frame.centerY = 1080
        self.api.emit("CHAT_MSG_MONEY", "You loot 1 Gold")
        self.assertEqual(plain(h.text), "125g earned this session")
        self.assertEqual(h.banner.anchor, "TOP")

    def test_highlight_caption_tracks_viewport_across_layouts(self):
        for mode in ("panel", "compact", "bar"):
            self.highlight_session(mode, milestone=True)
            root, frame = self.g.UIParent, self.p.frame
            root.SetScale(root, .75)
            root.SetSize(root, 1920, 1440)
            frame.SetScale(frame, 1.25)
            frame.center, frame.centerY = 768, 580
            self.api.emit("CHAT_MSG_MONEY", "You loot 100 Gold")
            halo = frame.halo
            b = halo.banner
            self.assertEqual((b.anchor, b.relative, b.x, b.y), ("TOP", "BOTTOM", 0, 8))
            # Move the tracker while the same caption is still fading.
            for y, point, offset in ((576, "BOTTOM", -8), (575, "BOTTOM", -8), (577, "TOP", 8)):
                frame.centerY = y
                halo.Fire(halo, "OnUpdate")
                self.assertEqual((b.anchor, b.y), (point, offset), mode)
            frame.SetScale(frame, .75)
            halo.Fire(halo, "OnUpdate")
            self.assertEqual(b.anchor, "BOTTOM")
            root.SetSize(root, 1280, 800)
            halo.Fire(halo, "OnUpdate")
            self.assertEqual(b.anchor, "TOP")
            self.gear(901, 7)
            halo.Fire(halo, "OnUpdate")
            self.assertFalse(b.shown)

    def test_highlight_caption_screen_edges_and_limited_clearance(self):
        self.highlight_session(milestone=True)
        root, frame = self.g.UIParent, self.p.frame
        root.SetSize(root, 1500, 1000)
        frame.SetScale(frame, 1.25)
        frame.center, frame.centerY = 90, 400
        self.api.emit("CHAT_MSG_MONEY", "You loot 100 Gold")
        halo = frame.halo
        b = halo.banner
        self.assertEqual(frame.center+b.x-b.w/2, 0)
        frame.center = 1150
        halo.Fire(halo, "OnUpdate")
        self.assertEqual(frame.center+b.x+b.w/2, 1200)
        frame.center = 600
        for height in (726, 760, 810):
            frame.SetSize(frame, 320, height)
            halo.Fire(halo, "OnUpdate")
            self.assertEqual(b.anchor, "BOTTOM")
            self.assertEqual(b.x, 0)
            self.assertEqual(frame.centerY+height/2-b.y+b.h, 800)
        frame.centerY = 401
        halo.Fire(halo, "OnUpdate")
        self.assertEqual(b.anchor, "TOP")
        self.assertEqual(frame.centerY-height/2-b.y-b.h, 0)
        root.SetSize(root, 200, 1000)
        halo.Fire(halo, "OnUpdate")
        self.assertFalse(b.shown)
        root.SetSize(root, 1500, 1000)
        halo.Fire(halo, "OnUpdate")
        self.assertTrue(b.shown)

    def test_highlight_gradient_fallback(self):
        self.highlight_session()
        self.g.CreateColor = None
        self.gear(901, 1)
        h = self.p.frame.halo
        self.assertTrue(h.shown)
        self.assertGreater(h.strips[5].alpha, h.strips[17].alpha)

    def test_highlight_priority_stack_threshold_and_suppression(self):
        self.highlight_session(rare=True, valuable=True, milestone=True, threshold=50)
        self.loot(1, "x199")
        self.assertIsNone(self.p.frame.halo)
        self.gear(903, 2)
        h = self.p.frame.halo
        self.assertEqual(h.event, "rare")
        self.loot(3, "x200")
        self.assertEqual(h.event, "valuable")
        self.gear(901, 4)
        self.assertEqual(h.event, "epic")
        self.api.advance(1)
        self.gear(903, 5)
        self.gear(901, 6)
        self.assertEqual((h.event, h.started), ("epic", 0))
        click(self.p.play)
        self.gear(901, 7)
        self.assertFalse(h.shown)
        click(self.p.play)
        self.g.SlashCmdList.LOOTFLOW("hide")
        self.gear(901, 8)
        self.g.SlashCmdList.LOOTFLOW("panel")
        self.assertFalse(h.shown)
        self.gear(901, 10)
        self.assertTrue(h.shown)
        self.g.SlashCmdList.LOOTFLOW("unlock")
        self.gear(901, 9)
        self.assertFalse(h.shown)

    def test_late_highlights_expire_and_never_replay(self):
        for reason in ("fresh", "expired", "pause", "hide", "edit", "stop"):
            session = self.highlight_session()
            self.gear(902, 1)
            self.assertIsNone(self.p.frame.halo)
            if reason == "expired":
                self.api.advance(6)
            elif reason == "pause":
                click(self.p.play)
                click(self.p.play)
            elif reason == "hide":
                self.g.SlashCmdList.LOOTFLOW("hide")
                self.g.SlashCmdList.LOOTFLOW("panel")
            elif reason == "edit":
                self.ctrl.ChangeRule(self.ctrl, None, 902, None, 1000000)
            elif reason == "stop":
                confirm(self.p, self.p.stop)
            self.g.ready = True
            self.api.emit("GET_ITEM_INFO_RECEIVED", 902, True)
            h = self.p.frame.halo
            self.assertEqual(h is not None, reason == "fresh", reason)
            if h:
                self.assertEqual(h.event, "epic")
                self.api.advance(3)
                h.Fire(h, "OnUpdate")
                self.api.emit("GET_ITEM_INFO_RECEIVED", 902, True)
                self.assertFalse(h.shown)
            self.assertEqual(len(session.batches), 1)

    def test_highlight_milestones_ignore_personal_and_repricing(self):
        s = self.highlight_session(milestone=True, valuable=True)
        self.ctrl.ChangeRule(self.ctrl, None, 8170, None, 2000000)
        self.loot(1)
        self.assertIsNone(self.p.frame.halo)
        self.api.emit("CHAT_MSG_MONEY", "You loot 99 Gold")
        self.assertIsNone(self.p.frame.halo)
        s.SetExpense(s, 1, 150000)
        self.api.emit("CHAT_MSG_MONEY", "You loot 1 Gold")
        h = self.p.frame.halo
        self.assertEqual(h.event, "milestone")
        self.assertIn("100g", h.text.text)
        self.api.advance(3)
        h.Fire(h, "OnUpdate")
        self.api.emit("CHAT_MSG_MONEY", "You loot 251 Gold")
        self.assertIn("300g", h.text.text)
        self.assertEqual(s.total.coins, 3510000)

    def test_fastest_highlight_on_completed_runs_only(self):
        for finish in ("manual", "exit", "stop"):
            s = self.highlight_session(fastest=True)
            self.loot(1)
            self.api.advance(75)
            confirm(self.p, self.p.nextRun)
            self.loot(2)
            self.api.advance(75)
            confirm(self.p, self.p.nextRun)
            self.api.advance(2)
            confirm(self.p, self.p.nextRun)
            self.assertEqual(len(s.runs), 3)
            self.loot(3)
            self.api.advance(54)
            self.assertIsNone(self.p.frame.halo)
            self.p.frame.centerY = 680
            if finish == "exit":
                self.enter(None)
            elif finish == "stop":
                confirm(self.p, self.p.stop)
            else:
                confirm(self.p, self.p.nextRun)
            h = self.p.frame.halo
            self.assertEqual(h.event, "fastest")
            self.assertIn("00:54", h.text.text)
            self.assertEqual(h.banner.anchor, "TOP")

    def test_attached_stop_only_accepts_a_separate_click(self):
        self.login(before_login="UISpecialFrames = {}")
        self.enter()
        p = self.p
        click(p.play)
        self.loot(1)
        p.frame.center = p.stop.center = 1700
        click(p.stop)
        f = p.confirmation
        self.assertEqual(self.g.UISpecialFrames[1], "LootFlowTrackerConfirmation")
        self.assertEqual((f.title.text, f.accept.caption.text), ("Stop session?", "Stop session"))
        self.assertLess(f.x + f.w, (1700 - p.frame.w / 2) * p.frame.scale)
        self.api.advance(3)
        self.loot(2)
        p.frame.Fire(p.frame, "OnUpdate", 3)
        self.assertEqual(f.time.text, "00:03")
        self.assertEqual(len(self.ctrl.history.db.sessions), 0)
        click(p.stop)
        self.assertFalse(f.shown or p.stop.pendingFill.shown)
        click(f.accept)
        self.assertEqual(p.session.state, "running")
        p.frame.center = p.stop.center = 170
        click(p.stop)
        self.assertGreater(f.x, (170 + p.frame.w / 2) * p.frame.scale)
        click(f.cancel)
        self.assertIsNone(p.confirmation)
        click(p.stop)
        f.Hide(f)  # Escape hides the named special frame.
        self.assertIsNone(p.confirmation)
        confirm(p, p.stop)
        click(f.accept)
        self.assertEqual(len(self.ctrl.history.db.sessions), 1)
        self.assertEqual((p.session.state, p.session.total.vendor), ("stopped", 5000))
        click(p.stop)
        self.assertIsNone(p.session)

    def test_confirmation_dismissal_and_expiry(self):
        self.enter()
        p = self.p
        click(p.play)
        click(p.nextRun)
        f = p.confirmation
        f.IsMouseOver = lambda widget: True
        f.Fire(f, "OnEvent", "GLOBAL_MOUSE_DOWN")
        self.assertTrue(f.shown)
        f.IsMouseOver = p.nextRun.IsMouseOver = lambda widget: False
        f.Fire(f, "OnEvent", "GLOBAL_MOUSE_DOWN")
        self.assertFalse(f.shown)
        click(p.stop)
        self.api.advance(8)
        click(f.accept)  # Expired before the next frame.
        self.assertEqual(p.session.state, "running")
        click(p.stop)
        self.api.advance(8)
        f.Fire(f, "OnUpdate", 8)
        self.assertIsNone(p.confirmation)
        click(p.stop)
        click(p.play)
        self.assertFalse(f.shown)
        self.assertEqual(p.session.state, "paused")
        click(p.nextRun)
        self.g.SlashCmdList.LOOTFLOW("compact")
        self.assertIsNone(p.confirmation)
        click(p.compact.nextRun)
        self.assertEqual(f.title.text, "Restart timer?")
        self.g.SlashCmdList.LOOTFLOW("hide")
        self.assertIsNone(p.confirmation)
        self.g.SlashCmdList.LOOTFLOW("bar")
        p.frame.centerY = p.bar.stop.centerY = 130
        click(p.bar.stop)
        self.assertTrue(f.horizontal)
        self.assertLess(f.y + f.h, 1080 - (130 + p.frame.h / 2) * p.frame.scale)
        click(f.cancel)
        self.assertEqual(p.session.state, "paused")

    def test_confirmation_details_follow_the_live_run(self):
        self.enter()
        p = self.p
        click(p.play)
        for i in range(1, 8):
            self.loot(i)
            if i < 7:
                confirm(p, p.nextRun)
        click(p.stop)
        f = p.confirmation
        self.assertEqual(f.detail.text, "All 7 runs will be saved.")
        click(f.cancel)
        click(p.nextRun)
        self.assertEqual(f.detail.text, "This won't reset the dungeon.")
        self.assertEqual(f.accept.caption.text, "Start Run 8")
        click(f.accept)
        click(p.nextRun)
        self.assertEqual(f.detail.text, "Only the timer for Run 8 restarts.")
        click(f.cancel)
        confirm(p, p.stop)
        self.assertEqual(len(self.ctrl.history.db.sessions[1].runs), 8)

    def test_changed_run_cannot_accept_stale_question(self):
        self.enter()
        p = self.p
        click(p.play)
        click(p.nextRun)
        f = p.confirmation
        self.assertEqual(f.accept.caption.text, "Restart timer")
        self.api.advance(5)
        self.loot(1)
        click(f.accept)
        self.assertEqual((len(p.session.runs), p.fields.runTime.text), (1, "00:05"))
        click(p.nextRun)
        self.assertEqual((f.title.text, f.accept.caption.text), ("End Run 1?", "Start Run 2"))
        self.enter(None)
        self.assertFalse(f.shown)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        click(p.stop)
        self.enter()
        click(f.accept)
        self.assertIsNone(p.confirmation)
        self.assertEqual((p.session.state, p.session.current.index), ("running", 2))
        self.assertEqual(len(self.api.actions), 0)

    MAP = """
        Minimap = CreateFrame("Frame", nil, UIParent)
        Minimap:SetSize(140, 140)
        Minimap:SetScale(.5)
        function GetCursorPosition() return 540, 270 end
    """

    def test_chat_routes_both_registered_spellings(self):
        # Resolve numbered slash globals instead of invoking LOOTFLOW directly.
        commands = {}
        for key, handler in self.g.SlashCmdList.items():
            index = 1
            while alias := self.g[f"SLASH_{key}{index}"]:
                commands[alias.lower()] = handler
                index += 1
        for mode in ("compact", "bar", "panel"):
            commands["/lootflow"](f" {mode} ")
            self.assertEqual(self.p.layout.mode, mode)
            frame = self.p.frame
            self.assertTrue(frame.shown)
            commands["/lf"](mode.upper())
            self.assertTrue(frame.shown)
            commands["/lf"]("toggle")
            self.assertFalse(frame.shown)
            commands["/lootflow"]("toggle")
            self.assertTrue(frame.shown)
        commands["/lf"]("hide")
        self.assertFalse(self.p.frame.shown)
        self.c.lua.execute("""
            lines = {}
            function DEFAULT_CHAT_FRAME:AddMessage(msg) table.insert(lines, msg) end
        """)
        commands["/lf"](" HELP ")
        first = list(self.g.lines.values())
        self.assertIn("/lootflow", first[0])
        for suffix in ("", "hide", "toggle", "panel", "compact", "bar", "setup", "dashboard",
                       "unlock", "home", "minimap", "help"):
            self.assertTrue(any(("/lf " + suffix).strip() + "|r" in line for line in first))
        self.c.lua.execute("lines = {}")
        commands["/lootflow"]("help")
        self.assertEqual(list(self.g.lines.values()), first)
        self.assertFalse(self.p.frame.shown)
        commands["/lootflow"]("")
        self.assertTrue(self.p.frame.shown)

    def test_help_preserves_active_session_and_open_tools(self):
        self.enter()
        click(self.p.play)
        command = self.g.SlashCmdList.LOOTFLOW
        command("setup")
        command("help")
        self.assertTrue(self.ctrl.editor.frame.shown)
        command("unlock")
        command("help")
        self.assertTrue(self.p.tools.box.shown)
        self.assertEqual(self.ctrl.session.state, "running")

    def test_shortcut_respects_existing_commands(self):
        self.assertEqual(self.g.SLASH_LOOTFLOW2, "/lf")
        for existing in ('SLASH_OTHER1 = "/Lf"', 'hash_SlashCmdList = {["/LF"]=true}'):
            self.login(before_login=existing)
            self.assertIsNone(self.g.SLASH_LOOTFLOW2)
            self.assertEqual(self.g.SLASH_LOOTFLOW1, "/lootflow")
            self.g.SlashCmdList.LOOTFLOW("help")
            self.assertIn("/lootflow help", self.g.DEFAULT_CHAT_FRAME.last)
            self.g.SlashCmdList.LOOTFLOW("minimap")  # missing map is harmless
            self.g.SlashCmdList.LOOTFLOW("hide")
            self.assertFalse(self.p.frame.shown)

    def test_minimap_clicks_and_tooltip(self):
        self.login(before_login=self.MAP)
        self.enter()
        b = self.ctrl.minimap
        self.assertEqual(b.icon.icon, r"Interface\AddOns\LootFlow\Media\Brilliant.tga")
        self.assertIsNone(b.icon.tint)
        self.assertEqual((b.icon.w, b.icon.h), (22, 22))
        self.assertEqual(b.clicks[2], "RightButtonUp")
        b.Fire(b, "OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual(tip.title.text, "LootFlow  ·  Hourly")
        self.assertEqual(tip.rows[2].left.text, "Sunken Temple  ·  Inside")
        self.assertEqual((tip.rows[4].left.text, tip.rows[4].right.text), ("Last 24 hours", "1 entry"))
        self.assertEqual(tip.rows[7].left.text, "Drag to move")
        b.Fire(b, "OnClick", "LeftButton")
        self.assertFalse(tip.shown)
        b.Fire(b, "OnEnter")
        self.assertTrue(tip.shown)
        self.assertEqual(tip.meta.text, "4 remaining")
        self.assertFalse(self.p.frame.shown)
        b.Fire(b, "OnClick", "RightButton")
        self.assertTrue(self.ctrl.dashboard.frame.shown)
        self.assertFalse(self.p.frame.shown)
        b.Fire(b, "OnClick", "LeftButton")
        self.assertTrue(self.p.frame.shown)

    def test_minimap_follows_tracker_and_keeps_ticking_while_hidden(self):
        self.login(before_login=self.MAP)
        self.enter()
        self.enter(None)
        b, p = self.ctrl.minimap, self.p
        b.Fire(b, "OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.api.advance(17)
        p.Refresh(p)
        self.assertEqual((p.fields.nextEntry.text, tip.rows[2].right.text), ("59:43", "59:43"))
        p.ToggleVisibility(p)
        self.api.advance(1)
        tip.Fire(tip, "OnUpdate", 1)
        self.assertFalse(p.frame.shown)
        self.assertEqual(tip.rows[2].right.text, "59:42")
        self.api.advance(2)
        p.ToggleVisibility(p)
        self.assertEqual((p.fields.nextEntry.text, tip.rows[2].right.text), ("59:40", "59:40"))
        p.SetLayout(p, "bar")
        self.api.advance(1)
        p.frame.Fire(p.frame, "OnUpdate", 1)
        self.assertEqual((p.bar.data.nextEntry, tip.rows[2].right.text), ("59:39", "59:39"))

    def test_drawer_owns_icon_crop_and_button_position(self):
        self.login(before_login=self.MAP)
        b, m = self.ctrl.minimap, self.g.Minimap
        b.parent = self.g.UIParent
        b.icon.SetTexCoord(b.icon, .05, .95, .05, .95)
        b.x, b.y = 42, 18
        b.Fire(b, "OnShow")
        m.Fire(m, "OnSizeChanged")
        b.Fire(b, "OnDragStart")
        self.assertIsNone(b.scripts.OnUpdate)
        self.assertEqual((b.x, b.y), (42, 18))
        self.assertEqual(b.icon.coords[1], .05)
        b.Fire(b, "OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertFalse(any("Drag" in r.left.text for r in tip.rows.values() if r.shown))
        b.Fire(b, "OnClick", "LeftButton")
        self.assertFalse(self.p.frame.shown)
        b.parent = m
        b.Fire(b, "OnShow")
        self.assertLess(b.x, 0)

    def test_minimap_drag_and_visibility_recover(self):
        self.login(layout={"version": 1, "minimapAngle": "invalid"}, before_login=self.MAP)
        b = self.ctrl.minimap
        self.assertLess(b.x, 0)
        b.Fire(b, "OnDragStart")
        b.Fire(b, "OnUpdate")
        b.Fire(b, "OnDragStop")
        self.assertIsNone(b.scripts.OnUpdate)
        self.assertAlmostEqual(b.x, 75)
        self.assertAlmostEqual(b.y, 0)
        self.g.SlashCmdList.LOOTFLOW(" Minimap ")
        self.assertFalse(b.shown)
        db = self.g.LootFlowLayoutDB
        self.login(layout={"version": 1, "minimapAngle": db.minimapAngle,
                           "minimapHidden": db.minimapHidden}, before_login=self.MAP)
        self.assertFalse(self.ctrl.minimap.shown)
        self.g.SlashCmdList.LOOTFLOW("minimap")
        self.assertTrue(self.ctrl.minimap.shown)
        self.assertAlmostEqual(self.ctrl.minimap.x, 75)

    def test_square_map_resize_and_drag_interruption(self):
        self.login(before_login=self.MAP + 'function GetMinimapShape() return "SQUARE" end')
        b, m = self.ctrl.minimap, self.g.Minimap
        self.assertAlmostEqual(b.x, -75)
        m.SetSize(m, 200, 200)
        m.Fire(m, "OnSizeChanged")
        self.assertAlmostEqual(b.x, -105)
        b.Fire(b, "OnDragStart")
        self.g.SlashCmdList.LOOTFLOW("minimap")
        self.assertIsNone(b.scripts.OnUpdate)

    def test_small_pull_totals_use_copper_before_rounding(self):
        self.login(price=500)
        self.enter()
        click(self.p.play)
        self.api.emit("CHAT_MSG_MONEY", "You loot 3 Silver, 71 Copper")
        self.loot(1, "x11")
        self.loot(2, "x2")
        self.api.advance(90)
        click(self.p.play)
        # 371 copper + 13 x 500 = 6,871 copper. At 90 s, hourly is 274,840.
        self.assertEqual(plain(self.p.fields.total), "68s 71c")
        self.assertEqual(plain(self.p.fields.runGold), "68s 71c")
        self.assertEqual(plain(self.p.fields.rate), "27g 48s")
        self.assertEqual(plain(self.p.rows[1].price), "65s 00c")
        self.assertEqual(self.p.rows[1].count, 13)
        self.api.advance(60)
        self.p.Refresh(self.p)
        self.assertEqual(plain(self.p.fields.rate), "27g 48s")

    def test_unplaced_layouts_ignore_rightmost_panel_position(self):
        self.login(layout={"version": 1, "mode": "panel", "panel": {"x": 1300, "y": -80}})
        p = self.p
        click(p.layoutButton)
        click(self.p.layoutMenu.choices.bar)
        b = p.bar
        self.assertEqual((b.frame.anchor, b.frame.x, b.frame.y), ("TOP", 0, 32))
        click(b.editor.inline)
        click(b.editor.stacked)
        self.assertEqual((b.frame.anchor, b.frame.x, b.frame.y), ("TOP", 0, 32))
        self.assertIsNone(p.layout.bar)
        self.g.SlashCmdList.LOOTFLOW("compact")
        self.assertEqual((p.frame.anchor, p.frame.x, p.frame.y), ("RIGHT", -64, 0))
        self.assertIsNone(p.layout.compact)
        self.g.SlashCmdList.LOOTFLOW("panel")
        self.assertEqual((p.frame.anchor, p.frame.x, p.frame.y), ("CENTER", 1300, 80))
        self.g.SlashCmdList.LOOTFLOW("home")
        self.assertEqual((p.frame.anchor, p.frame.x, p.frame.y), ("RIGHT", -64, 0))

    def test_home_restores_only_active_position(self):
        self.login(layout={"version": 1, "mode": "bar", "bar": {"x": 123, "y": 456},
                           "compact": {"x": 250, "y": 0}})
        self.enter()
        b = self.p.bar
        self.assertEqual((b.frame.x, b.frame.y), (123, -456))
        click(b.play)
        b.Arrange(b, 1200)
        self.g.SlashCmdList.LOOTFLOW("hide")
        self.g.SlashCmdList.LOOTFLOW("home")
        self.assertTrue(b.frame.shown)
        self.assertEqual((b.frame.anchor, b.frame.w), ("TOP", 1200))
        self.assertIsNone(self.p.layout.bar)
        self.assertEqual(self.p.layout.compact.x, 250)
        self.assertEqual(b.play.hint, "Pause")

    def test_bar_actions_and_editors_share_the_running_session(self):
        self.enter()
        self.g.SlashCmdList.LOOTFLOW("bar")
        b = self.p.bar
        click(b.editor.inline)
        click(b.play)
        self.loot(1, "x4")
        self.api.advance(10)
        click(b.cells.loot)
        click(b.loot.rows[1])
        editor = self.ctrl.editor
        self.assertEqual(editor.item, 8170)
        editor.frame.Hide(editor.frame)
        click(b.cells.rate)
        self.assertTrue(editor.sessionPage and editor.frame.shown)
        editor.frame.Hide(editor.frame)
        click(b.reset)
        self.assertEqual(len(self.api.actions), 0)
        self.enter(None)
        click(b.reset)
        self.assertEqual(len(self.api.actions), 1)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.enter()
        self.assertEqual(plain(b.cells.run.value), "Run 2  00:00")
        self.assertEqual(plain(b.cells.session.value), "Session  00:10")
        self.g.SlashCmdList.LOOTFLOW("hide")
        self.loot(2)
        self.g.SlashCmdList.LOOTFLOW("")
        self.assertEqual(plain(b.cells.total.value), "Total  1g 25s")
        confirm(self.p, b.stop)
        self.assertEqual(self.ctrl.session.state, "stopped")

    def test_compact_controls_and_lockout_hover(self):
        self.enter()
        self.g.SlashCmdList.LOOTFLOW("Compact")
        c = self.p.compact
        self.assertTrue(c.frame.shown)
        self.assertFalse(self.p.full.shown)
        self.assertEqual(c.play.hint, "Start")
        click(c.play)
        self.loot(1, "x4")
        self.api.advance(10)
        c.frame.Fire(c.frame, "OnUpdate", 10)
        self.assertEqual((plain(c.total), c.time.text, c.runTime.text), ("1g 00s", "00:10", "00:10"))
        self.assertEqual((c.hourly.text, c.entries24h.text), ("Hour  4/5", "24h  1"))
        c.entries.Fire(c.entries, "OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual(tip.rows[2].right.text, "59:50")
        self.api.advance(1)
        c.frame.Fire(c.frame, "OnUpdate", 1)
        tip.Fire(tip, "OnUpdate", 1)
        self.assertEqual(tip.rows[2].right.text, "59:49")
        c.entries.Fire(c.entries, "OnLeave")
        self.assertFalse(tip.shown)
        click(c.reset)
        self.assertEqual(len(self.api.actions), 0)
        self.enter(None)
        self.assertEqual(c.runTime.text, "—")
        c.entries.Fire(c.entries, "OnEnter")
        self.assertEqual(tip.rows[2].right.text, "1:00:00")
        self.api.advance(1)
        c.frame.Fire(c.frame, "OnUpdate", 1)
        self.assertEqual((c.nextEntry, tip.rows[2].right.text), ("59:59","59:59"))
        c.entries.Fire(c.entries, "OnLeave")
        click(c.reset)
        self.assertEqual(len(self.api.actions), 1)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.enter()
        self.assertEqual((c.run.text, c.runTime.text, c.time.text), ("Run 2", "00:00", "00:12"))
        self.g.SlashCmdList.LOOTFLOW("hide")
        self.loot(2)
        self.g.SlashCmdList.LOOTFLOW("")
        self.assertTrue(c.frame.shown)
        self.assertEqual(plain(c.total), "1g 25s")
        self.g.SlashCmdList.LOOTFLOW("panel")
        self.assertEqual(plain(self.p.fields.total), "1g 25s")
        self.assertTrue(self.p.full.shown)

    def test_dashboard_shortcut_from_all_trackers(self):
        self.enter()
        p = self.p
        self.assertEqual(p.play.caption.text, "Start")
        click(p.play)
        for mode in ("panel", "compact", "bar"):
            self.g.SlashCmdList.LOOTFLOW(mode)
            owner = p if mode == "panel" else p[mode]
            shortcut = owner.dashboardButton
            self.assertEqual(shortcut.hint, "Open dashboard")
            self.assertEqual(shortcut.symbolIcon.symbol, "mark")
            size = 21 if mode == "panel" else 18
            self.assertEqual((shortcut.symbolIcon.w, shortcut.symbolIcon.h), (size, size))
            self.assertIsNone(shortcut.symbolIcon.tint)
            if mode == "bar":
                click(owner.settings)
                click(owner.editor.rows[1])
                self.assertFalse(owner.cells.zone.shown)
                self.assertTrue(shortcut.shown)
                self.assertLessEqual(shortcut.x + shortcut.w, owner.cells.rate.x)
            else:
                click(owner.layoutButton)
            click(shortcut)
            d = self.ctrl.dashboard
            self.assertTrue(d.frame.shown and d.graph.shown)
            mark, = [child for child in d.frame.children.values() if child.symbol == "mark"]
            self.assertEqual((mark.x, mark.y, mark.w, mark.h), (14, 15, 23, 23))
            self.assertIsNone(mark.tint)
            self.assertFalse(p.layoutMenu.shown)
            if mode == "bar":
                self.assertFalse(owner.editor.shown)
            self.assertEqual(self.ctrl.session.state, "running")
            self.assertEqual(p.layout.mode, mode)
            self.assertEqual(d.showTracker.caption.text, "Hide tracker")
            click(d.showTracker)
            self.assertTrue(d.frame.shown and d.graph.shown)
            self.assertFalse(p.frame.shown)
            self.assertTrue(p.layout.hidden)
            self.assertEqual(d.showTracker.caption.text, "Show tracker")
            click(d.showTracker)
            self.assertTrue(d.frame.shown and p.frame.shown)
            self.assertFalse(p.layout.hidden)
            self.assertEqual(d.showTracker.caption.text, "Hide tracker")
            self.assertEqual(p.layout.mode, mode)
            self.assertEqual(self.ctrl.session.state, "running")
            click(d.close)
        confirm(p, p.bar.stop)
        self.assertEqual(p.bar.play.hint, "Start")

    def test_shared_layout_menu(self):
        p = self.p
        for current, target in (("panel", "compact"), ("compact", "bar"), ("bar", "panel")):
            owner = p if current == "panel" else p[current]
            self.assertEqual(owner.layoutButton.symbolIcon.symbol, "tracker")
            click(owner.layoutButton)
            menu = p.layoutMenu
            self.assertTrue(menu.shown and menu.clamped)
            self.assertEqual([k for k, row in menu.choices.items() if row.check.shown], [current])
            click(menu.choices[target])
            self.assertFalse(menu.shown)
            self.assertEqual(p.layout.mode, target)
        click(p.layoutButton)
        click(p.layoutButton)
        self.assertFalse(menu.shown)
        click(p.layoutButton)
        self.g.IsMouseButtonDown = lambda key: key == "LeftButton"
        menu.IsMouseOver = lambda widget: False
        p.layoutButton.IsMouseOver = lambda widget: False
        menu.Fire(menu, "OnUpdate", .1)
        self.assertFalse(menu.shown)
        click(p.layoutButton)
        p.frame.Hide(p.frame)
        self.assertFalse(menu.shown)
        p.frame.Show(p.frame)
        click(p.layoutButton)
        click(menu.unlock)
        self.assertTrue(p.tools.box.shown and not menu.shown)
        click(p.tools.cancel)
        self.assertEqual(len(self.api.actions), 0)

    def test_compact_outdoor_and_stopped(self):
        self.enter(None)
        p = self.p
        p.layoutButton.Fire(p.layoutButton, "OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual(tip.title.text, "Switch tracker layout")
        click(p.layoutButton)
        click(self.p.layoutMenu.choices.compact)
        c = p.compact
        self.assertFalse(tip.shown)
        self.assertEqual((c.status.text, c.runTime.text), ("Idle", "—"))
        click(c.play)
        self.api.advance(120)
        self.loot(1)
        self.assertEqual((c.time.text, c.runTime.text), ("02:00", "—"))
        click(c.layoutButton)
        click(self.p.layoutMenu.choices.panel)
        confirm(p, p.stop)
        click(p.layoutButton)
        click(self.p.layoutMenu.choices.compact)
        self.assertEqual((c.status.text, plain(c.total)), ("Stopped", "25s 00c"))
        self.assertEqual(len(self.api.actions), 0)

    def test_loot_hover_link_and_click(self):
        self.enter()
        click(self.p.play)
        self.loot(1, "x12")
        row, tip = self.p.rows[1], self.g.GameTooltip
        row.Fire(row, "OnEnter")
        self.assertEqual(tip.link, "item:8170:::::::::")
        self.assertEqual(tip.left, "LootFlow  x12")
        self.assertEqual(tip.side, "ANCHOR_RIGHT")
        self.p.Refresh(self.p)
        self.assertEqual(tip.calls, 1)
        self.loot(2)
        self.assertEqual(tip.left, "LootFlow  x13")
        click(row)
        self.assertFalse(tip.visible)
        self.assertEqual(self.ctrl.editor.item, 8170)

    def test_missing_event_does_not_break_other_registrations(self):
        self.login(unavailable="LOOT_READY")
        self.assertIn("LOOT_READY", self.g.DEFAULT_CHAT_FRAME.last)
        click(self.p.play)
        self.api.emit("LOOT_OPENED")
        self.assertTrue(self.ctrl.windowOpen)
        self.api.emit("LOOT_CLOSED")
        self.assertIsNone(self.ctrl.windowOpen)
        self.loot(1)
        self.assertEqual(self.ctrl.session.total.vendor, 2500)

    def test_idle_hidden_and_stopped(self):
        self.assertIsNone(self.ctrl.session)
        self.assertEqual(self.p.fields.zone.text, "Swamp of Sorrows")
        self.assertEqual(self.g.SLASH_LOOTFLOW1, "/lootflow")
        self.loot(1)
        click(self.p.play)
        s = self.ctrl.session
        self.assertEqual(s.total.vendor, 0)
        self.assertEqual(len(s.runs), 0)
        click(self.p.hide)
        self.loot(2)
        self.api.advance(10)
        self.g.SlashCmdList.LOOTFLOW("")
        self.assertEqual(self.p.fields.time.text, "00:10")
        self.assertEqual(self.p.rows[1].title.text, "Rugged Leather")
        self.assertEqual(self.p.rows[1].icon.icon, 123)
        click(self.p.play)
        self.loot(3)
        click(self.p.play)
        self.loot(3)
        confirm(self.p, self.p.stop)
        self.loot(4)
        self.assertEqual(s.total.vendor, 2500)
        click(self.p.play)
        self.assertEqual(self.ctrl.session.total.vendor, 0)
        self.assertEqual(len(self.api.actions), 0)

    def test_confirmed_reset_only(self):
        self.enter()
        click(self.p.play)
        s = self.ctrl.session
        self.api.advance(60)
        click(self.p.reset)
        self.assertEqual(len(self.api.actions), 0)
        self.enter(None)
        self.api.advance(30)
        click(self.p.reset)
        self.assertEqual(len(self.api.actions), 1)
        self.api.emit("CHAT_MSG_SYSTEM", "Reset failed.")
        self.enter()
        self.assertEqual(len(s.runs), 1)
        self.assertEqual(self.p.fields.runTime.text, "01:00")
        self.assertEqual(self.p.fields.time.text, "01:30")
        self.enter(None)
        click(self.p.reset)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.assertEqual(len(s.runs), 1)
        self.enter()
        self.assertEqual(len(s.runs), 2)
        self.assertEqual(self.p.fields.runTime.text, "00:00")
        self.assertEqual(self.p.fields.hourly.text, "3 / 5")

    def test_acquisitions_and_unrelated_income(self):
        click(self.p.play)
        self.loot(1, "x15")
        self.loot(1, "x15")
        self.loot(2, "x20")
        for text in ("You create: ", "You receive item: ", "Someone receives loot: "):
            self.api.emit("CHAT_MSG_LOOT", text + LINK + ".")
        self.api.emit("CHAT_MSG_LOOT", "You receive loot: " + LINK + "x0.")
        self.api.emit("PLAYER_MONEY")
        self.api.emit("CHAT_MSG_MONEY", "You sold goods for 10 Gold")
        self.api.emit("CHAT_MSG_MONEY", "You loot 2 Gold 1 Silver 3 Copper")
        self.api.emit("CHAT_MSG_MONEY", "You loot 30 Silver (4 Silver deposited to guild bank)")
        self.api.emit("CHAT_MSG_MONEY", "You loot 5 Gold unknown")
        t = self.ctrl.session.total
        self.assertEqual(t.vendor, 87500)
        self.assertEqual(t.coins, 23103)
        self.assertEqual(plain(self.p.fields.total), "11g 06s")

    def test_async_price_across_exit(self):
        self.g.price = None
        self.enter()
        click(self.p.play)
        self.loot(10, "x2")
        self.loot(11)
        self.assertEqual(self.p.rows[1].price.text, "Pending")
        self.enter(None)
        self.g.price = 100
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8170, True)
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8170, True)
        self.assertEqual(self.ctrl.session.runs[1].vendor, 300)
        self.assertEqual(self.ctrl.session.total.pending, 0)
        self.assertEqual(self.p.rows[1].title.text, "Rugged Leather")

    def test_protected_chat_text_never_reaches_a_matcher(self):
        self.login(restricted=True)
        # Plain Lua strings still allow method calls. Fail if any of the
        # localized parsers tries to match our stand-in for protected text.
        self.c.lua.execute("""
            local match = string.match
            function string.match(text, ...)
                assert(not issecretvalue(text), "matched protected text")
                return match(text, ...)
            end
        """)
        self.api.emit("CHAT_MSG_SYSTEM", "opaque")
        self.enter()
        click(self.p.play)
        s = self.ctrl.session
        for event in ("CHAT_MSG_SYSTEM", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY"):
            self.api.emit(event, "opaque", *([None] * 9), 42)
        self.assertEqual((s.total.vendor, s.total.coins, len(s.runs)), (0, 0, 1))
        self.loot(42)
        self.api.emit("CHAT_MSG_MONEY", "You loot 2 Gold")
        self.assertEqual((s.total.vendor, s.total.coins), (2500, 20000))
        self.enter(None)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.enter()
        self.assertEqual(len(s.runs), 2)

    def test_protected_line_ids_use_local_keys_for_readable_messages(self):
        self.c.lua.execute("function issecretvalue(value) return value == 42 end")
        click(self.p.play)
        for line in (42, 42, 43, 43):
            self.loot(line)
            self.api.emit("CHAT_MSG_MONEY", "You loot 1 Silver", *([None] * 9), line)
        s = self.ctrl.session
        self.assertEqual((s.total.vendor, s.total.coins), (7500, 300))
        self.assertIsNone(s.events["CHAT_MSG_LOOT:42"])
        self.assertIsNone(s.events["CHAT_MSG_MONEY:42"])

    def test_texture_coins_and_missing_line_ids(self):
        click(self.p.play)
        self.loot(None)
        self.loot(None)
        self.api.emit("CHAT_MSG_MONEY", r"You loot 2|TInterface\MoneyFrame\UI-GoldIcon:0|t")
        self.assertEqual(self.ctrl.session.total.vendor, 5000)
        self.assertEqual(self.ctrl.session.total.coins, 20000)

    def test_quality_links_and_malformed_chat(self):
        click(self.p.play)
        link = LINK.replace("|cffffffff", "|cnIQ1:")
        self.api.emit("CHAT_MSG_LOOT", f"You receive loot: {link}x35.")
        self.api.emit("CHAT_MSG_MONEY", "You loot 1 Gold, 2 Silver, 3 Copper")
        for invalid in [link.replace("8170:", "8170junk:"), link + "x" + "9" * 100,
                        link.replace("8170", "9999999999999"), "|Hcurrency:42|h[Token]|h"]:
            self.api.emit("CHAT_MSG_LOOT", f"You receive loot: {invalid}.")
        self.api.emit("CHAT_MSG_MONEY", "You loot " + "9" * 100 + " Gold")
        s = self.ctrl.session
        self.assertEqual(len(s.batches), 1)
        self.assertEqual(s.total.vendor, 87500)
        self.assertEqual(s.total.coins, 10203)

    def test_missed_item_notification_followed_by_same_drop(self):
        self.g.price = None
        self.enter()
        click(self.p.play)
        self.loot(1, "x15")
        self.enter("Maraudon")
        self.g.price = 2500
        self.loot(2, "x20")
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8170, True)
        s = self.ctrl.session
        self.assertEqual(s.total.pending, 0)
        self.assertEqual(s.total.vendor, 87500)
        self.assertEqual(s.runs[1].vendor, 37500)
        self.assertEqual(s.current.vendor, 50000)

    def test_inspection_retries_pending_but_never_changes_stopped_totals(self):
        self.g.price = None
        click(self.p.play)
        self.loot(1)
        self.g.price = 500
        click(self.p.rows[1])
        self.assertEqual(self.ctrl.session.total.vendor, 500)
        self.assertEqual(self.ctrl.session.total.pending, 0)
        self.ctrl.options["items"][8170] = None
        self.g.price = None
        self.loot(2)
        confirm(self.p, self.p.stop)
        self.g.price = 1000
        click(self.p.rows[1])
        self.assertEqual(self.ctrl.session.total.vendor, 500)
        self.assertEqual(self.ctrl.session.total.pending, 1)

    def test_localized_format_and_legacy_api(self):
        self.g.LOOT_ITEM_SELF_MULTIPLE = "Beute (%2$d): %1$s."
        self.g.SILVER_AMOUNT = "%d Silber"
        self.g.GetItemInfo = self.g.C_Item.GetItemInfo
        self.g.C_Item = None
        self.ctrl.messages = self.c.addon.ClientMessages()
        click(self.p.play)
        self.api.emit("CHAT_MSG_LOOT", "Beute (3): " + LINK + ".")
        self.api.emit("CHAT_MSG_MONEY", "You loot 42 Silber")
        self.assertEqual(self.ctrl.session.total.vendor, 7500)
        self.assertEqual(self.ctrl.session.total.coins, 4200)
