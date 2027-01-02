"""Synthetic equipment only. Exercise the same entry and credit paths as the tracker."""
import unittest

from integration import ClientFixture
from panel import click
from recovery import plain_data


RIG = """
    combat,locked,dead,slotLock=false,false,false,false
    worn={[13]=11,[14]=66}
    function GetInventoryItemID(unit,n) return worn[n] end
    function IsInventoryItemLocked(n) return slotLock end
    function UnitAffectingCombat() return combat end
    function UnitIsDeadOrGhost() return dead end
    function UnitCastingInfo() return casting end
    function UnitChannelInfo() return channel end
    function InCombatLockdown() return locked end
    function GetCursorInfo() return cursor end
    function C_Item.GetItemInfo(id) return "Test "..id end
    function C_Item.GetItemInfoInstant(id) return id,4,0,"INVTYPE_TRINKET",123 end
    function item(id) return {itemID=id,stackCount=1,isBound=true,isLocked=false} end
    bag={item(22),item(33),item(44),item(55)}
    C_Container={
        GetContainerNumSlots=function(b) return b==0 and 8 or 0 end,
        GetContainerItemID=function(b,n) return bag[n] and bag[n].itemID end,
        GetContainerItemInfo=function(b,n) return bag[n] end
    }
    requests={}
    function C_Item.EquipItemByName(id,n)
        table.insert(requests,n.."="..id)
        assert(not combat and not locked and not dead and not cursor)
        if forbidden then error("forbidden") end
        if delay then return end
        for _,it in pairs(bag) do
            if it.itemID==id then it.itemID,worn[n]=worn[n],id return end
        end
        error("missing")
    end
"""


