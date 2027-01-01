"""Exercise entry windows, opt-in dungeon starts and kill attribution."""
import unittest

from integration import ClientFixture
from panel import click, confirm, plain
from recovery import plain_data


class Tracking(ClientFixture, unittest.TestCase):
    def watch_chat(self):
        self.c.lua.execute("""
            alerts = {}
            function DEFAULT_CHAT_FRAME:AddMessage(text) table.insert(alerts, text) end
            function SendChatMessage() error("Unexpected outgoing message") end
        """)
        return self.g.alerts

    def poll(self, seconds=0):
        self.api.advance(seconds)
        timer = self.ctrl.expenseTimer
        timer.Fire(timer, "OnUpdate", .5)

    def test_expiry_alert_hidden_idle_and_simultaneous_exits(self):
        alerts = self.watch_chat()
        self.g.SlashCmdList.LOOTFLOW("hide")
        self.assertFalse(self.p.frame.shown)
        for i in range(5):
            self.enter("Maraudon" if i%2 else "Sunken Temple")
            self.reset()
            self.poll(0 if i==1 else 60)
        self.assertIsNone(self.ctrl.session)
        self.poll(3359)
        self.assertEqual(len(alerts), 0)
        self.poll(1)
        self.assertEqual(alerts[1], "|cff94ded0LootFlow|r  Instance lockout expired.  |cff94ded01/5 entries available.|r")
        self.ctrl.UpdateEntries(self.ctrl)
        self.poll()
        self.assertEqual(len(alerts), 1)
        self.poll(60)
        self.assertEqual(alerts[2], "|cff94ded0LootFlow|r  2 instance lockouts expired.  |cff94ded03/5 entries available.|r")
        self.poll(60)
        self.poll(60)
        self.assertEqual(len(alerts), 4)
        self.assertIn("5/5 entries available.", alerts[4])
        self.assertFalse(self.p.frame.shown)
        self.assertEqual(len(self.g.LootFlowEntriesDB.entries), 5)

    def test_inside_preview_and_reentry_never_announce_early(self):
        alerts = self.watch_chat()
        self.enter()
        click(self.p.play)
        self.poll(3600)
        self.check_slots(4, 1, "Pending")
        self.enter(None)
        self.poll(360)
        self.enter()
        self.poll(3240)
        self.enter(None)
        click(self.p.play)
        self.poll(3599)
        self.assertEqual(len(alerts), 0)
        self.api.advance(1)
        self.check_slots(5, 1)
        self.poll()
        self.assertEqual(len(alerts), 1)
        self.assertEqual(self.ctrl.session.state, "paused")

    def test_expiry_alert_reload_without_replay(self):
        self.enter()
        self.poll(600)
        self.enter(None)
        self.api.emit("PLAYER_LOGOUT")
        entries = plain_data(self.g.LootFlowEntriesDB)
        links = plain_data(self.g.LootFlowItemLinksDB)
        for offline, reload, expected in ((4199, True, 1), (4200, True, 0), (5000, False, 0)):
            self.login(entries=entries, links=links, offline=offline)
            alerts = self.watch_chat()
            self.poll()
            self.api.emit("PLAYER_ENTERING_WORLD", not reload, reload)
            self.assertEqual(len(alerts), 0)
            self.poll(1)
            self.poll(600)
            self.assertEqual(len(alerts), expected)

    def test_alert_preference_is_per_character_and_does_not_catch_up(self):
        cmd = self.g.SlashCmdList.LOOTFLOW
        cmd("settings")
        settings = self.ctrl.dashboard.preferences
        self.assertTrue(settings.lockoutAlert.check.shown)
        click(settings.lockoutAlert)
        self.assertFalse(settings.lockoutAlert.check.shown)
        self.assertTrue(settings.confirmNextRun.check.shown and settings.confirmStop.check.shown)
        self.assertIsNone(self.g.LootFlowPricingDB.lockoutAlert)
        self.login(layout=plain_data(self.g.LootFlowLayoutDB))
        self.enter()
        self.reset()
        self.g.SlashCmdList.LOOTFLOW("settings")
        option = self.ctrl.dashboard.preferences.lockoutAlert
        self.assertFalse(option.check.shown)
        alerts = self.watch_chat()
        self.poll(3599)
        self.api.advance(1)
        click(option)
        self.poll()
        self.assertEqual(len(alerts), 0)
        self.enter()
        self.enter(None)
        self.poll(3600)
        self.assertEqual(len(alerts), 1)
        self.login(layout={"version": 1, "lockoutAlert": "unknown"})
        self.g.SlashCmdList.LOOTFLOW("settings")
        option = self.ctrl.dashboard.preferences.lockoutAlert
        self.assertFalse(option.enabled)
        click(option)
        self.assertEqual(self.g.LootFlowLayoutDB.lockoutAlert, "unknown")

    def test_expiry_alert_ignores_invalid_ledger_and_clock_rewind(self):
        self.login(entries={"version": 99})
        alerts = self.watch_chat()
        self.enter(None)
        self.poll(3600)
        self.assertEqual(len(alerts), 0)
        self.login()
        self.enter()
        self.enter(None)
        alerts = self.watch_chat()
        self.poll(3600)
        self.c.lua.execute("local c=...; c.ledger.now=function() return 1800003590 end", self.ctrl)
        self.poll()
        self.ctrl.ledger.now = self.g.GetServerTime
        self.poll(30)
        self.assertEqual(len(alerts), 1)

    def test_forever_deaths_and_run_transition(self):
        self.login(restricted=True)
        self.enter()
        self.api.emit("UNIT_DIED", "opaque")
        click(self.p.play)
        self.api.emit("UNIT_DIED", "Player-1")
        for _ in range(73):
            self.api.emit("UNIT_DIED", "opaque")
        click(self.p.play)
        self.api.emit("UNIT_DIED", "opaque")
        click(self.p.play)
        self.assertEqual(self.p.fields.runKills.text, "73")
        self.reset()
        self.enter()
        self.assertEqual(self.p.fields.runKills.text, "0")
        self.assertEqual(self.p.fields.kills.text, "73 kills")
        confirm(self.p, self.p.stop)
        self.api.emit("UNIT_DIED", "opaque")
        self.assertEqual(self.ctrl.session.total.kills, 73)

    def test_only_one_death_feed_and_fallback(self):
        for unavailable in (None, "UNIT_DIED"):
            self.login(combat=True, restricted=True, unavailable=unavailable)
            click(self.p.play)
            self.event("PARTY_KILL", "Creature-1")
            self.assertEqual(self.ctrl.session.total.kills, int(bool(unavailable)))
            self.api.emit("UNIT_DIED", "opaque")
            self.assertEqual(self.ctrl.session.total.kills, 1)

    def test_full_reference_session_from_prompt_to_recovery(self):
        self.login(combat=True)
        self.c.lua.execute("""
            local unit = { [8170]=500, [4304]=1200, [14047]=400, [4338]=390,
                [1645]=100, [90001]=75000, [15412]=2000, [12662]=0 }
            C_Item.GetItemInfo = function(id)
                return "Test "..id, nil, 1, nil,nil,nil,nil,nil,nil,123,unit[id]
            end
            TSM_API = { GetCustomPriceValue = function(source, item)
                if source == "DBMinBuyout" and item == "i:8170" then return 2500 end
            end }
        """)
        e = self.enable_prompt()
        self.enter()
        click(self.ctrl.prompt.start)
        click(self.p.settings)
        click(e.sessionButton)
        e.cost.Set(e.cost, 50000)
        click(e.save)
        click(self.p.play)
        self.api.advance(10)
        self.loot(1)
        click(self.p.play)
        for i, duration in enumerate([491, 514, 496, 522]):
            if i:
                self.reset()
                self.api.advance(64)
                self.enter()
            self.api.advance(duration)
            for mob in range([87, 87, 89, 84][i]):
                self.event("PARTY_KILL", f"Creature-{i}-{mob}")
            self.api.emit("CHAT_MSG_MONEY", "You loot " + ("9 Gold 97 Silver" if i < 3 else "1 Gold 35 Silver"))
            drops = ([(8170, 35), (4304, 10), (14047, 15), (4338, 10)] if i < 3
                     else [(8170, 20), (8170, 15), (90001, 1), (4304, 24), (15412, 5)])
            if i == 0:
                drops.append((1645, 1))
            drops.append((12662, [1, 2, 1, 2][i]))
            for item, qty in drops:
                link = f"|cnIQ1:|Hitem:{item}::::|h[Test]|h|r"
                self.api.emit("CHAT_MSG_LOOT", f"You receive loot: {link}x{qty}.")
            self.api.emit("PLAYER_MONEY")
        def inspect(item):
            click(next(row for row in self.p.rows.values() if row.item == item))
        inspect(8170)
        click(e.offers.tsmMin)
        self.assertEqual(plain(self.p.fields.runGold), "21g 48s")
        self.assertEqual(plain(self.p.fields.rate), "128g 75s")
        inspect(12662)
        e.personal.Set(e.personal, 100000)
        click(e.apply)
        self.assertEqual(plain(self.p.fields.rate), "◇ 226g 27s")
        self.assertEqual(len(self.api.actions), 3)
        self.api.emit("PLAYER_LOGOUT")
        self.login(saved=plain_data(self.g.LootFlowSessionDB), combat=True, offline=3000,
                   pricing=plain_data(self.g.LootFlowPricingDB), entries=plain_data(self.g.LootFlowEntriesDB))
        self.g.dungeon = "Sunken Temple"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.assertEqual(self.p.fields.time.text, "36:55")
        self.assertEqual(self.p.fields.kills.text, "347 kills")
        self.assertEqual(plain(self.p.fields.total), "◇ 139g 22s")
        self.assertEqual(plain(self.p.fields.rate), "◇ 226g 27s")
        confirm(self.p, self.p.stop)
        self.assertEqual(self.ctrl.session.state, "stopped")
        self.assertEqual(len(self.api.actions), 0)

    def enable_prompt(self):
        click(self.p.settings)
        e = self.ctrl.editor
        click(e.sessionButton)
        click(e.askStart)
        e.frame.Hide(e.frame)
        return e

    def test_prompt_opt_in_decline_and_accept(self):
        self.enter()
        self.assertIsNone(self.ctrl.prompt)
        self.enter(None)
        self.enable_prompt()
        click(self.p.hide)
        self.enter()
        prompt = self.ctrl.prompt
        self.assertTrue(prompt.shown)
        self.assertEqual(prompt.mark.symbol, "mark")
        click(prompt.later)
        self.enter()
        self.assertFalse(prompt.shown)
        self.assertIsNone(self.ctrl.session)
        self.enter(None)
        self.enter()
        self.assertTrue(prompt.shown)
        self.api.advance(10)
        click(prompt.start)
        s = self.ctrl.session
        self.assertEqual(s.state, "running")
        self.assertEqual(s.total.clock.Elapsed(s.total.clock), 0)
        self.assertFalse(self.p.frame.shown)
        self.assertFalse(prompt.shown)
        self.assertEqual(len(self.g.LootFlowEntriesDB.entries), 1)
        self.enter("Maraudon")
        self.assertFalse(prompt.shown)
        s.Pause(s)
        self.enter("Sunken Temple")
        self.assertFalse(prompt.shown)
        self.assertEqual(s.state, "paused")
        self.assertEqual(len(self.api.actions), 0)

    def test_auto_start_priority_remembers_choice(self):
        e = self.enable_prompt()
        self.enter()
        click(self.p.settings)
        click(e.sessionButton)
        click(e.autoStart)
        self.assertFalse(self.ctrl.prompt.shown)
        self.assertFalse(e.askStart.enabled)
        self.assertLess(e.askStart.alpha, 1)
        click(e.askStart)
        self.assertTrue(self.g.LootFlowPricingDB.askStart)
        self.enter("Maraudon")
        self.assertEqual(self.ctrl.session.state, "running")
        self.assertFalse(self.ctrl.prompt.shown)
        confirm(self.p, self.p.stop)
        click(e.autoStart)
        self.assertTrue(e.askStart.enabled)
        self.enter("Sunken Temple")
        self.assertTrue(self.ctrl.prompt.shown)
        click(e.askStart)
        self.assertFalse(self.ctrl.prompt.shown)
        self.assertFalse(self.g.LootFlowPricingDB.askStart)

    def test_prompt_reload_exit_and_manual_start(self):
        self.enable_prompt()
        self.login(pricing=plain_data(self.g.LootFlowPricingDB))
        self.g.dungeon = "Sunken Temple"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.assertIsNone(self.ctrl.prompt)
        self.enter(None)
        self.enter()
        prompt = self.ctrl.prompt
        self.enter(None)
        self.assertFalse(prompt.shown)
        click(prompt.start)
        self.assertIsNone(self.ctrl.session)
        self.enter()
        self.g.dungeon = None
        click(prompt.start)
        self.assertIsNone(self.ctrl.session)
        self.enter(None)
        self.enter()
        click(self.p.play)
        self.assertFalse(prompt.shown)
        self.assertEqual(self.ctrl.session.state, "running")

    def reset(self):
        name = self.g.dungeon
        self.enter(None)
        click(self.p.reset)
        self.api.emit("CHAT_MSG_SYSTEM", name + " has been reset.")

    def check_slots(self, hour, entries, wait=None):
        self.p.Refresh(self.p)
        self.assertEqual(self.p.fields.hourly.text, f"{hour} / 5")
        self.assertEqual(self.p.fields.entries24h.text, str(entries))
        if wait:
            self.assertEqual(self.p.fields.nextEntry.text, wait)


    PARTY = """
        function IsInGroup() return true end
        function UnitIsConnected(unit) return unit == "player" end
        function UnitName(unit)
            if unit=="player" then return leader and "Alt" or "Main" end
            if unit=="party1" then return leader and "Main" or "Alt" end
        end
        function UnitIsGroupLeader(unit)
            if unit=="player" then return leader end
            return unit=="party1" and not leader
        end
    """

    CHANNEL = """
        sent, timers = {}, {}
        C_Timer = {After=function(delay, callback) timers[delay]=callback end}
        C_ChatInfo = {
            RegisterAddonMessagePrefix=function() return 0 end,
            SendAddonMessage=function(...) table.insert(sent,{...}) return 0 end,
        }
    """

    def reset_from_alt(self):
        alt = ClientFixture()
        alt.login(offline=630, before_login=self.PARTY+self.CHANNEL+" leader=true")
        alt.enter(None)
        alt.api.emit("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
        self.assertEqual(len(alt.g.sent), 0)
        return alt

    def test_protected_system_message_cannot_confirm_a_party_reset(self):
        self.login(before_login=self.PARTY + self.CHANNEL + " leader=true")
        self.enter(None)
        self.c.lua.execute("""
            function issecretvalue(value) return value == "Maraudon has been reset." end
        """)
        self.api.emit("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
        self.api.emit("CHAT_MSG_ADDON", "LootFlowReset1", "Q:123", "WHISPER", "Main")
        self.assertEqual(len(self.g.sent), 0)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.api.emit("CHAT_MSG_ADDON", "LootFlowReset1", "Q:124", "WHISPER", "Main")
        self.assertEqual(len(self.g.sent), 1)
        self.assertEqual(self.g.sent[1][2], "R:124:1800000000:Sunken Temple")

    def test_two_accounts_use_only_one_targeted_confirmation(self):
        saved = self.logout_inside()
        alt = self.reset_from_alt()
        s = self.return_inside(saved, channel=True)
        self.assertIsNone(self.ctrl.returnPrompt)
        self.assertEqual(len(self.g.sent), 1)
        query = self.g.sent[1]
        self.assertEqual((query[1],query[3],query[4]), ("LootFlowReset1","WHISPER","Alt"))
        self.assertRegex(query[2], r"^Q:[0-9]+$")
        for sender in ("Stranger","Main","Main"):
            alt.api.emit("CHAT_MSG_ADDON",query[1],query[2],"WHISPER",sender)
        self.assertEqual(len(alt.g.sent), 1)
        reply = alt.g.sent[1]
        self.assertEqual(reply[2], "R:"+query[2][2:]+":1800000630:Maraudon")
        self.assertEqual((reply[3],reply[4]), ("WHISPER","Main"))
        self.api.advance(1)
        for _ in range(2):
            self.api.emit("CHAT_MSG_ADDON",reply[1],reply[2],reply[3],"Alt")
        self.g.timers[1]()
        self.g.timers[2.5]()
        self.assertIsNone(self.ctrl.returnPrompt)
        self.assertEqual(len(self.g.sent), 1)
        self.assertEqual(len(s.runs), 2)
        self.assertEqual(self.p.fields.runTime.text, "00:01")
        self.check_slots(3, 2)

    FOREVER_PARTY = PARTY + """
        local role = UnitName
        function UnitName(unit)
            local surname = role(unit)
            if surname then return "River", surname end
        end
    """

    def test_reset_whispers_distinguish_characters_with_the_same_first_name(self):
        self.PARTY = self.FOREVER_PARTY
        saved = self.logout_inside()
        alt = self.reset_from_alt()
        s = self.return_inside(saved, channel=True)
        query = self.g.sent[1]
        self.assertEqual(query[4], "River Alt")
        for sender in ("River", "River Other", "River-Other", "River Alt"):
            alt.api.emit("CHAT_MSG_ADDON", query[1], query[2], query[3], sender)
        self.assertEqual(len(alt.g.sent), 0)
        alt.api.emit("CHAT_MSG_ADDON", query[1], query[2], query[3], "River Main")
        reply = alt.g.sent[1]
        self.assertEqual(reply[4], "River Main")
        for sender in ("River", "River Other", "River Alt-Other", "River Main"):
            self.api.emit("CHAT_MSG_ADDON", reply[1], reply[2], reply[3], sender)
        self.assertEqual(len(s.runs), 1)
        for _ in range(2):
            self.api.emit("CHAT_MSG_ADDON", reply[1], reply[2], reply[3], "River Alt")
        self.g.timers[2.5]()
        self.assertIsNone(self.ctrl.returnPrompt)
        self.assertEqual(len(s.runs), 2)
        self.check_slots(3, 2)

    def test_same_account_handoff_requires_the_complete_name(self):
        self.PARTY = self.FOREVER_PARTY
        saved = self.logout_inside()
        receipt = saved[3]["dungeonReturn"]
        self.assertEqual(receipt["owner"], "River Main")
        receipt.update(owner="River Other", reset=True)
        s = self.return_inside(saved)
        self.assertTrue(self.ctrl.returnPrompt.shown)
        self.assertEqual(len(s.runs), 1)
        self.check_slots(4, 1)
        self.assertEqual(self.g.LootFlowHistoryDB.dungeonReturn.owner, "River Other")
        receipt["owner"] = "River Main"
        s = self.return_inside(saved)
        self.assertEqual(len(s.runs), 2)
        self.check_slots(3, 2)

    def test_complete_name_helper_and_restricted_surname(self):
        self.PARTY += """
            function GetUnitName(unit)
                local name = UnitName(unit)
                if name then return "River "..name end
            end
        """
        saved = self.logout_inside()
        self.return_inside(saved, channel=True)
        self.assertEqual(self.g.sent[1][4], "River Alt")
        self.PARTY = self.FOREVER_PARTY + """
            function issecretvalue(value) return value == "Alt" end
        """
        self.return_inside(saved, channel=True)
        self.g.timers[1]()
        self.assertEqual(len(self.g.sent), 0)
        self.g.timers[2.5]()
        self.assertTrue(self.ctrl.returnPrompt.shown)

    def test_untrusted_or_stale_replies_fall_back_to_manual(self):
        s = self.return_inside(self.logout_inside(),channel=True)
        query = self.g.sent[1]
        valid = "R:"+query[2][2:]+":1800000630:Maraudon"
        for msg,channel,sender in [
                (valid,"WHISPER","Stranger"), (valid,"PARTY","Alt"),
                (valid.replace("0630","0599"),"WHISPER","Alt"),
                (valid.replace("0630","0661"),"WHISPER","Alt"),
                (valid+"!", "WHISPER","Alt"), ("opaque","WHISPER","Alt"),
                ("R:0:1800000630:Maraudon","WHISPER","Alt")]:
            self.api.emit("CHAT_MSG_ADDON",query[1],msg,channel,sender)
        self.assertEqual(len(s.runs), 1)
        self.check_slots(4, 1)
        self.g.timers[2.5]()
        click(self.ctrl.returnPrompt.later)
        self.api.emit("CHAT_MSG_ADDON",query[1],valid,"WHISPER","Alt")
        self.assertEqual(len(s.runs), 1)
        self.check_slots(4, 1)

    def test_roster_delay_and_no_request_on_reload(self):
        snap = self.logout_inside()
        self.return_inside(snap,channel=True,reload=True)
        self.assertEqual(len(self.g.sent),0)
        self.return_inside(snap,channel=True,delay=True)
        self.assertEqual(len(self.g.sent),0)
        self.g.ready = True
        self.g.timers[1]()
        self.assertEqual(len(self.g.sent),1)
        self.g.timers[2.5]()
        self.assertTrue(self.ctrl.returnPrompt.shown)
        click(self.ctrl.returnPrompt.start)
        self.check_slots(3, 2)

    def logout_inside(self, paused=False):
        self.login(before_login=self.PARTY)
        self.enter("Maraudon")
        click(self.p.play)
        self.api.advance(600)
        self.loot(1)
        if paused:
            click(self.p.play)
        self.api.emit("PLAYER_LOGOUT")
        return tuple(plain_data(db) for db in (self.g.LootFlowSessionDB, self.g.LootFlowEntriesDB,
                                               self.g.LootFlowItemLinksDB, self.g.LootFlowHistoryDB))

    def return_inside(self, snapshot, reload=False, zone="Maraudon", offline=660, channel=False, delay=False, **kwargs):
        saved, entries, links, history = snapshot
        setup = self.PARTY + (self.CHANNEL if channel else "")
        if delay:
            setup += 'function UnitIsGroupLeader(unit) return ready and unit=="party1" end'
        self.login(saved, entries=entries, history=history, links=links, before_login=setup,
                   offline=offline, restricted=True, **kwargs)
        self.g.dungeon = zone
        self.api.emit("PLAYER_ENTERING_WORLD", not reload, reload)
        self.api.emit("ZONE_CHANGED_NEW_AREA")
        return self.ctrl.session

    def test_party_leader_reset_on_another_character(self):
        saved, entries, links, history = self.logout_inside()
        self.login(history=history, offline=630, before_login=self.PARTY+" leader=true")
        self.enter(None)
        self.api.emit("CHAT_MSG_SYSTEM", "Reset failed.")
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.assertIsNone(self.g.LootFlowHistoryDB.dungeonReturn.reset)
        for _ in range(2):
            self.api.emit("CHAT_MSG_SYSTEM", "Maraudon has been reset.")
        self.check_slots(5, 0)
        self.assertTrue(self.g.LootFlowHistoryDB.dungeonReturn.reset)
        s = self.return_inside((saved,entries,links,plain_data(self.g.LootFlowHistoryDB)))
        self.assertIsNone(self.ctrl.returnPrompt)
        self.assertIsNone(self.g.LootFlowHistoryDB.dungeonReturn)
        self.assertEqual(len(s.runs), 2)
        self.assertEqual(self.p.fields.runTime.text, "00:00")
        self.assertEqual(self.p.fields.time.text, "10:00")
        self.assertEqual(s.runs[1].vendor, 2500)
        self.assertEqual(s.current.vendor, 0)
        self.enter("Maraudon")
        self.check_slots(3, 2, "59:00")
        self.assertEqual(len(self.api.actions), 0)

    def test_manual_confirmation_after_login_preserves_early_loot_and_time(self):
        s = self.return_inside(self.logout_inside())
        self.check_slots(4, 1)
        self.assertTrue(self.ctrl.returnPrompt.shown)
        self.api.advance(7)
        self.loot(2, "x3")
        self.api.emit("UNIT_DIED", "opaque")
        self.api.emit("CHAT_MSG_MONEY", "You loot 2 Gold")
        click(self.ctrl.returnPrompt.start)
        for _ in range(2):
            self.enter("Maraudon")
        self.assertFalse(self.ctrl.returnPrompt.shown)
        click(self.ctrl.returnPrompt.start)
        self.check_slots(3, 2, "58:53")
        self.assertEqual(self.g.LootFlowEntriesDB.entries[2].at, 1800000660)
        self.assertEqual(len(s.runs), 2)
        self.assertEqual((s.runs[1].vendor,s.current.vendor,s.total.vendor),(2500,7500,10000))
        self.assertEqual((s.runs[1].kills,s.current.kills,s.total.kills),(0,1,1))
        self.assertEqual((s.runs[1].coins,s.current.coins,s.total.coins),(0,20000,20000))
        self.assertEqual(self.p.fields.runTime.text, "00:07")
        self.assertEqual(self.p.fields.time.text, "10:07")
        self.api.emit("PLAYER_LOGOUT")
        db = self.g.LootFlowSessionDB
        self.assertEqual((db.runs[1].elapsed,db.runs[2].elapsed,db.batches[2].run),(600,7,2))
        self.assertIsNotNone(self.c.addon.ReadSession(db))

    def test_ambiguous_return_choice_once_and_while_paused(self):
        s = self.return_inside(self.logout_inside(paused=True))
        self.check_slots(4, 1)
        self.api.advance(10)
        click(self.ctrl.returnPrompt.start)
        click(self.ctrl.returnPrompt.start)
        self.assertEqual(s.state, "paused")
        self.assertEqual(len(s.runs), 2)
        self.check_slots(3, 2)
        self.assertEqual(self.p.fields.runTime.text, "00:00")
        click(self.p.play)
        self.api.advance(5)
        self.p.Refresh(self.p)
        self.assertEqual(self.p.fields.runTime.text, "00:05")
        self.assertEqual(self.p.fields.time.text, "10:05")
        self.reset()
        self.enter("Maraudon")
        self.assertEqual(len(s.runs), 3)
        self.check_slots(2, 3)

    def test_party_reload_reconnect_and_decline_are_not_resets(self):
        snapshot = self.logout_inside()
        s = self.return_inside(snapshot, reload=True)
        self.assertIsNone(self.ctrl.returnPrompt)
        self.check_slots(4, 1)
        s = self.return_inside(snapshot)
        click(self.ctrl.returnPrompt.later)
        self.assertFalse(self.ctrl.returnPrompt.shown)
        self.assertEqual(len(s.runs), 1)
        self.check_slots(4, 1)
        self.return_inside(snapshot, zone="Sunken Temple")
        self.assertIsNone(self.ctrl.returnPrompt)
        self.check_slots(3, 2, "59:00")

    def test_stale_return_and_expired_entry(self):
        snapshot = self.logout_inside()
        self.return_inside(snapshot)
        self.enter(None)
        self.assertFalse(self.ctrl.returnPrompt.shown)
        click(self.ctrl.returnPrompt.start)
        self.assertEqual(len(self.ctrl.session.runs), 1)
        self.check_slots(4, 1)
        self.return_inside(snapshot, offline=86500)
        click(self.ctrl.returnPrompt.start)
        self.check_slots(4, 1)
        self.assertEqual(len(self.ctrl.session.runs), 2)

    def test_unknown_handoff_preserved_and_delayed_loot_reprices_new_run(self):
        snapshot = self.logout_inside()
        unknown = {"future": True}
        snapshot[3]["dungeonReturn"] = unknown
        s = self.return_inside(snapshot, price=None)
        self.loot(9)
        click(self.ctrl.returnPrompt.start)
        self.assertEqual((s.runs[1].pending,s.current.pending),(0,1))
        self.g.price = 4100
        self.api.emit("GET_ITEM_INFO_RECEIVED",8170,True)
        self.assertEqual((s.runs[1].vendor,s.current.vendor,s.total.vendor),(2500,4100,6600))
        self.api.emit("PLAYER_LOGOUT")
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB.dungeonReturn), unknown)

    def test_idle_reentry_failure_and_confirmed_reset(self):
        self.check_slots(5, 0, "—")
        self.enter()
        self.enter()
        self.assertIsNone(self.ctrl.session)
        self.check_slots(4, 1, "1:00:00")
        self.enter(None)
        click(self.p.reset)
        self.api.emit("CHAT_MSG_SYSTEM", "Reset failed.")
        self.enter()
        self.check_slots(4, 1)
        self.reset()
        self.check_slots(4, 1)
        self.enter()
        self.check_slots(3, 2)
        self.enter("Maraudon")
        self.check_slots(2, 3)
        self.enter("Sunken Temple")
        self.check_slots(2, 3)

    def test_two_maraudon_entries_clear_and_accept_temple_prompt(self):
        self.enter()
        self.enter(None)
        self.api.emit("PLAYER_LOGOUT")
        self.login(entries=plain_data(self.g.LootFlowEntriesDB), offline=8*3600)
        self.enter(None)
        self.check_slots(5, 1)
        self.enable_prompt()
        self.enter("Maraudon")
        click(self.ctrl.prompt.start)
        self.api.advance(600)
        self.reset()
        self.enter("Maraudon")
        self.api.advance(600)
        self.enter(None)
        confirm(self.p, self.p.stop)
        click(self.p.stop)
        self.assertIsNone(self.ctrl.session)
        self.check_slots(3, 3, "50:00")
        self.enter()
        self.assertTrue(self.ctrl.prompt.shown)
        self.check_slots(2, 4, "50:00")
        click(self.ctrl.prompt.start)
        self.assertEqual(self.ctrl.session.current.index, 1)
        self.check_slots(2, 4, "50:00")
        self.enter(None)
        self.enter()
        self.check_slots(2, 4, "50:00")
        self.reset()
        self.enter()
        self.check_slots(1, 5, "50:00")
        self.assertEqual(self.ctrl.session.current.index, 2)
        self.api.advance(3000)
        self.check_slots(2, 5, "10:00")

    def test_expired_entry_while_idle_then_decline(self):
        self.enter()
        self.enter(None)
        self.api.emit("PLAYER_LOGOUT")
        self.login(entries=plain_data(self.g.LootFlowEntriesDB), offline=8*3600)
        self.enter(None)
        self.enable_prompt()
        self.check_slots(5, 1)
        self.enter()
        click(self.ctrl.prompt.later)
        self.assertIsNone(self.ctrl.session)
        self.check_slots(4, 2, "1:00:00")
        self.enter(None)
        self.api.advance(16*3600)
        self.check_slots(5, 1)

    def test_same_dungeon_return_at_rolling_hour_boundary(self):
        self.enter()
        click(self.p.play)
        self.loot(1)
        self.api.advance(900)
        self.enter(None)
        self.api.advance(3599)
        self.check_slots(4, 1, "00:01")
        self.enter()
        s = self.ctrl.session
        self.assertEqual(len(s.runs), 1)
        self.api.advance(1)
        self.enter()  # Repeated world events while still inside.
        self.check_slots(4, 1, "Pending")
        self.assertEqual(len(s.runs), 1)
        self.enter(None)
        self.check_slots(4, 1, "1:00:00")
        self.api.advance(3600)
        self.check_slots(5, 1)
        self.enter()
        self.enter()
        self.check_slots(4, 2, "1:00:00")
        self.assertEqual((len(s.runs), s.current.index), (2, 2))
        self.assertEqual((s.runs[1].vendor, s.current.vendor), (2500, 0))
        self.api.emit("PLAYER_LOGOUT")
        self.assertIsNotNone(self.c.addon.ReadSession(self.g.LootFlowSessionDB))

    def test_party_return_after_hour_expiry_waits_for_confirmation(self):
        snapshot = self.logout_inside()
        for reload in (True, False):
            s = self.return_inside(snapshot, reload=reload, offline=8*3600)
            self.check_slots(5, 1)
            self.assertEqual(len(s.runs), 1)
            if not reload:
                click(self.ctrl.returnPrompt.start)
                self.check_slots(4, 2, "1:00:00")
                self.assertEqual(len(s.runs), 2)

    def test_idle_reload_inside_after_hour_expiry_is_not_an_entry(self):
        self.enter()
        self.api.advance(3600)
        self.api.emit("PLAYER_LOGOUT")
        links = plain_data(self.g.LootFlowItemLinksDB)
        self.login(entries=plain_data(self.g.LootFlowEntriesDB), offline=3600, links=links)
        self.g.dungeon = "Sunken Temple"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.api.emit("ZONE_CHANGED_NEW_AREA")
        self.check_slots(4, 1, "Pending")
        click(self.p.play)
        self.check_slots(4, 1)
        self.enter(None)
        self.enter()
        self.check_slots(4, 1, "Pending")

    def test_five_party_runs_reconnect_and_blocked_return_outside(self):
        self.login(before_login=self.PARTY)
        def logout():
            self.api.emit("PLAYER_LOGOUT")
            return tuple(plain_data(db) for db in (self.g.LootFlowSessionDB, self.g.LootFlowEntriesDB,
                                                   self.g.LootFlowItemLinksDB, self.g.LootFlowHistoryDB))
        self.enter("Maraudon")
        click(self.p.play)
        for i in range(4):
            self.api.advance(600)
            self.loot(i+1)
            self.return_inside(logout(), offline=620*(i+1))
            click(self.ctrl.returnPrompt.start)
        self.api.advance(1300)
        self.check_slots(0, 5, "07:00")
        self.return_inside(logout(), offline=3800)
        click(self.ctrl.returnPrompt.later)  # Same copy to transfer party leadership.
        self.api.advance(20)
        s = self.return_inside(logout(), offline=3820, zone=None)
        self.assertEqual((len(s.runs), len(self.g.LootFlowEntriesDB.entries)), (5, 5))
        self.assertIsNone(s.current)
        self.check_slots(0, 5, "06:20")
        self.p.entries.Fire(self.p.entries,"OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual(tip.meta.text,"0 remaining")
        self.assertEqual(tip.rows[2].left.text,"Maraudon  ·  Next")
        self.assertTrue(tip.rows[2].fill.shown)
        self.assertEqual(tip.rows[2].right.text,"06:20")
        self.assertEqual(tip.rows[7].right.text,"5 of 5 used")
        self.api.advance(379)
        self.check_slots(0, 5, "00:01")
        tip.Fire(tip,"OnUpdate",379)
        self.assertEqual(tip.rows[2].right.text,"00:01")
        self.api.advance(1)
        self.check_slots(1, 5, "10:20")
        tip.Fire(tip,"OnUpdate",1)
        self.assertEqual((tip.meta.text,tip.rows[2].right.text),("1 remaining","10:20"))
        self.assertEqual(tip.rows[7].right.text,"5 entries")
        self.assertFalse(tip.rows[8].shown)

    def test_latest_exit_reorders_dungeons_and_survives_idle_logout(self):
        self.enter("Maraudon")
        self.api.advance(90)
        self.enter("Sunken Temple")
        self.api.advance(600)
        self.enter("Maraudon")
        self.api.advance(600)
        self.enter(None)
        self.check_slots(3, 2, "50:00")
        self.p.entries.Fire(self.p.entries,"OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual((tip.rows[2].left.text,tip.rows[3].left.text),("Sunken Temple  ·  Next","Maraudon"))
        self.assertEqual(tip.rows[2].right.text,self.p.fields.nextEntry.text)
        self.api.emit("PLAYER_LOGOUT")
        links = plain_data(self.g.LootFlowItemLinksDB)
        self.login(entries=plain_data(self.g.LootFlowEntriesDB), offline=3690, links=links)
        self.enter(None)
        self.check_slots(3, 2, "10:00")
        self.api.advance(600)
        self.check_slots(4, 2, "10:00")
        self.api.advance(600)
        self.check_slots(5, 2)

    def test_unknown_exit_data_preserved_and_stale_identity_ignored(self):
        for exits in ({"future": 1}, {1: {"name": "Sunken Temple", "at": 1800000000, "left": 1800010000}},
                      {1: {"name": "Sunken Temple", "at": 1800000000, "left": 1800003999, "future": True}}):
            self.login(entries={"version": 1, "entries": {1: {"name": "Sunken Temple", "at": 1800000000}}},
                       offline=4000, links={"hourlyExits":exits})
            self.enter(None)
            self.check_slots(5, 1)
            click(self.p.play)
            self.api.emit("PLAYER_LOGOUT")
            self.assertEqual(plain_data(self.g.LootFlowItemLinksDB.hourlyExits), exits)
        self.login(entries={"version": 1, "entries": {1: {"name": "Maraudon", "at": 1800000000}}},
                   offline=4000)
        stale = {1: {"name": "Sunken Temple", "at": 1800000000, "left": 1800003999}}
        self.g.LootFlowItemLinksDB = self.c.lua.table_from({"hourlyExits":stale}, recursive=True)
        self.enter(None)
        self.check_slots(5, 1)

    def test_mixed_dungeons_share_the_fifth_slot_and_next_entry(self):
        for i in range(5):
            if i:
                self.api.advance(600)
            self.enter("Maraudon" if i % 2 else "Sunken Temple")
            self.reset()
        self.check_slots(0, 5, "20:00")
        self.api.advance(1200)
        self.check_slots(1, 5, "10:00")
        self.enter("Maraudon")
        self.check_slots(0, 6, "10:00")

    def test_thirty_entries_never_delay_the_next_hourly_slot(self):
        # Five recent entries and 25 older entries. An entry ages out of
        # the 24-hour window ten minutes after the first hourly slot opens.
        now = 1800000000 + 86400
        ages = [84600 - i*900 for i in range(25)] + [2400, 1800, 1200, 600, 0]
        rows = {i: {"name": "Maraudon" if i % 2 else "Sunken Temple", "at": now-age}
                for i, age in enumerate(ages, 1)}
        self.login(entries={"version": 1, "entries": rows}, offline=86400)
        self.check_slots(0, 30, "20:00")
        self.p.entries.Fire(self.p.entries,"OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual(tip.rows[2].right.text,"20:00")
        self.assertTrue(tip.rows[2].fill.shown)
        self.assertEqual(tip.rows[8].right.text,"30 entries")
        self.api.advance(1200)
        self.check_slots(1, 30, "10:00")
        self.api.advance(600)
        self.check_slots(2, 29, "10:00")

    def test_hour_expiry_while_paused_and_sixth_run(self):
        self.enter()
        click(self.p.play)
        for _ in range(4):
            self.api.advance(600)
            self.reset()
            self.enter()
        self.check_slots(0, 5, "30:00")
        click(self.p.play)
        self.api.advance(1799)
        self.check_slots(0, 5, "00:01")
        self.api.advance(1)
        self.check_slots(1, 5, "10:00")
        self.assertEqual(self.p.fields.time.text, "40:00")
        self.reset()
        self.enter()
        self.assertEqual(self.ctrl.session.state, "paused")
        self.assertEqual(len(self.ctrl.session.runs), 6)
        self.check_slots(0, 6)
        confirm(self.p, self.p.stop)
        self.check_slots(0, 6)

    def test_rolling_entries_above_thirty_midnight_and_offline(self):
        for i in range(31):
            if i:
                self.api.advance(900)
            self.enter()
            self.reset()
        self.check_slots(1, 31, "15:00")
        data = plain_data(self.g.LootFlowEntriesDB)
        self.login(entries=data, offline=86399)
        self.check_slots(5, 31, "—")
        self.api.advance(1)
        self.check_slots(5, 30, "—")
        self.api.advance(900)
        self.check_slots(5, 29, "—")
        self.login()
        self.check_slots(5, 0, "—")

    def test_current_visit_after_thirty_older_entries_still_waits_for_exit(self):
        rows = {i: {"name": "Maraudon", "at": 1800000000 + i*900} for i in range(1, 31)}
        self.login(entries={"version": 1, "entries": rows}, offline=36000)
        self.check_slots(5, 30, "—")
        self.enter("Sunken Temple")
        self.check_slots(4, 31, "1:00:00")
        self.enter(None)
        self.check_slots(4, 31, "1:00:00")

    def test_long_visit_ages_out_without_releasing_hourly_slot(self):
        self.enter()
        self.api.advance(86400)
        self.check_slots(4, 0, "Pending")
        self.enter(None)
        self.check_slots(4, 0, "1:00:00")
        self.api.emit("PLAYER_LOGOUT")
        self.login(entries=plain_data(self.g.LootFlowEntriesDB), offline=86460,
                   links=plain_data(self.g.LootFlowItemLinksDB))
        self.enter(None)
        self.check_slots(4, 0, "59:00")
        self.api.advance(3540)
        self.check_slots(5, 0, "—")
        self.assertEqual(len(self.g.LootFlowEntriesDB.entries), 0)

    def test_opt_in_and_recovery(self):
        click(self.p.settings)
        e = self.ctrl.editor
        click(e.sessionButton)
        click(e.autoStart)
        self.assertIsNone(self.ctrl.session)
        self.enter()
        self.assertEqual(self.ctrl.session.state, "running")
        click(self.p.play)
        self.api.emit("PLAYER_LOGOUT")
        self.login(saved=plain_data(self.g.LootFlowSessionDB),
                   pricing=plain_data(self.g.LootFlowPricingDB),
                   entries=plain_data(self.g.LootFlowEntriesDB), offline=60)
        self.g.dungeon = "Sunken Temple"
        self.api.emit("PLAYER_ENTERING_WORLD", True, False)
        self.check_slots(4, 1, "59:00")
        self.assertEqual(self.ctrl.session.state, "paused")
        self.assertEqual(len(self.ctrl.session.runs), 1)
        self.reset()
        self.enter()
        self.assertEqual(self.ctrl.session.state, "paused")
        confirm(self.p, self.p.stop)
        self.enter()
        self.assertEqual(self.ctrl.session.state, "stopped")
        self.reset()
        self.enter()
        self.assertEqual(self.ctrl.session.state, "running")
        self.assertEqual(len(self.ctrl.session.runs), 1)

    def test_inside_preview_counts_from_entry_and_adjusts_on_exit(self):
        self.enter("Maraudon")
        self.api.advance(461)
        self.p.entries.Fire(self.p.entries,"OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.check_slots(4, 1, "52:19")
        self.assertEqual(tip.rows[2].right.text, "52:19")
        self.assertEqual(len(tip.rows), 4)
        self.api.emit("PLAYER_LOGOUT")
        self.login(entries=plain_data(self.g.LootFlowEntriesDB), offline=464,
                   links=plain_data(self.g.LootFlowItemLinksDB))
        self.g.dungeon = "Maraudon"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.check_slots(4, 1, "52:16")
        self.reset()
        self.check_slots(4, 1, "1:00:00")
        self.api.advance(17)
        self.enter("Maraudon")
        self.api.advance(6)
        self.p.entries.Fire(self.p.entries,"OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.check_slots(3, 2, "59:37")
        self.assertEqual((tip.rows[2].right.text, tip.rows[3].right.text), ("59:37", "59:54"))
        self.assertTrue(tip.rows[2].fill.shown)
        self.assertFalse(tip.rows[3].fill.shown)

    def test_lockout_card_opens_between_ticks_and_shares_tracker_sample(self):
        self.enter("Maraudon")
        self.enter(None)
        p = self.p
        self.api.advance(2839.75)
        p.frame.Fire(p.frame, "OnUpdate", 2839.75)
        p.entries.Fire(p.entries, "OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual((p.fields.nextEntry.text, tip.rows[2].right.text), ("12:41", "12:41"))
        self.api.advance(.25)
        p.frame.Fire(p.frame, "OnUpdate", .25)
        tip.Fire(tip, "OnUpdate", .25)
        self.assertEqual((p.fields.nextEntry.text, tip.rows[2].right.text), ("12:40", "12:40"))
        # A hover timer must never advance ahead of the visible tracker either.
        self.api.advance(1)
        tip.Fire(tip, "OnUpdate", 1)
        self.assertEqual(tip.rows[2].right.text, p.fields.nextEntry.text)
        p.frame.Fire(p.frame, "OnUpdate", 1)
        self.assertEqual((p.fields.nextEntry.text, tip.rows[2].right.text), ("12:39", "12:39"))
        p.entries.Fire(p.entries, "OnLeave")
        self.api.advance(1)
        p.entries.Fire(p.entries, "OnEnter")
        self.assertEqual((p.fields.nextEntry.text, tip.rows[2].right.text), ("12:38", "12:38"))
        self.api.advance(758)
        p.frame.Fire(p.frame, "OnUpdate", 758)
        self.assertEqual((p.fields.hourly.text, tip.meta.text), ("5 / 5", "5 remaining"))
        self.assertEqual(p.fields.nextEntry.text, "—")
        self.assertEqual(tip.rows[3].right.text, "1 entry")

    def test_lockout_card_survives_pause_then_closes_on_layout_change(self):
        self.enter()
        click(self.p.play)
        self.reset()
        self.enter("Maraudon")
        click(self.p.play)
        self.p.entries.Fire(self.p.entries,"OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.api.advance(3600)
        self.p.frame.Fire(self.p.frame,"OnUpdate",3600)
        tip.Fire(tip,"OnUpdate",3600)
        self.assertEqual((tip.meta.text,tip.rows[2].right.text),("4 remaining","Pending"))
        self.p.SetLayout(self.p,"bar")
        self.assertFalse(tip.shown)
        b = self.p.bar
        cell = b.cells.entries
        cell.Fire(cell,"OnEnter")
        cell.Fire(cell,"OnUpdate",.7)
        self.assertTrue(tip.shown)
        self.assertEqual(tip.rows[2].left.text,"Maraudon  ·  Inside")
        b.EditOrder(b,True)
        self.assertFalse(tip.shown)
        cell.Fire(cell,"OnEnter")
        cell.Fire(cell,"OnUpdate",1)
        self.assertFalse(tip.shown)
        self.enter(None)
        self.api.advance(3600)
        self.p.SetLayout(self.p,"panel")
        self.p.entries.Fire(self.p.entries,"OnEnter")
        self.assertEqual((tip.meta.text,tip.rows[1].left.text),("5 remaining","No active hourly lockouts"))
        self.assertEqual(tip.rows[2].right.text,"0 of 5 used")
        self.assertEqual((tip.rows[3].left.text,tip.rows[3].right.text),("Last 24 hours","2 entries"))
        self.assertFalse(tip.rows[4].shown)

    def test_invalid_ledger_preserved(self):
        for data in [{"version": 2, "entries": {}},
                     {"version": 1, "entries": {1: {"name": "Bad", "at": -1}}}]:
            self.login(entries=data)
            self.enter()
            self.assertEqual(self.p.fields.entries24h.text, "—")
            self.p.entries.Fire(self.p.entries,"OnEnter")
            tip = self.c.addon.Graphite.tooltip
            self.assertEqual(tip.rows[1].left.text,"Entry history unavailable")
            self.assertEqual(plain_data(self.g.LootFlowEntriesDB), data)

    def event(self, kind, target, source="Player-1", overkill=-1):
        self.g.kind, self.g.target, self.g.source = kind, target, source
        self.g.swing = self.g.overkill = overkill
        self.api.emit("COMBAT_LOG_EVENT_UNFILTERED")

    def test_kills_pet_duplicate_credits_and_unrelated_deaths(self):
        self.login(combat=True)
        self.enter()
        click(self.p.play)
        self.event("PARTY_KILL", "Creature-1")
        self.event("UNIT_DIED", "Creature-1")
        self.event("SWING_DAMAGE", "Creature-2", "Pet-1", 0)
        self.event("PARTY_KILL", "Creature-2")
        self.event("SPELL_PERIODIC_DAMAGE", "Creature-3", overkill=20)
        self.event("SPELL_DAMAGE", "Creature-4")
        self.event("UNIT_DIED", "Creature-4")
        self.event("PARTY_KILL", "Creature-5", "Player-2")
        self.event("PARTY_KILL", "Player-3")
        click(self.p.play)
        self.event("PARTY_KILL", "Creature-6")
        click(self.p.play)
        self.event("PARTY_KILL", "Creature-6")
        self.assertEqual(self.ctrl.session.total.kills, 3)
        self.reset()
        self.enter()
        click(self.p.hide)
        self.event("PARTY_KILL", "Creature-7")
        self.p.frame.Show(self.p.frame)
        self.assertEqual(self.p.fields.kills.text, "4 kills")
        self.assertEqual(self.p.fields.runKills.text, "1")
        confirm(self.p, self.p.stop)
        self.event("PARTY_KILL", "Creature-8")
        self.assertEqual(self.ctrl.session.total.kills, 4)

    def test_missing_and_failed_combat_api(self):
        click(self.p.play)
        self.assertEqual(self.p.fields.kills.text, "—")
        self.login(combat=True)
        click(self.p.play)
        self.c.lua.execute("function CombatLogGetCurrentEventInfo() error('unavailable') end")
        self.event("PARTY_KILL", "Creature-1")
        self.p.Refresh(self.p)
        self.assertEqual(self.p.fields.kills.text, "—")
        self.loot(1)
        self.assertEqual(self.ctrl.session.total.vendor, 2500)

    def test_sunken_temple_reference_via_client_events(self):
        self.login(combat=True)
        click(self.p.settings)
        click(self.ctrl.editor.sessionButton)
        click(self.ctrl.editor.autoStart)
        for i, (duration, count) in enumerate([(491, 87), (514, 87), (496, 89), (522, 84)]):
            if i:
                self.reset()
                self.api.advance(64)
            self.enter()
            for mob in range(count):
                target = f"Creature-{i}-{mob}"
                self.event("SPELL_DAMAGE", target, overkill=1)
                self.event("PARTY_KILL", target)
            self.api.advance(duration)
        self.check_slots(1, 4, "31:16")
        self.assertEqual(self.p.fields.kills.text, "347 kills")
        self.assertEqual(self.p.fields.runKills.text, "84")
        self.assertEqual(self.p.fields.run.text, "RUN 4")
        self.assertEqual(self.p.fields.time.text, "36:55")
        self.assertEqual(self.p.fields.runTime.text, "08:42")
        self.api.emit("PLAYER_LOGOUT")
        links = plain_data(self.g.LootFlowItemLinksDB)
        self.login(saved=plain_data(self.g.LootFlowSessionDB),
                   entries=plain_data(self.g.LootFlowEntriesDB),
                   pricing=plain_data(self.g.LootFlowPricingDB), offline=2215, combat=True, links=links)
        self.g.dungeon = "Sunken Temple"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.check_slots(1, 4, "31:16")
        self.assertEqual(self.p.fields.kills.text, "347 kills")
        self.assertEqual(self.p.fields.runKills.text, "84")
