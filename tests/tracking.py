"""Exercise entry windows, opt-in dungeon starts and kill attribution."""
import unittest

from integration import ClientFixture
from panel import click, plain
from recovery import plain_data


class Tracking(ClientFixture, unittest.TestCase):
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
        click(self.p.stop)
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
        click(self.p.stop)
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
        click(self.p.stop)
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

    def check_slots(self, hour, day, wait=None):
        self.p.Refresh(self.p)
        self.assertEqual(self.p.fields.hourly.text, f"{hour} / 5")
        self.assertEqual(self.p.fields.daily.text, f"{day} / 30")
        if wait:
            self.assertEqual(self.p.fields.nextEntry.text, wait)

    def test_idle_reentry_failure_and_confirmed_reset(self):
        self.check_slots(5, 30, "—")
        self.enter()
        self.enter()
        self.assertIsNone(self.ctrl.session)
        self.check_slots(4, 29, "1:00:00")
        self.enter(None)
        click(self.p.reset)
        self.api.emit("CHAT_MSG_SYSTEM", "Reset failed.")
        self.enter()
        self.check_slots(4, 29)
        self.reset()
        self.check_slots(4, 29)
        self.enter()
        self.check_slots(3, 28)
        self.enter("Maraudon")
        self.check_slots(4, 27)
        self.enter("Sunken Temple")
        self.check_slots(3, 27)

    def test_hour_expiry_while_paused_and_sixth_run(self):
        self.enter()
        click(self.p.play)
        for _ in range(4):
            self.api.advance(600)
            self.reset()
            self.enter()
        self.check_slots(0, 25, "20:00")
        click(self.p.play)
        self.api.advance(1199)
        self.check_slots(0, 25, "00:01")
        self.api.advance(1)
        self.check_slots(1, 25, "10:00")
        self.assertEqual(self.p.fields.time.text, "40:00")
        self.reset()
        self.enter()
        self.assertEqual(self.ctrl.session.state, "paused")
        self.assertEqual(len(self.ctrl.session.runs), 6)
        self.check_slots(0, 24)
        click(self.p.stop)
        self.check_slots(0, 24)

    def test_thirty_rolling_entries_midnight_and_offline(self):
        for i in range(30):
            if i:
                self.api.advance(900)
            self.enter()
            self.reset()
        self.check_slots(1, 0, "16:45:00")
        data = plain_data(self.g.LootFlowEntriesDB)
        self.login(entries=data, offline=86399)
        self.check_slots(5, 0, "00:01")
        self.api.advance(1)
        self.check_slots(5, 1)
        self.api.advance(900)
        self.check_slots(5, 2)
        self.login()
        self.check_slots(5, 30)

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
        self.check_slots(4, 29, "59:00")
        self.assertEqual(self.ctrl.session.state, "paused")
        self.assertEqual(len(self.ctrl.session.runs), 1)
        self.reset()
        self.enter()
        self.assertEqual(self.ctrl.session.state, "paused")
        click(self.p.stop)
        self.enter()
        self.assertEqual(self.ctrl.session.state, "stopped")
        self.reset()
        self.enter()
        self.assertEqual(self.ctrl.session.state, "running")
        self.assertEqual(len(self.ctrl.session.runs), 1)

    def test_invalid_ledger_preserved(self):
        for data in [{"version": 2, "entries": {}},
                     {"version": 1, "entries": {1: {"name": "Bad", "at": -1}}}]:
            self.login(entries=data)
            self.enter()
            self.assertEqual(self.p.fields.daily.text, "—")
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
        click(self.p.stop)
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
        self.check_slots(1, 26, "23:05")
        self.assertEqual(self.p.fields.kills.text, "347 kills")
        self.assertEqual(self.p.fields.runKills.text, "84")
        self.assertEqual(self.p.fields.run.text, "RUN 4")
        self.assertEqual(self.p.fields.time.text, "36:55")
        self.assertEqual(self.p.fields.runTime.text, "08:42")
        self.api.emit("PLAYER_LOGOUT")
        self.login(saved=plain_data(self.g.LootFlowSessionDB),
                   entries=plain_data(self.g.LootFlowEntriesDB),
                   pricing=plain_data(self.g.LootFlowPricingDB), offline=2215, combat=True)
        self.g.dungeon = "Sunken Temple"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.check_slots(1, 26, "23:05")
        self.assertEqual(self.p.fields.kills.text, "347 kills")
        self.assertEqual(self.p.fields.runKills.text, "84")