class Trinkets(ClientFixture, unittest.TestCase):
    def setup_route(self, enabled=True, unavailable=None):
        steps = [{"name": name, "id": encounter, 13: upper, 14: lower}
                 for encounter, name, upper, lower in [
                     (426, "Landslide", 11, 22), (429, "Princess Theradras", 33, 44),
                     (428, "Rotgrip", 55, 66), (427, "Tinkerer Gizlock", 11, 66)]]
        plan = dict(name="Four", steps=steps, bosses=", ".join(b["name"] for b in steps))
        profile = dict(place="Maraudon", name="Run", routes=[plan], default=True, defaultRoute="Four")
        history = dict(version=1, period=0, sessions=[], profiles=[profile])
        self.login(history=history, before_login=RIG, restricted=True, unavailable=unavailable)
        self.enter("Maraudon")
        self.g.SlashCmdList.LOOTFLOW("farms")
        farms = self.ctrl.dashboard.farms
        click(farms.tabs["Manage farms"])
        click(farms.manage.rows[2].routes)
        self.routes = farms.manage.routes
        click(self.routes.rows[1].edit)
        editor = self.routes.builder
        self.assertFalse(editor.enabledForRoute)
        if enabled:
            click(editor.auto)
        click(editor.save)
        self.assertEqual(self.requests(), [])

    def tick(self, dt=.4):
        self.api.advance(dt)
        timer = self.ctrl.gear.timer
        timer.Fire(timer, "OnUpdate", dt)

    def settle(self):
        for _ in range(5):
            self.tick()

    def requests(self):
        return list(self.g.requests.values())

    def start(self):
        click(self.p.play)
        self.settle()

    def pull(self):
        self.g.combat = self.g.locked = True
        self.api.emit("PLAYER_REGEN_DISABLED")

    def exit(self):
        self.g.combat = self.g.locked = False
        self.api.emit("PLAYER_REGEN_ENABLED")

    def credit(self, encounter=426, name="Landslide"):
        self.pull()
        self.api.emit("ENCOUNTER_END", encounter, name, 1, 5, 1)
        self.api.emit("BOSS_KILL", encounter, name)
        self.exit()

    def test_complete_run_delayed_lock_and_next_opening(self):
        self.setup_route()
        self.start()
        self.assertEqual(self.requests(), ["14=22"])
        self.pull()
        self.api.emit("BOSS_KILL", 426, "Landslide")
        self.tick()
        self.exit()
        self.g.locked = True
        self.tick()
        self.assertEqual(self.requests(), ["14=22"])
        self.g.locked = False
        self.tick()
        self.api.emit("PLAYER_EQUIPMENT_CHANGED", 13, True)
        self.tick()
        self.assertEqual(self.requests(), ["14=22", "13=33"])
        self.settle()
        for key, name in [(429, "Princess Theradras"), (428, "Rotgrip"), (427, "Tinkerer Gizlock")]:
            self.credit(key, name)
            self.settle()
        self.assertEqual(self.requests(), ["14=22", "13=33", "14=44", "13=55", "14=66", "13=11"])
        self.assertEqual(set(self.ctrl.session.current.bosses.keys()), {426, 429, 428, 427})
        self.assertEqual(len(self.ctrl.session.runs), 1)
        self.ctrl.Action(self.ctrl, "nextRun")
        self.settle()
        self.assertEqual(self.requests()[-1], "14=22")
        self.assertEqual(len(self.requests()), 7)

    def companion(self):
        self.p.Refresh(self.p)
        return self.p.companion

    def test_companion_cumulative_splits_queue_and_finish(self):
        self.setup_route()
        self.start()
        f = self.companion()
        self.assertTrue(f.shown)
        self.assertEqual((f.title.text, f.count.text, f.rows[1].time.text), ("Four", "0 / 4", "Next"))
        self.assertEqual(f.status.text, "Trinkets verified")
        self.api.advance(132)
        self.pull()
        self.api.emit("ENCOUNTER_END", 426, "Landslide", 1, 5, 1)
        self.api.advance(6)
        self.api.emit("BOSS_KILL", 426, "Landslide")
        self.assertIn("Queued", self.companion().status.text)
        self.assertEqual((f.rows[1].time.text, f.rows[2].time.text, f.clock.text), ("02:14", "Next", "02:20"))
        self.assertEqual(f["items"][13].name.text, "Test 33")
        self.exit()
        self.settle()
        self.assertEqual(self.companion().status.text, "Trinkets verified")
        click(self.p.play)
        self.api.advance(80)
        self.assertEqual(self.companion().phase.text, "PAUSED")
        self.assertEqual(f.clock.text, "02:22")
        click(self.p.play)
        self.api.advance(206)
        self.credit(429, "Princess Theradras")
        self.assertEqual(self.companion().rows[2].time.text, "05:48")
        self.settle()
        self.credit(428, "Rotgrip")
        self.settle()
        self.api.advance(.25)
        self.credit(427, "Tinkerer Gizlock")
        self.assertEqual(self.companion().status.text, "Route complete")
        self.assertEqual(f.count.text, "4 / 4")
        self.api.advance(10)
        self.assertEqual(self.companion().clock.text, "05:52")
        self.assertFalse(f["items"][13].shown)
        self.ctrl.Action(self.ctrl, "nextRun")
        self.assertEqual(self.companion().count.text, "0 / 4")
        self.assertEqual((f.clock.text, f.rows[1].time.text), ("00:00", "Next"))
        self.ctrl.Action(self.ctrl, "stop")
        self.assertFalse(self.companion().shown)

    def test_companion_hidden_switch_layout_deviations_and_manual_gear(self):
        self.setup_route(False)
        self.start()
        f = self.companion()
        self.assertEqual(f.status.text, "Auto-equip off")
        click(f.hideButton)
        self.assertFalse(f.shown)
        self.credit(999, "Extra")
        self.credit(429, "Princess Theradras")
        self.api.advance(4)
        click(self.p.layoutButton)
        self.assertEqual(self.p.layoutMenu.route.caption.text, "Show route")
        click(self.p.layoutMenu.route)
        self.assertTrue(f.shown)
        self.assertEqual([f.rows[i].time.text for i in range(1,4)], ["Skipped", "00:02", "Next"])
        self.assertEqual(f.count.text, "1 / 4")
        for mode in ("bar", "compact", "panel"):
            self.g.SlashCmdList.LOOTFLOW(mode)
            self.assertTrue(f.shown)
        self.g.SlashCmdList.LOOTFLOW("hide")
        self.assertFalse(f.shown)
        self.g.SlashCmdList.LOOTFLOW("panel")
        self.credit()
        self.assertEqual(self.companion().rows[1].time.text, "00:06")
        self.assertEqual(f.rows[3].time.text, "Next")
        self.assertEqual(f.count.text, "2 / 4")
        self.g.SlashCmdList.LOOTFLOW("route")
        self.assertFalse(f.shown)
        self.g.SlashCmdList.LOOTFLOW("route")
        self.enter(None)
        self.assertFalse(f.shown)
        self.enter("Maraudon")
        self.assertEqual(self.companion().count.text, "2 / 4")
        self.assertEqual(self.requests(), [])

    def test_companion_unlock_sample_cancel_save_and_reset(self):
        self.setup_route(False)
        self.start()
        f = self.companion()
        for save in (False, True):
            self.g.SlashCmdList.LOOTFLOW("unlock")
            t = self.p.tools
            self.assertFalse(f.shown)
            click(t.companion)
            self.assertTrue(t.covers.companion.shown and t.frames.companion.shown)
            self.assertEqual(t.frames.companion.rows[1].time.text, "02:14")
            self.assertIsNone(self.ctrl.session.current.bosses)
            click(t.widthMore)
            click(t.scaleMore)
            click(t.opacityLess)
            click(t.Right)
            click(t.save if save else t.cancel)
            self.assertTrue(f.shown)
            self.assertEqual(f.w, 290 if save else 280)
        self.assertIsNotNone(self.p.layout.companion.x)
        self.assertLess(f.body.alpha, 1)
        self.g.SlashCmdList.LOOTFLOW("unlock")
        click(t.companion)
        click(t.resetWide)
        click(t.save)
        self.assertIsNone(self.p.layout.companion)
        self.assertEqual(f.w, 280)
        self.assertEqual(self.requests(), [])

    def test_companion_long_route_scroll_and_follow(self):
        self.setup_route(False)
        self.start()
        steps = self.ctrl.session.route.steps
        for i in range(5, 16):
            steps[i] = self.c.lua.table(id=500+i, name="Step "+str(i))
        f = self.companion()
        f.Fire(f, "OnMouseWheel", -1)
        self.assertEqual(f.rows[1].name.text, "Princess Theradras")
        self.credit(512, "Step 12")
        self.assertEqual(self.companion().rows[4].time.text, "Next")
        self.assertEqual(f.rows[4].name.text, "Step 13")
        self.credit(515, "Step 15")
        self.assertIn("skipped", self.companion().status.text)
        self.assertEqual(f.count.text, "2 / 15")

    def test_companion_reload_unknown_time_and_invalid_data(self):
        self.setup_route(False)
        self.start()
        self.credit()
        self.api.emit("PLAYER_LOGOUT")
        links = plain_data(self.g.LootFlowItemLinksDB)
        self.assertEqual(links["statistics"][1]["splits"][426], 2)
        links["statistics"][1]["splits"][426] = 900
        self.login(history=plain_data(self.g.LootFlowHistoryDB), layout=plain_data(self.g.LootFlowLayoutDB),
                   saved=plain_data(self.g.LootFlowSessionDB), links=links, before_login=RIG)
        self.g.dungeon = "Maraudon"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        f = self.companion()
        self.assertEqual((f.count.text, f.rows[1].time.text), ("1 / 4", "—"))
        self.assertEqual(self.ctrl.unrecognizedStatistics[1].splits[426], 900)

    def test_companion_confirm_return_rebases_only_new_credits(self):
        self.setup_route(False)
        self.start()
        self.credit()
        self.api.advance(30)
        self.api.emit("PLAYER_LOGOUT")
        self.login(history=plain_data(self.g.LootFlowHistoryDB), layout=plain_data(self.g.LootFlowLayoutDB),
                   saved=plain_data(self.g.LootFlowSessionDB), links=plain_data(self.g.LootFlowItemLinksDB),
                   before_login=RIG)
        self.g.dungeon = "Maraudon"
        self.api.emit("PLAYER_ENTERING_WORLD", True, False)
        s = self.ctrl.session
        run = s.current
        self.ctrl.returning = self.c.lua.table(key=self.ctrl.instance, name="Maraudon", run=run,
                                           elapsed=run.clock.Elapsed(run.clock), coins=0, kills=0, batches=0, at=1)
        self.api.advance(25)
        self.credit()
        self.api.advance(10)
        self.credit(429, "Princess Theradras")
        self.ctrl.ConfirmReturn(self.ctrl, self.ctrl.instance)
        self.assertEqual(run.splits[426], 2)
        self.assertIsNone(run.splits[429])
        self.assertEqual((s.current.splits[426], s.current.splits[429]), (25,35))

    def test_default_off_and_character_consent(self):
        self.setup_route(False)
        self.start()
        self.credit()
        self.settle()
        self.assertEqual(self.requests(), [])
        self.setup_route()
        layout = plain_data(self.g.LootFlowLayoutDB)
        history = plain_data(self.g.LootFlowHistoryDB)
        for settings, expected in [(None, []), (layout, ["14=22"])]:
            self.login(history=history, layout=settings, before_login=RIG)
            self.enter("Maraudon")
            self.start()
            self.assertEqual(self.requests(), expected)

    def test_route_edit_on_another_character_requires_new_consent(self):
        self.setup_route()
        layout = plain_data(self.g.LootFlowLayoutDB)
        history = plain_data(self.g.LootFlowHistoryDB)
        history["profiles"][1]["routes"][1]["steps"][1][14] = 33
        self.login(history=history, layout=layout, before_login=RIG)
        self.enter("Maraudon")
        self.start()
        self.assertEqual(self.requests(), [])

    def test_off_route_failed_duplicate_skipped_and_late(self):
        self.setup_route()
        self.start()
        self.pull()
        self.api.emit("ENCOUNTER_END", 426, "Landslide", 1, 5, 0)
        self.api.emit("BOSS_KILL", 999, "Extra")
        self.exit()
        self.settle()
        self.assertEqual(self.requests(), ["14=22"])
        self.pull()
        self.exit()
        self.api.emit("BOSS_KILL", 429, "Princess Theradras")
        self.settle()
        self.assertEqual(self.requests(), ["14=22", "13=55", "14=66"])
        self.credit()
        self.credit(429, "Princess Theradras")
        self.settle()
        self.assertEqual(len(self.requests()), 3)
        self.assertEqual(set(self.ctrl.session.current.bosses.keys()), {426,429,999})

    def test_pause_resume_and_same_instance_never_replay_opening(self):
        self.setup_route()
        self.start()
        self.ctrl.Action(self.ctrl, "pause")
        self.ctrl.Action(self.ctrl, "resume")
        self.settle()
        self.assertEqual(self.requests(), ["14=22"])
        self.credit()
        self.ctrl.Action(self.ctrl, "pause")
        self.ctrl.Action(self.ctrl, "resume")
        self.settle()
        self.enter(None)
        self.enter("Maraudon")
        self.settle()
        self.assertEqual(self.requests(), ["14=22"])

    def test_fresh_entry_after_outdoor_pause(self):
        self.setup_route()
        self.start()
        self.credit()
        self.settle()
        self.ctrl.Action(self.ctrl, "pause")
        self.enter(None)
        self.ctrl.Action(self.ctrl, "resume")
        self.settle()
        self.assertEqual(self.requests(), ["14=22", "13=33", "14=44"])
        self.ctrl.generations["Maraudon"] = 1
        self.enter("Maraudon")
        self.settle()
        self.assertEqual(self.requests()[-2:], ["13=11", "14=22"])

    def test_missing_event_or_damaged_preferences_preserve_history(self):
        self.setup_route()
        layout = plain_data(self.g.LootFlowLayoutDB)
        history = plain_data(self.g.LootFlowHistoryDB)
        for missing in ("PLAYER_EQUIPMENT_CHANGED", None):
            if not missing:
                layout["trinketPlans"]["profiles"][1] = "unknown"
            self.login(history=history, layout=layout, before_login=RIG, unavailable=missing)
            self.enter("Maraudon")
            self.start()
            self.credit()
            self.settle()
            self.assertEqual(self.requests(), [])
            self.assertEqual(self.ctrl.session.current.bosses[426], "Landslide")
            if not missing:
                self.assertEqual(self.g.LootFlowLayoutDB.trinketPlans.profiles[1], "unknown")

    def recover_after_landslide(self):
        self.setup_route()
        self.start()
        self.credit()
        self.api.emit("PLAYER_LOGOUT")
        self.login(history=plain_data(self.g.LootFlowHistoryDB), layout=plain_data(self.g.LootFlowLayoutDB),
                   saved=plain_data(self.g.LootFlowSessionDB), links=plain_data(self.g.LootFlowItemLinksDB),
                   before_login=RIG)
        self.g.dungeon = "Maraudon"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.settle()
        self.assertEqual(self.requests(), [])
        self.assertEqual(self.ctrl.session.current.bosses[426], "Landslide")

        f = self.companion()
        self.assertEqual((f.rows[1].time.text, f.rows[2].time.text), ("00:02", "Next"))
        self.assertEqual(f.status.text, "Inactive after reload")

    def test_manual_override_and_explicit_disable(self):
        for event in ("manual", "off", "stop", "select", "death", "trade", "world"):
            with self.subTest(event=event):
                self.setup_route()
                self.start()
                self.credit()
                if event == "manual":
                    self.g.worn[14] = 77
                    self.api.emit("PLAYER_EQUIPMENT_CHANGED", 14, True)
                elif event == "off":
                    self.g.SlashCmdList.LOOTFLOW("gear off")
                    self.ctrl.Action(self.ctrl, "nextRun")
                elif event == "stop":
                    self.ctrl.Action(self.ctrl, "stop")
                elif event == "select":
                    self.ctrl.session.route = None
                else:
                    self.api.emit(dict(death="PLAYER_DEAD", trade="TRADE_SHOW",
                                       world="PLAYER_LEAVING_WORLD")[event])
                self.settle()
                self.assertEqual(self.requests(), ["14=22"])

    def test_preflight_both_slots_before_acting(self):
        for change in ("bag[3]=nil", "bag[3].isBound=false", "bag[3].isLocked=true",
                       "bag[3].isLocked='opaque'", "bag[5]=item(44)", "cursor='item'",
                       "casting='cast'", "channel='spell'", "slotLock=true", "dead=true",
                       "dungeon='Elsewhere'", "C_Container=nil", "C_Item.GetItemInfoInstant=nil",
                       "MerchantFrame={IsShown=function() return true end}"):
            with self.subTest(change=change):
                self.setup_route()
                self.start()
                self.credit()
                self.c.lua.execute(change)
                self.settle()
                self.assertEqual(self.requests(), ["14=22"])

    def test_partial_or_uncertain_never_retries_or_restores(self):
        for change in ("move", "combat", "timeout", "blocked", "manual", "error"):
            with self.subTest(change=change):
                self.setup_route()
                self.start()
                self.credit()
                self.g.delay = change == "timeout"
                self.g.forbidden = change == "error"
                self.tick()
                if change == "move":
                    self.c.lua.execute("bag[5],bag[3]=bag[3],nil")
                elif change == "combat":
                    self.pull()
                elif change == "timeout":
                    self.tick(4)
                elif change == "blocked":
                    self.api.emit("ADDON_ACTION_BLOCKED", "LootFlow")
                elif change == "manual":
                    self.g.worn[14] = 77
                self.settle()
                self.assertEqual(self.requests(), ["14=22", "13=33"])
                self.assertIn("Check both slots", self.g.DEFAULT_CHAT_FRAME.last)

    def test_resume_recovered_step_and_continue(self):
        self.recover_after_landslide()
        f = self.companion()
        self.assertTrue(f.once.shown and f.resume.shown)
        self.g.SlashCmdList.LOOTFLOW("gear")
        self.assertIn("Inactive after reload", self.g.DEFAULT_CHAT_FRAME.last)
        self.assertIn("Princess Theradras", self.g.DEFAULT_CHAT_FRAME.last)
        click(f.resume)
        self.assertEqual(f.status.text, "Checking trinkets")
        click(f.resume)
        click(f.once)
        self.settle()
        self.assertEqual(self.requests(), ["13=33", "14=44"])
        self.assertEqual(self.companion().status.text, "Trinkets verified")
        self.assertFalse(f.resume.shown or f.once.shown)
        self.credit(429, "Princess Theradras")
        self.settle()
        self.assertEqual(self.requests(), ["13=33", "14=44", "13=55", "14=66"])
        self.assertEqual(f.rows[1].time.text, "00:02")

    def test_once_with_consent_never_rearms(self):
        self.recover_after_landslide()
        f = self.companion()
        click(f.once)
        self.settle()
        self.assertEqual(self.requests(), ["13=33", "14=44"])
        self.credit(429, "Princess Theradras")
        self.settle()
        self.assertEqual(self.requests(), ["13=33", "14=44"])
        self.assertTrue(self.companion().resume.shown)
        click(f.resume)
        self.settle()
        self.assertEqual(self.requests()[-2:], ["13=55", "14=66"])

    def test_once_without_consent_only_equips_current_step(self):
        self.setup_route(False)
        self.start()
        f = self.companion()
        self.assertFalse(f.resume.shown)
        self.assertTrue(f.once.shown)
        click(f.resume)
        self.settle()
        self.assertEqual(self.requests(), [])
        click(f.once)
        self.assertEqual(f.status.text, "Equipping once")
        self.settle()
        self.assertEqual(self.requests(), ["14=22"])
        self.assertEqual(self.companion().status.text, "Auto-equip off")
        click(f.once)
        self.settle()
        self.assertEqual(self.requests(), ["14=22"])
        self.credit()
        self.settle()
        self.assertEqual(self.requests(), ["14=22"])
        click(self.companion().once)
        self.settle()
        self.assertEqual(self.requests(), ["14=22", "13=33", "14=44"])
        self.assertIsNone(self.g.LootFlowLayoutDB.trinketPlans)
        self.ctrl.Action(self.ctrl, "nextRun")
        self.settle()
        self.assertEqual(len(self.requests()), 3)

    def test_manual_override_resume_and_disable(self):
        self.setup_route()
        self.start()
        self.c.lua.execute("worn[14],bag[1].itemID=66,22")
        self.api.emit("PLAYER_EQUIPMENT_CHANGED", 14, True)
        f = self.companion()
        self.assertEqual(f.status.text, "Manual override")
        f.reason.Fire(f.reason, "OnEnter")
        self.assertIn("Manual", f.detail)
        f.reason.Fire(f.reason, "OnLeave")
        click(f.resume)
        self.settle()
        self.assertEqual(self.requests(), ["14=22", "14=22"])
        self.g.SlashCmdList.LOOTFLOW("gear off")
        self.assertEqual(self.companion().status.text, "Auto-equip off")
        self.assertFalse(f.resume.shown)
        self.assertTrue(f.once.shown)

    def test_inactive_buttons_ignore_stale_or_unsafe_clicks(self):
        self.recover_after_landslide()
        f = self.companion()
        for flag in ("combat", "locked", "dead", "cursor", "casting", "channel"):
            self.g[flag] = True
            for b in (f.once, f.resume):
                click(b)
            self.assertFalse(self.companion().once.enabled or f.resume.enabled)
            self.g[flag] = False if flag in ("combat", "locked", "dead") else None
            self.companion()
        self.ctrl.Action(self.ctrl, "pause")
        self.assertFalse(self.companion().once.shown or f.resume.shown)
        self.ctrl.Action(self.ctrl, "resume")
        self.companion()
        old = f.run
        self.credit(429, "Princess Theradras")
        for action in ("once", "resume"):
            self.ctrl.gear.Request(self.ctrl.gear, action, old, f.route, 2)
        self.settle()
        self.assertEqual(self.requests(), [])
        self.credit(427, "Tinkerer Gizlock")
        self.assertFalse(self.companion().once.shown or f.resume.shown)
        self.assertEqual(self.requests(), [])

    def test_click_preflight_and_interrupted_pair(self):
        self.recover_after_landslide()
        f = self.companion()
        self.g.bag[3].isBound = False
        click(f.once)
        self.assertEqual(f.status.text, "Equip once failed")
        self.assertIn("slot 14", f.detail)
        self.g.bag[3].isBound = True
        click(f.resume)
        self.c.lua.execute("bag[5],bag[3]=bag[3],nil")
        self.settle()
        self.assertEqual(self.requests(), [])
        self.assertEqual(self.companion().status.text, "Switching stopped")
        self.c.lua.execute("bag[5],bag[3]=nil,bag[5]")
        click(f.once)
        self.tick()
        self.pull()
        self.exit()
        self.settle()
        self.assertIn("Check slots", self.companion().status.text)
        self.assertFalse(f.once.shown or f.resume.shown)
        click(f.once)
        click(f.resume)
        self.assertEqual(self.requests(), ["13=33"])

    def test_companion_action_padding_and_borders_follow_width(self):
        self.recover_after_landslide()
        for width, scale in [(280, 100), (240, 80), (420, 120), (280, 100)]:
            self.p.layout.geometry = self.c.lua.table(companion=self.c.lua.table(width=width, scale=scale))
            f = self.companion()
            self.assertEqual((f.once.x, f.resume.x + f.resume.w), (12, width - 12))
            self.assertEqual(f.resume.x - f.once.x - f.once.w, 8)
            self.assertGreater(f.resume.w, f.once.w)
            for b in (f.once, f.resume):
                self.assertEqual(b.h, 32)
                self.assertEqual((b.caption.x, b.caption.w), (10, b.w - 20))
                self.assertFalse(b.caption.IsTruncated(b.caption))
                self.assertAlmostEqual(b.border.w, b.w, delta=1)
                edge = list(b.border.color.values())
                b.Fire(b, "OnEnter")
                self.assertNotEqual(list(b.border.color.values()), edge)
                b.Fire(b, "OnLeave")
                self.assertEqual(list(b.border.color.values()), edge)
        self.g.SlashCmdList.LOOTFLOW("gear off")
        self.assertFalse(self.companion().resume.shown)
        self.assertEqual(f.once.w, f.w - 24)
        self.assertEqual(self.requests(), [])

    def test_small_companion_buttons_and_unlock_are_separate(self):
        self.recover_after_landslide()
        self.p.layout.geometry = self.c.lua.table(companion=self.c.lua.table(width=240))
        f = self.companion()
        self.assertEqual(f.w, 240)
        self.assertLess(f.once.x + f.once.w, f.resume.x)
        self.assertLess(f.resume.y + f.resume.h, f.h)
        for b in (f.once, f.resume):
            self.assertFalse(b.caption.IsTruncated(b.caption))
            b.Fire(b, "OnEnter")
            b.Fire(b, "OnLeave")
        self.g.SlashCmdList.LOOTFLOW("unlock")
        click(self.p.tools.companion)
        sample = self.p.tools.frames.companion
        self.assertIsNone(sample.once or sample.resume)
        click(f.once)
        click(f.resume)
        click(self.p.tools.save)
        self.settle()
        self.assertEqual(self.requests(), [])
        self.assertEqual((self.p.frame.strata, f.strata), ("LOW", "LOW"))

    def test_reload_does_not_replay_pending_transition(self):
        self.recover_after_landslide()
        self.credit(429, "Princess Theradras")
        self.settle()
        self.assertEqual(self.requests(), [])
        self.assertEqual(self.companion().rows[3].time.text, "Next")

    def test_once_cannot_follow_a_step_change_during_mouse_press(self):
        self.setup_route(False)
        self.start()
        f = self.companion()
        f.once.Fire(f.once, "OnMouseDown")
        self.credit()
        click(self.companion().once)
        self.settle()
        self.assertEqual(self.requests(), [])

    def test_resume_rejects_replaced_route_or_lost_consent(self):
        self.recover_after_landslide()
        f = self.companion()
        self.g.LootFlowLayoutDB.trinketPlans.profiles[1] = None
        click(f.resume)
        self.settle()
        self.assertEqual(self.requests(), [])
        self.assertEqual(self.companion().status.text, "Auto-equip off")
        self.g.LootFlowHistoryDB.profiles[1].routes[1] = None
        click(f.once)
        self.settle()
        self.assertEqual(self.requests(), [])
        self.assertFalse(self.companion().once.shown or f.resume.shown)

    def choose_layout(self, key):
        f = self.companion()
        click(f.layoutButton)
        self.assertTrue(f.menu.shown)
        click(f.menu[key])
        self.assertFalse(f.menu.shown)
        return f

    def test_next_boss_progress_details_and_finish(self):
        self.setup_route(False)
        self.start()
        f = self.companion()
        height = f.h
        self.assertTrue(f.rows[1].shown)
        self.choose_layout("nextBoss")
        self.assertLess(f.h, height)
        self.assertFalse(f.rows[1].shown or f.wheel)
        self.assertEqual((f.focus.name.text, f.focus.previous.text, f.focus.split.text),
                         ("Landslide", "Run start", "00:00"))
        self.assertTrue(f.pair.shown and f.once.shown)
        self.assertFalse(f["items"][13].shown)
        current = list(f.focus.bars[1].color.values())
        self.credit()
        self.api.advance(10)
        click(self.p.play)
        self.assertEqual(self.companion().phase.text, "PAUSED")
        self.assertEqual((f.focus.name.text, f.focus.previous.text, f.focus.split.text, f.clock.text),
                         ("Princess Theradras", "Landslide", "00:02", "00:12"))
        self.assertNotEqual(list(f.focus.bars[1].color.values()), current)
        self.assertEqual(list(f.focus.bars[2].color.values()), current)
        click(self.p.play)
        f.pair.Fire(f.pair, "OnEnter")
        click(f.pair)
        self.assertTrue(f["items"][13].shown)
        self.assertEqual(f["items"][13].name.text, "Test 33")
        self.assertLessEqual(f["items"][14].y + 24, f.once.y)
        click(f.pair)
        self.choose_layout("split")
        self.assertEqual((f.rows[1].time.text, f.rows[2].time.text), ("00:02", "Next"))
        self.assertFalse(f.focus.shown or f.pair.shown)
        self.choose_layout("nextBoss")
        self.credit(429, "Princess Theradras")
        self.credit(428, "Rotgrip")
        self.credit(427, "Tinkerer Gizlock")
        self.api.advance(30)
        self.assertEqual(self.companion().status.text, "Route complete")
        self.assertEqual((f.focus.heading.text, f.clock.text), ("FINISHED", "00:12"))
        self.assertFalse(f.focus.previous.shown or f.pair.shown or f.once.shown)
        self.ctrl.Action(self.ctrl, "nextRun")
        self.assertEqual(self.companion().focus.name.text, "Landslide")
        self.assertEqual(self.requests(), [])

    def test_next_boss_long_plan_skips_and_missing_times(self):
        self.setup_route(False)
        self.start()
        steps = self.ctrl.session.route.steps
        for i in range(5, 65):
            steps[i] = self.c.lua.table(id=500+i, name="Step "+str(i))
        self.p.layout.geometry = self.c.lua.table(companion=self.c.lua.table(width=240))
        f = self.choose_layout("nextBoss")
        self.credit(562, "Step 62")
        self.ctrl.session.current.splits[562] = None
        self.assertEqual(self.companion().focus.name.text, "Step 63")
        self.assertEqual(f.focus.split.text, "—")
        self.assertTrue(f.pair[13].slot.shown and f.pair[14].slot.shown)
        self.assertLess(f.focus.bars[64].x + f.focus.bars[64].w, f.w)
        self.credit(564, "Step 64")
        self.assertIn("skipped", self.companion().status.text)
        self.assertEqual(f.count.text, "2 / 64")
        self.choose_layout("split")
        self.assertTrue(f.wheel)
        self.assertEqual(f.rows[5].time.text, "Skipped")
        self.assertEqual(self.requests(), [])

    def test_next_boss_controls_after_reload(self):
        self.recover_after_landslide()
        f = self.choose_layout("nextBoss")
        self.assertEqual(f.status.text, "Inactive after reload")
        self.assertTrue(f.once.shown and f.resume.shown)
        click(f.pair)
        self.assertEqual(self.requests(), [])
        click(f.resume)
        self.settle()
        self.assertEqual(self.requests(), ["13=33", "14=44"])
        self.assertEqual(self.companion().status.text, "Trinkets verified")
        self.assertFalse(f.once.shown or f.resume.shown)

    def test_header_drag_follow_edges_and_independent_reset(self):
        self.setup_route(False)
        self.start()
        self.p.layout.geometry = self.c.lua.table(companion=self.c.lua.table(width=300, scale=120, opacity=70))
        f = self.choose_layout("nextBoss")
        self.assertTrue(f.clamped and f.movable and f.handle.mouse)
        self.assertLessEqual(f.handle.w, f.layoutButton.x)
        self.assertLessEqual(f.layoutButton.x + f.layoutButton.w, f.hideButton.x)
        owner = self.p.frame
        for side, dx, dy, anchor, relative in [
                ("left", -21, 12, "TOPRIGHT", "TOPLEFT"), ("right", 17, -8, "TOPLEFT", "TOPRIGHT"),
                ("above", 13, 20, "BOTTOMLEFT", "TOPLEFT"), ("below", -9, -30, "TOPLEFT", "BOTTOMLEFT"),
                ("overlap", 10, -5, "TOPLEFT", "TOPLEFT")]:
            with self.subTest(side=side):
                click(f.layoutButton)
                self.assertTrue(f.menu.follow.check.shown)
                f.handle.Fire(f.handle, "OnDragStart")
                self.assertFalse(f.menu.shown)
                self.assertTrue(self.companion().moving)
                s, t = f.GetScale(f), owner.GetScale(owner)
                x, y = owner.GetCenter(owner)
                x = (x + (owner.w if relative=="TOPRIGHT" else -owner.w)/2)*t + dx
                y = (y + (-owner.h if relative=="BOTTOMLEFT" else owner.h)/2)*t + dy
                f.center = x/s + (-f.w if anchor=="TOPRIGHT" else f.w)/2
                f.centerY = y/s + (f.h if anchor=="BOTTOMLEFT" else -f.h)/2
                f.handle.Fire(f.handle, "OnDragStop")
                self.assertFalse(f.moving)
                self.assertIsNone(self.p.layout.companion.follow)
                self.assertEqual(f.anchor, "CENTER")
                self.choose_layout("follow")
                self.assertEqual(self.p.layout.companion.follow, side)
                self.assertEqual((f.anchor, f.relative), (anchor, relative))
                self.assertAlmostEqual(f.x*s, dx)
                self.assertAlmostEqual(-f.y*s, dy)
        self.choose_layout("follow")
        self.assertIsNone(self.p.layout.companion.follow)
        top = -f.y + f.h/2
        self.choose_layout("split")
        self.assertAlmostEqual(-f.y + f.h/2, top)
        self.choose_layout("nextBoss")
        self.choose_layout("reset")
        self.assertIsNone(self.p.layout.companion)
        self.assertEqual((f.w, f.body.alpha, self.p.layout.companionMode), (300, .7, "next"))
        f.handle.Fire(f.handle, "OnDragStart")
        self.g.SlashCmdList.LOOTFLOW("route")
        self.assertFalse(f.moving or f.shown)
        self.assertIsNone(self.p.layout.companion)
        self.assertEqual(self.requests(), [])

    def test_companion_saved_follow_and_unlock_sample(self):
        self.setup_route(False)
        self.start()
        self.choose_layout("nextBoss")
        self.choose_layout("follow")
        self.choose_layout("follow")
        pos = plain_data(self.p.layout.companion)
        self.api.emit("PLAYER_LOGOUT")
        self.login(history=plain_data(self.g.LootFlowHistoryDB), layout=plain_data(self.g.LootFlowLayoutDB),
                   saved=plain_data(self.g.LootFlowSessionDB), links=plain_data(self.g.LootFlowItemLinksDB),
                   before_login=RIG)
        self.g.dungeon = "Maraudon"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.assertTrue(self.companion().focus.shown)
        self.assertEqual(plain_data(self.p.layout.companion), pos)
        for save in (False, True):
            self.g.SlashCmdList.LOOTFLOW("unlock")
            t = self.p.tools
            click(t.companion)
            sample = t.frames.companion
            self.assertEqual(sample.focus.name.text, "Princess Theradras")
            self.assertFalse(sample.pair.mouse or sample.handle or sample.resume)
            click(t.scaleMore)
            self.assertEqual(plain_data(t.work.companion), pos)
            click(t.Right)
            self.assertIsNone(t.work.companion.follow)
            click(t.save if save else t.cancel)
            self.assertEqual(self.p.layout.companion.follow, None if save else pos["follow"])
        self.assertEqual(self.requests(), [])

    def test_companion_menu_dismissal_and_legacy_position(self):
        self.setup_route(False)
        self.start()
        self.p.layout.companion = self.c.lua.table(x=42, y=-60)
        f = self.companion()
        self.assertEqual((f.anchor, f.x, f.y), ("CENTER", 42, 60))
        self.assertIsNone(f.menu)
        self.g.UISpecialFrames = self.c.lua.table()
        click(f.layoutButton)
        self.assertTrue(f.menu.split.check.shown)
        self.assertFalse(f.menu.follow.check.shown)
        click(f.layoutButton)
        self.assertFalse(f.menu.shown)
        f.layoutButton.centerY = 50
        click(f.layoutButton)
        self.assertEqual(f.menu.anchor, "BOTTOM")
        self.assertEqual(list(self.g.UISpecialFrames.values()), ["LootFlowRouteLayoutMenu"])
        click(f.hideButton)
        self.assertFalse(f.menu.shown)
        self.assertEqual(plain_data(self.p.layout.companion), {"x": 42, "y": -60})
        self.assertEqual(self.requests(), [])

    def test_unlock_route_without_session_preview_only(self):
        self.login(before_login=RIG)
        original = plain_data(self.p.layout)
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        f, cover = t.frames.companion, t.covers.companion
        click(cover.layout)
        self.assertTrue(t.editor.shown and t.routeControls.shown)
        self.assertIn("SAMPLE", cover.tag.caption.text)
        self.assertTrue(t.pairA.underline.shown and t.follow.check.shown)
        self.assertFalse(t.pairB.underline.shown or cover.pair.shown)
        click(t.pairB)
        self.assertEqual(f.focus.name.text, "Princess Theradras")
        self.assertTrue(cover.pair.shown)
        cover.pair.Fire(cover.pair, "OnEnter")
        click(cover.pair)
        self.assertTrue(f["items"][13].shown)
        self.assertEqual(f["items"][13].name.text, "Test 278419")
        click(t.previewButtons)
        for b in (f.mockOnce, f.mockResume):
            self.assertTrue(b.shown)
            self.assertFalse(b.enabled or b.mouse or b.scripts.OnClick)
            self.assertLess(b.y + b.h, f.h)
            click(b)
        self.assertFalse(f.once or f.resume)
        for action, name in [(t.previousStep, "Landslide"), (t.nextStep, "Princess Theradras"),
                             (t.nextStep, "Rotgrip"), (t.nextStep, "Tinkerer Gizlock")]:
            click(action)
            self.assertEqual(f.focus.name.text, name)
        click(t.nextStep)
        self.assertEqual((f.count.text, f.status.text), ("4 / 4", "Route complete"))
        self.assertFalse(t.nextStep.enabled or t.previewButtons.enabled or cover.pair.shown or f.mockOnce.shown)
        self.assertEqual(len(t.history), 1)
        click(t.undo)
        self.assertTrue(f.rows[4].shown and t.pairA.underline.shown)
        click(t.pairB)
        click(t.save)
        self.assertEqual(plain_data(self.p.layout), dict(original, companionMode="next"))
        self.assertIsNone(self.ctrl.session)
        self.assertEqual(self.requests(), [])
        self.g.SlashCmdList.LOOTFLOW("unlock")
        click(t.companion)
        self.assertEqual(f.focus.name.text, "Princess Theradras")
        self.assertFalse(f.details or f.mockOnce.shown or t.previewButtons.check.shown)
        click(t.pairA)
        click(t.save)
        self.assertEqual(plain_data(self.p.layout), original)

    def test_unlock_route_drag_follow_reset_undo_cancel(self):
        self.login(layout={"version": 1, "mode": "compact", "hideRoute": True}, before_login=RIG)
        self.c.lua.execute("mx,my=100,100; function GetCursorPosition() return mx,my end")
        before = plain_data(self.p.layout)
        for save in (False, True):
            self.g.SlashCmdList.LOOTFLOW("unlock")
            t = self.p.tools
            click(t.companion)
            self.assertIn("Compact", t.follow.caption.text)
            f = t.frames.companion
            click(t.widthMore)
            click(t.opacityLess)
            click(t.pairB)
            self.g.my = 100
            t.cover.Fire(t.cover, "OnDragStart")
            self.g.my = -200
            t.cover.Fire(t.cover, "OnUpdate", .01)
            t.cover.Fire(t.cover, "OnDragStop")
            self.assertFalse(t.follow.check.shown)
            self.assertEqual(f.anchor, "CENTER")
            # The offline widgets record anchors but do not resolve screen coordinates.
            f.center, f.centerY = 960, 200
            click(t.follow)
            self.assertTrue(t.follow.check.shown)
            pos = plain_data(t.work.companion)
            self.assertEqual(pos["follow"], "below")
            self.assertEqual((f.anchor, f.relative), ("TOPLEFT", "BOTTOMLEFT"))
            click(t.compact)
            self.assertFalse(t.routeControls.shown or t.pairs.shown)
            click(t.Right)
            click(t.companion)
            click(t.resetPosition)
            self.assertIsNone(t.work.companion)
            self.assertEqual((f.w, f.body.alpha, t.work.companionMode), (290, .95, "next"))
            click(t.undo)
            self.assertEqual(plain_data(t.work.companion), pos)
            click(t.follow)
            self.assertFalse(t.follow.check.shown)
            click(t.undo)
            self.assertEqual(plain_data(self.p.layout), before)
            if save:
                click(t.save)
                self.assertEqual(plain_data(self.p.layout.companion), pos)
                self.assertEqual(self.p.layout.companionMode, "next")
                self.assertTrue(self.p.layout.hideRoute)
            else:
                t.box.Hide(t.box)
                self.assertEqual(plain_data(self.p.layout), before)
        self.assertEqual(self.requests(), [])

    def test_unlock_route_during_real_run_blocks_equipment_and_keeps_progress(self):
        self.setup_route()
        self.start()
        self.credit()
        self.g.SlashCmdList.LOOTFLOW("unlock")
        t = self.p.tools
        click(t.companion)
        click(t.pairB)
        click(t.previewButtons)
        click(t.nextStep)
        self.settle()
        f = t.frames.companion
        self.assertEqual(f.focus.name.text, "Rotgrip")
        self.assertFalse(self.ctrl.gear.Ready(self.ctrl.gear))
        click(f.mockResume)
        click(f.mockOnce)
        click(t.save)
        self.settle()
        live = self.companion()
        self.assertEqual(live.focus.name.text, "Princess Theradras")
        self.assertEqual((live.count.text, live.focus.split.text), ("1 / 4", "00:02"))
        self.assertEqual(self.requests(), ["14=22"])
