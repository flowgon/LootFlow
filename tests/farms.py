import unittest

from integration import ClientFixture
from panel import click, confirm, plain
from recovery import plain_data


class Farms(ClientFixture, unittest.TestCase):
    def plans(self, mode="panel", count=2):
        routes = [dict(name=f"Order {i}", bosses="Alpha, Beta") for i in range(1, count+1)]
        profile = dict(place="Maraudon", name="Four bosses", routes=routes, default=True, defaultRoute="Order 1")
        self.login(history=dict(version=1, period=0, sessions=[], profiles=[profile]),
                   layout=dict(version=1, mode=mode))

    def test_farm_hover_tracks_resized_header_in_both_layouts(self):
        for mode, widths in [("panel", (300, 480, 320, 300)), ("compact", (250, 400, 266, 250))]:
            self.plans(mode)
            self.enter("Maraudon")
            p = self.p
            header = p if mode == "panel" else p.compact
            neighbor = p.layoutButton if mode == "panel" else header.nextRun
            zone = p.fields.zone if mode == "panel" else header.zone
            click(header.play)
            click(header.play)
            for width in widths:
                p.layout.geometry = self.c.lua.table_from({mode: {"width": width}}, recursive=True)
                p.ApplyGeometry(p)
                b = header.profile
                self.assertTrue(b.shown)
                self.assertGreaterEqual(header.dashboardButton.x, 14)
                self.assertLessEqual(header.dashboardButton.x + header.dashboardButton.w, b.x)
                self.assertEqual(zone.x, b.x)
                self.assertEqual((b.hoverFill.all.w, b.hoverFill.all.h), (b.w, b.h))
                self.assertLess(b.x + b.w, neighbor.x)
                self.assertEqual(zone.w + 16, b.w)
                b.Fire(b, "OnEnter")
                self.assertTrue(self.c.addon.Graphite.tooltip.shown)
                b.Fire(b, "OnLeave")

    def drag_header_button(self, button, frame, x):
        self.assertEqual(button.drag, "LeftButton")
        button.Fire(button, "OnMouseDown", "LeftButton")
        button.Fire(button, "OnDragStart", "LeftButton")
        self.assertTrue(frame.moving)
        frame.center = x
        frame.Fire(frame, "OnUpdate", 1)
        button.Fire(button, "OnMouseUp", "LeftButton")
        button.Fire(button, "OnDragStop", "LeftButton")
        self.assertFalse(frame.moving)
        click(button)  # Simulate a release click even if the client swallowed it.

    def test_tracker_header_drags_never_send_actions(self):
        for mode, keys in [("panel", ["dashboardButton", "profile", "layoutButton", "settings", "hide"]),
                           ("compact", ["dashboardButton", "profile", "nextRun", "play", "reset", "layoutButton"])]:
            self.plans(mode)
            self.enter("Maraudon")
            p = self.p
            header = p if mode=="panel" else p.compact
            if mode=="compact":
                self.assertFalse(header.nextRun.mouse)
            click(header.play)
            if mode=="compact":
                self.assertTrue(header.nextRun.mouse)
            sent = []
            p.dispatch = lambda *args: sent.append(args)
            p.layout.companion = self.c.lua.table(follow="below", x=8, y=-17)
            p.Refresh(p)
            for i, key in enumerate(keys):
                with self.subTest(mode=mode, key=key):
                    x = 660+i*40
                    self.drag_header_button(header[key], p.frame, x)
                    self.assertAlmostEqual(p.layout[mode].x, x-960/p.frame.scale)
                    self.assertTrue(p.frame.shown)
                    self.assertFalse(p.layoutMenu or p.confirmation or p.layout.hidden)
                    self.assertEqual(sent, [])
                    self.assertEqual(p.companion.anchor, "TOPLEFT")
                    self.assertEqual(p.companion.relative, "BOTTOMLEFT")
                    self.assertEqual(plain_data(p.layout.companion), {"follow": "below", "x": 8, "y": -17})
            self.assertEqual(p.session.state, "running")
            header.profile.Fire(header.profile, "OnMouseDown", "LeftButton")
            click(header.profile)
            self.assertEqual(sent, [("profile", None)])
            header.layoutButton.Fire(header.layoutButton, "OnMouseDown", "LeftButton")
            click(header.layoutButton)
            self.assertTrue(p.layoutMenu.shown)

    def test_header_drag_dismisses_picker_menus_tips_and_confirmation(self):
        self.plans()
        self.enter("Maraudon")
        p, route = self.p, self.p.companion
        click(p.play)
        click(p.profile)
        click(p.layoutButton)
        click(route.layoutButton)
        self.assertTrue(self.ctrl.picker.shown and p.layoutMenu.shown and route.menu.shown)
        p.profile.Fire(p.profile, "OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertTrue(tip.shown)
        self.drag_header_button(p.profile, p.frame, 480)
        self.assertFalse(tip.shown or p.layoutMenu.shown or route.menu.shown or self.ctrl.picker.shown)
        self.assertIsNone(p.frame.farmPicker)
        click(p.nextRun)
        self.assertTrue(p.confirmation.shown)
        for button in (route.layoutButton, route.hideButton):
            self.drag_header_button(button, route, 760)
            self.assertFalse(p.confirmation or route.menu.shown or p.layout.hideRoute)
            self.assertTrue(route.shown)
            self.assertEqual(route.anchor, "CENTER")
            self.assertAlmostEqual(p.layout.companion.x, 760-960/route.scale)
        route.layoutButton.Fire(route.layoutButton, "OnMouseDown", "LeftButton")
        click(route.layoutButton)
        self.assertTrue(route.menu.shown)
        route.hideButton.Fire(route.hideButton, "OnMouseDown", "LeftButton")
        click(route.hideButton)
        self.assertFalse(route.shown or route.menu.shown)

    def test_compact_clear_drag_and_interrupted_movement(self):
        self.plans("compact")
        self.enter("Maraudon")
        p = self.p
        click(p.compact.play)
        self.loot(1)
        p.Send(p, "stop")
        b = p.compact.clear
        self.assertTrue(b.shown)
        self.drag_header_button(b, p.frame, 500)
        self.assertEqual(p.session.state, "stopped")
        before = plain_data(p.layout.compact)
        b.Fire(b, "OnMouseDown", "LeftButton")
        b.Fire(b, "OnDragStart")
        p.frame.center = 820
        p.frame.Hide(p.frame)
        b.Fire(b, "OnHide")
        b.Fire(b, "OnDragStop")
        self.assertFalse(p.frame.moving)
        self.assertEqual(plain_data(p.layout.compact), before)
        p.frame.Show(p.frame)
        b.Fire(b, "OnMouseDown", "LeftButton")
        click(b)
        self.assertIsNone(p.session)

    def test_unlock_header_icon_drag_stays_in_preview(self):
        self.c.lua.execute("mx=100; function GetCursorPosition() return mx,200 end")
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        b = t.covers.companion.layout
        b.Fire(b, "OnMouseDown", "LeftButton")
        b.Fire(b, "OnDragStart")
        self.g.mx = 260
        t.cover.Fire(t.cover, "OnUpdate", .01)
        b.Fire(b, "OnDragStop")
        click(b)
        self.assertIsNotNone(t.work.companion.x)
        self.assertFalse(t.editor.shown)
        b.Fire(b, "OnMouseDown", "LeftButton")
        click(b)
        self.assertTrue(t.editor.shown and t.routeControls.shown)
        click(t.cancel)
        self.assertIsNone(self.p.layout.companion)

    def test_dashboard_sits_above_dialogs_below_its_menus(self):
        self.plans()
        self.g.SlashCmdList.LOOTFLOW("farms")
        d = self.ctrl.dashboard
        self.assertEqual(d.frame.strata, "FULLSCREEN")
        click(d.controls.period)
        self.assertTrue(d.menu.shown)
        self.assertEqual(d.menu.strata, "FULLSCREEN_DIALOG")

    def test_quick_start_all_layouts_one_time_and_default(self):
        for mode in ("panel", "compact", "bar"):
            self.plans(mode)
            self.enter("Maraudon")
            anchor = self.p.bar.cells.zone if mode == "bar" else (
                self.p.compact.profile if mode == "compact" else self.p.profile)
            click(anchor)
            f = self.ctrl.picker
            self.assertTrue(f.rows[3].line.shown)
            row = f.rows[4]
            row.Fire(row, "OnEnter")
            tip = self.c.addon.Graphite.tooltip
            self.assertIn("Alpha", plain(tip.rows[2].left))
            self.assertIn("Beta", plain(tip.rows[3].left))
            click(row.star)
            self.assertIsNone(self.ctrl.session)
            click(f.rows[2].use)
            self.assertEqual(self.ctrl.session.profile, 1)
            self.assertIsNone(self.ctrl.session.route)
            self.loot(1)
            self.ctrl.Action(self.ctrl, "stop")
            click(self.p.play if mode == "panel" else self.p[mode].play)
            self.assertEqual(self.ctrl.session.route.name, "Order 2")
            self.assertEqual(len(self.g.LootFlowEntriesDB.entries), 1)

    def test_switch_while_paused_then_recover_and_preserve_history(self):
        self.plans()
        self.enter("Maraudon")
        click(self.p.play)
        self.api.advance(10)
        click(self.p.play)
        click(self.p.profile)
        click(self.ctrl.picker.rows[4].use)
        s = self.ctrl.session
        self.assertEqual((s.state, s.total.clock.Elapsed(s.total.clock)), ("paused", 10))
        self.assertEqual(len(s.runs), 1)
        self.api.emit("PLAYER_LOGOUT")
        self.login(history=plain_data(self.g.LootFlowHistoryDB), saved=plain_data(self.g.LootFlowSessionDB),
                   links=plain_data(self.g.LootFlowItemLinksDB))
        self.enter("Maraudon")
        self.assertEqual(self.ctrl.session.route.name, "Order 2")
        click(self.p.play)
        self.finish()
        self.assertEqual(self.g.LootFlowHistoryDB.sessions[1].route.name, "Order 2")

    def test_lock_on_first_activity_even_with_picker_open_and_after_split(self):
        for event in ("coins", "kills", "boss", "pending"):
            self.plans()
            self.enter("Maraudon")
            click(self.p.play)
            click(self.p.profile)
            f,s = self.ctrl.picker,self.ctrl.session
            if event == "boss":
                self.api.emit("BOSS_KILL", 1, "Beta")
            elif event == "pending":
                self.g.price = None
                self.loot(1)
                self.assertEqual(len(s.batches), 1)
            else:
                s.Record(s, "first", event, 1)
            click(f.rows[1].use)
            self.assertTrue(f.locked)
            self.assertEqual((s.profile, s.route.name), (1, "Order 1"))
            click(f.close)
            confirm(self.p, self.p.nextRun)
            click(self.p.profile)
            self.assertTrue(f.locked)
            self.assertFalse(f.rows[1].use.shown)

    def test_broken_optional_routes_leave_history_and_farms_available(self):
        self.plans()
        history = plain_data(self.g.LootFlowHistoryDB)
        history["profiles"][1]["routes"][1]["bosses"] = "|r"
        self.login(history=history)
        self.enter("Maraudon")
        click(self.p.profile)
        f = self.ctrl.picker
        self.assertFalse(f.rows[3].shown)
        click(f.rows[2].use)
        self.assertEqual(self.ctrl.session.profile, 1)
        self.assertIsNone(self.ctrl.session.route)
        self.finish()
        self.assertEqual(self.g.LootFlowHistoryDB.profiles[1].routes[1].bosses, "|r")
        self.assertEqual(self.g.LootFlowHistoryDB.sessions[1].profile, 1)

    def test_prompt_direct_start_defaults_and_decline(self):
        self.plans()
        self.ctrl.options.askStart = True
        self.enter("Maraudon")
        prompt = self.ctrl.prompt
        click(prompt.choose)
        picker = self.ctrl.picker
        click(picker.rows[4].star)
        self.assertEqual(prompt.plan.route.name, "Order 2")
        click(prompt.later)
        click(picker.rows[1].use)
        self.assertIsNone(self.ctrl.session)
        self.enter(None)
        self.enter("Maraudon")
        click(prompt.choose)
        click(picker.rows[3].use)
        self.assertEqual(self.ctrl.session.route.name, "Order 1")
        self.assertFalse(prompt.shown)
        self.assertFalse(picker.shown)

    def test_entry_choice_hidden_tracker_and_stale_zone(self):
        self.plans()
        self.ctrl.options.askStart = True
        click(self.p.hide)
        self.enter("Maraudon")
        f = self.ctrl.prompt
        self.assertEqual(f.plan.route.name, "Order 1")
        click(f.choose)
        click(self.ctrl.picker.rows[4])
        self.assertEqual(f.plan.route.name, "Order 2")
        self.assertIsNone(self.ctrl.session)
        click(f.start)
        self.assertEqual(self.ctrl.session.route.name, "Order 2")
        self.assertFalse(self.p.frame.shown)
        self.plans()
        self.ctrl.options.askStart = True
        self.enter("Maraudon")
        click(self.ctrl.prompt.choose)
        self.g.dungeon = "Elsewhere"
        click(self.ctrl.picker.rows[4].use)
        self.assertIsNone(self.ctrl.session)
        self.assertIsNone(self.ctrl.nextPlan)

    def test_automatic_entry_and_default_survive_manual_choice(self):
        self.plans()
        self.ctrl.options.autoStart = self.ctrl.options.askStart = True
        self.enter("Maraudon")
        self.assertIsNone(self.ctrl.prompt)
        self.assertEqual(self.ctrl.session.route.name, "Order 1")
        click(self.p.profile)
        click(self.ctrl.picker.rows[1].use)
        self.assertEqual(self.ctrl.session.profile, 0)
        self.assertIsNone(self.ctrl.session.route)
        self.finish()
        self.enter(None)
        self.enter("Maraudon")
        self.assertEqual(self.ctrl.session.route.name, "Order 1")

    def builder(self, count=2):
        self.plans(count=count)
        self.enter("Maraudon")
        s = self.open()
        click(s.tabs["Manage farms"])
        click(s.manage.rows[2].routes)
        return s.manage.routes

    def test_create_preview_scroll_and_delete_route(self):
        f = self.builder(count=7)
        e = f.builder
        click(f.new)
        click(e.add)
        click(e.picker.rows[2])
        click(e.add)
        click(e.picker.rows[5])
        for name in ("Bad|r", "Order 1", "Return"):
            e.name.SetText(e.name, name)
            click(e.save)
        self.assertEqual(len(f.profile.routes), 8)
        self.assertEqual(f.rows[7].route.bosses, "Landslide, Princess Theradras")
        click(f.done)
        click(self.p.profile)
        picker = self.ctrl.picker
        for _ in range(10):
            picker.Fire(picker,"OnMouseWheel",-1)
        self.assertEqual(picker.rows[5].plan.route.name, "Return")
        click(picker.rows[5].use)
        click(self.ctrl.dashboard.farms.manage.rows[2].routes)
        f.Fire(f,"OnMouseWheel",-1)
        click(f.rows[7].remove)
        self.assertEqual(len(f.profile.routes), 8)
        click(f.rows[7].remove)
        self.assertEqual(len(f.profile.routes), 7)
        self.assertEqual(self.ctrl.session.route.name, "Return")

    def test_catalogue_display_ids_and_large_dungeons(self):
        db = self.g.LootFlowHistoryDB
        catalog = self.c.addon.RouteBosses
        maps = [33,34,36,43,47,48,70,90,109,129,189,209,229,230,289,329,349,389,429,
                2959,2970,2974,2994,2998,2999,3001,3039,3065]
        for m in maps:
            rows = catalog(db, "", m)
            self.assertGreater(len(rows), 0)
            self.assertTrue(all(b.display > 0 for b in rows.values()))
            self.assertEqual(len({b.name for b in rows.values()}), len(rows))
        for name in ("The Deadmines", "Hall of Thanes", "Shaper's Terrace", "The Stockade"):
            self.assertGreater(len(catalog(db, name)), 0)
        f = self.builder()
        f.profile.place = "Blackrock Depths"
        click(f.new)
        e = f.builder
        click(e.all)
        self.assertGreater(len(e.steps), 16)
        e.name.SetText(e.name, "All")
        click(e.save)
        self.assertEqual(len(f.profile.routes[3].steps), len(e.catalog))

    def test_registered_and_additional_encounters_share_one_picker(self):
        self.c.lua.execute('function GetRealZoneText(id) if id==349 then return "Example" end end')
        api=self.c.addon
        db=self.c.lua.eval("""{sessions={{runs={{stats={key="party:Example:1",
                              bosses={[426]="Localized", [9000]="Extra boss"}}}}}}}""")
        rows=api.RouteBosses(db,"Example",api.RouteMap("Example"))
        self.assertEqual(len(rows),10)
        self.assertEqual(sum(b.id==426 for b in rows.values()),1)
        self.assertIn("Extra boss",[b.name for b in rows.values()])

    def test_catalogue_drag_arrows_remove_undo_and_cancel(self):
        f = self.builder()
        self.c.lua.execute("function SetPortraitTextureFromCreatureDisplayID(t,id) t.display=id end")
        click(f.new)
        e = f.builder
        self.assertTrue(e.all.shown)
        click(e.all)
        self.assertFalse(e.all.shown)
        self.assertEqual(len(e.steps), 9)
        self.assertEqual(e.rows[2].icon.display, 12293)
        self.assertEqual(e.steps[4].name, "Meshlok the Harvester")
        for i in range(1,5):
            e.rows[i].IsMouseOver = self.c.lua.eval("function() return " + str(i == 4).lower() + " end")
        e.rows[2].Fire(e.rows[2], "OnDragStart")
        e.Fire(e, "OnUpdate", 0.1)
        self.assertTrue(e.rows[4].marker.shown)
        e.rows[2].Fire(e.rows[2], "OnDragStop")
        self.assertEqual(e.steps[4].id, 426)
        click(e.up)
        self.assertEqual(e.steps[3].id, 426)
        click(e.down)
        click(e.remove)
        self.assertEqual(len(e.steps), 8)
        click(e.undo)
        self.assertEqual(e.steps[4].id, 426)
        e.rows[1].Fire(e.rows[1],"OnMouseWheel",-1)
        self.assertEqual(e.offset,1)
        click(e.cancel)
        self.assertEqual(len(f.profile.routes),2)

    def test_bag_assignment_stale_click_and_slot_identity(self):
        f = self.builder()
        self.c.lua.execute("""
            bag={111,222,333,111}
            C_Container={
                GetContainerNumSlots=function(b) return b==4 and #bag or 0 end,
                GetContainerItemID=function(_,i) return bag[i] end
            }
            function C_Item.GetItemInfoInstant(id)
                return id,nil,nil,id==222 and "INVTYPE_HEAD" or "INVTYPE_TRINKET",id+100
            end
            function C_Item.GetItemInfo(id) return "Test "..id end
            function GetInventoryItemID(_,slot) return 400+slot end
            function EquipItemByName() error("unexpected equipment change") end
        """)
        click(f.new)
        e = f.builder
        click(e.all)
        click(e.detail[14].change)
        p = e.picker
        self.assertEqual(len(p["items"]),4)
        click(p.rows[3])
        self.assertFalse(p.shown)
        self.assertEqual(e.steps[1][14],111)
        self.assertIsNone(e.steps[1][13])
        click(e.detail[13].change)
        click(p.rows[3])
        self.assertTrue(p.shown)
        self.g.bag[3]=222
        click(p.rows[4])
        self.assertIsNone(e.steps[1][13])
        click(p.close)
        click(e.down)
        self.assertEqual(e.steps[2][14],111)
        click(e.detail.use)
        self.assertEqual((e.steps[2][13],e.steps[2][14]),(413,414))
        click(e.detail[13].clear)
        self.assertIsNone(e.steps[2][13])
        click(e.undo)
        click(e.up)
        e.name.SetText(e.name,"My plan")
        click(e.preview)
        self.assertIn("Test 413",plain(self.c.addon.Graphite.tooltip.rows[12].left))
        click(e.save)
        self.assertEqual(f.profile.routes[3].steps[1][14],414)

    def test_worn_trinkets_stay_pinned_and_fill_only_requested_slot(self):
        f = self.builder()
        self.c.lua.execute("""
            function GetInventoryItemID(_,slot) return 400+slot end
            C_Container={
                GetContainerNumSlots=function(b) return b==0 and 9 or 0 end,
                GetContainerItemID=function(_,i) return i==1 and 413 or 100+i end
            }
            function C_Item.GetItemInfoInstant(id) return id,nil,nil,"INVTYPE_TRINKET",id+100 end
            function C_Item.GetItemInfo(id) return "Test "..id end
        """)
        click(f.new)
        e = f.builder
        click(e.all)
        click(e.detail[13].change)
        p = e.picker
        self.assertEqual(len(p["items"]), 10)
        self.assertEqual(plain(p.rows[1].extra), "Equipped · 13")
        self.assertEqual(plain(p.rows[2].extra), "Equipped · 14")
        self.assertEqual(p.rows[1].icon.icon, 513)
        p.Fire(p, "OnMouseWheel", -1)
        self.assertEqual([p.rows[i].entry.id for i in (1,2,3)], [413,414,103])
        click(p.rows[2])
        self.assertEqual(e.steps[1][13], 414)
        self.assertIsNone(e.steps[1][14])
        click(e.detail[14].change)
        click(p.rows[2])
        self.assertTrue(p.shown)
        click(p.rows[1])
        self.assertEqual((e.steps[1][13], e.steps[1][14]), (414,413))
        click(e.undo)
        self.assertIsNone(e.steps[1][14])

    def test_equipment_without_bags_rechecked_and_boss_picker_reset(self):
        f = self.builder()
        self.c.lua.execute("""
            worn=123
            function GetInventoryItemID(_,slot) if slot==14 then return worn end end
            C_Container=nil
        """)
        click(f.new)
        e = f.builder
        click(e.add)
        p = e.picker
        click(p.rows[1])
        click(e.detail[13].change)
        self.assertEqual(p.rows[1].entry.id, 123)
        self.g.worn = 456
        click(p.rows[1])
        self.assertTrue(p.shown)
        self.assertIsNone(e.steps[1][13])
        self.assertEqual(p.rows[1].entry.id, 456)
        click(p.rows[1])
        self.assertEqual(e.steps[1][13], 456)
        click(e.add)
        self.assertEqual(p.pinned, 0)
        self.assertFalse(p.rows[1].line.shown)
        self.assertEqual(plain(p.rows[1].extra), "+")

    def test_edit_legacy_route_and_preserve_running_snapshot_on_reload(self):
        f = self.builder()
        f.profile.routes[1].opening="An old note"
        e = f.builder
        click(f.rows[1].edit)
        e.name.SetText(e.name,"Updated")
        click(e.save)
        self.assertEqual(f.profile.defaultRoute,"Updated")
        self.assertEqual(f.profile.routes[1].opening,"An old note")
        click(f.done)
        click(self.p.play)
        self.assertEqual(self.ctrl.session.route.name,"Updated")
        click(self.ctrl.dashboard.farms.manage.rows[2].routes)
        click(f.rows[1].edit)
        self.c.lua.execute("function GetInventoryItemID(_,slot) return 100+slot end")
        click(e.detail.use)
        click(e.save)
        self.assertIsNone(self.ctrl.session.route.steps[1][13])
        self.api.emit("PLAYER_LOGOUT")
        self.login(history=plain_data(self.g.LootFlowHistoryDB), saved=plain_data(self.g.LootFlowSessionDB),
                   links=plain_data(self.g.LootFlowItemLinksDB))
        self.enter("Maraudon")
        self.assertIsNone(self.ctrl.session.route.steps[1][13])
        self.assertEqual(self.g.LootFlowHistoryDB.profiles[1].routes[1].steps[1][13],113)

    def test_unrecognized_steps_preserved(self):
        f = self.builder()
        for bad in ('{[1]={name="Alpha"},[3]={name="Beta"}}', '{{name="Alpha",other=true}}',
                    '{{name="Alpha",[13]=5,[14]=5}}', '{{name="Alpha",[14]=-1}}'):
            f.profile.routes[1].steps=self.c.lua.eval(bad)
            self.assertIsNone(self.c.addon.FarmRoutes(f.profile))
            self.assertIsNotNone(f.profile.routes[1].steps)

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
        click(self.ctrl.picker.rows[2].use)
        self.assertEqual(self.ctrl.session.profile, 1)
        click(self.p.profile)
        click(self.ctrl.picker.rows[1].use)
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
