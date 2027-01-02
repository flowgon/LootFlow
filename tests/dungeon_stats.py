"""Synthetic encounter events, saved history and the two independent lists."""
import itertools
import unittest

from integration import ClientFixture
from panel import click, confirm
from recovery import plain_data


def run(key, bosses=None):
    row = dict(key=key, elapsed=600, coins=0, kills=123)
    if bosses is not None:
        row["stats"] = dict(key=key, bosses=bosses)
    return row


def history(*groups):
    records = []
    for i, (ended, character, runs) in enumerate(groups, 1):
        records.append(dict(id=i, ended=ended, character=character, farm="Custom farm",
                            seconds=600 * len(runs), kills=123 * len(runs), coins=10,
                            vendor=0, market=0, personal=0, pending=0, costs=0,
                            deduct=False, expenses={}, drops=[], runs=runs))
    return dict(version=1, period=7, sessions=records)


class Statistics(ClientFixture, unittest.TestCase):
    def open(self):
        self.g.SlashCmdList.LOOTFLOW("statistics")
        d = self.ctrl.dashboard
        self.assertTrue(d.inStatistics)
        return d.statistics

    def change(self, box, text):
        box.SetText(box, text)
        box.Fire(box, "OnTextChanged", True)

    def paint(self, view):
        view.frame.Fire(view.frame, "OnUpdate", .016)

    def test_first_kill_large_pull_and_stop_replace_the_live_session_once(self):
        now = self.g.GetServerTime()
        self.login(restricted=True, history=history(
            (now-600, "Vale", [run("party:Maraudon:0", {17: "Rotgrip"})])))
        self.enter("Maraudon")
        s = self.open()
        d = s.dashboard
        before = plain_data(d.db.sessions)
        click(self.p.play)
        self.paint(s)
        self.assertIn("Waiting for activity", d.status.text)
        self.assertEqual(s.right.runs.text, "1 run")
        self.api.emit("UNIT_DIED", "opaque")
        self.paint(s)
        self.assertEqual(s.right.runs.text, "2 runs")
        self.assertEqual(s.left.rows[1].gain.text, "+1")
        self.assertEqual(s.right.sessions.text, "2 sessions")
        self.assertEqual(s.right.note.text, "Boss kills recorded in 1 of 2 runs")
        self.assertEqual(s.right.rows[1].gain.text, "")
        self.c.lua.globals().savedReport = s.saved
        self.c.lua.globals().liveReport = s.report
        for _ in range(60):
            self.api.emit("UNIT_DIED", "opaque")
            self.paint(s)
        self.loot(1)
        self.api.emit("CHAT_MSG_MONEY", "You loot 1 Gold")
        self.api.advance(61)
        self.paint(s)
        self.assertTrue(self.c.lua.eval("function(a) return liveReport==a end")(s.report))
        self.assertEqual(s.right.duration.text, "11m")
        self.api.emit("BOSS_KILL", 17, "Rotgrip")
        self.paint(s)
        self.api.emit("ENCOUNTER_END", 17, "Rotgrip", 1, 5, 1)
        self.paint(s)
        self.assertTrue(self.c.lua.eval("function(a) return savedReport==a end")(s.saved))
        self.assertEqual(s.saved.groups[1].bosses[1].count, 1)
        self.assertEqual(s.right.rows[1].gain.text, "+1")
        self.assertEqual(s.right.rows[1].kills.text, "2")
        self.assertEqual(s.right.note.text, "Boss kills recorded in 2 of 2 runs")
        self.assertEqual(plain_data(d.db.sessions), before)
        click(self.p.play)
        self.api.emit("BOSS_KILL", 99, "Ignored")
        self.api.advance(180)
        self.paint(s)
        self.assertIn("PAUSED", d.status.text)
        self.assertEqual(s.right.duration.text, "11m")
        self.assertEqual(len(s.right.list), 1)
        click(self.p.play)
        confirm(self.p, self.p.nextRun)
        self.paint(s)
        self.assertEqual(s.right.runs.text, "2 runs")
        self.api.emit("CHAT_MSG_MONEY", "You loot 2 Gold")
        self.paint(s)
        self.assertEqual(s.right.runs.text, "3 runs")
        self.assertEqual(s.right.sessions.text, "2 sessions")
        confirm(self.p, self.p.nextRun)
        confirm(self.p, self.p.stop)
        self.paint(s)
        self.assertEqual(d.status.text, "Completed sessions")
        self.assertEqual(s.right.runs.text, "3 runs")
        self.assertEqual(s.right.rows[1].kills.text, "2")
        self.assertFalse(s.right.gain.shown)
        self.assertEqual(s.left.rows[1].gain.text, "")
        self.assertEqual(len(d.db.sessions[2].runs), 3)
        self.login(history=plain_data(d.db))
        self.assertEqual(self.open().right.runs.text, "3 runs")

    def test_every_maraudon_order_and_subset_including_a_loot_only_run(self):
        names = ["Landslide", "Princess Theradras", "Rotgrip", "Tinkerer Gizlock"]
        self.enter("Maraudon")
        click(self.p.play)
        s = self.open()
        expected = {}
        n = 0
        for size in range(5):
            for order in itertools.permutations(names, size):
                if n:
                    confirm(self.p, self.p.nextRun)
                self.paint(s)
                self.assertIn(f"{n} run", s.dashboard.range.text)
                n += 1
                if not order:
                    self.loot(1)
                    self.paint(s)
                for name in order:
                    key = names.index(name)+1
                    self.api.emit("ENCOUNTER_END", key, name, 1, 5, 1)
                    self.api.emit("BOSS_KILL", key, name)
                    expected[name] = expected.get(name, 0)+1
                    self.paint(s)
                    self.assertEqual({b.name: b.live for b in s.right.list.values()}, expected)
                    self.assertEqual(s.selected.group.count, n)
                self.assertEqual(s.selected.group.live, n)
                self.assertEqual(s.selected.group.covered, n-1)
        self.assertEqual(n, 65)
        confirm(self.p, self.p.stop)
        self.assertEqual(s.right.runs.text, "65 runs")
        self.assertEqual({b.name: b.count for b in s.right.list.values()}, expected)

    def test_empty_costs_and_outdoor_manual_loot_do_not_earn_dungeon_runs(self):
        self.api.emit("PLAYER_ENTERING_WORLD")
        click(self.p.play)
        confirm(self.p, self.p.nextRun)
        self.loot(1)
        self.enter("Maraudon")
        self.ctrl.session.SetExpense(self.ctrl.session, "cost", 100, 1)
        self.assertTrue(self.open().blank.shown)
        self.api.emit("PLAYER_LOGOUT")
        self.login(saved=plain_data(self.g.LootFlowSessionDB), links=plain_data(self.g.LootFlowItemLinksDB))
        self.g.dungeon = "Maraudon"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        s = self.open()
        self.assertTrue(s.blank.shown)
        self.loot(2)
        self.paint(s)
        self.assertEqual(s.right.runs.text, "1 run")
        self.enter("Sunken Temple")
        self.ctrl.session.SetExpense(self.ctrl.session, "extra", 50, 2)
        confirm(self.p, self.p.stop)
        self.assertEqual(len(s.left.list), 1)
        self.assertEqual(s.right.name.text, "Maraudon")
        self.assertEqual(s.dashboard.db.sessions[1].costs, 150)

    def test_live_filters_roll_forward_and_mixed_session_counts_once(self):
        now = self.g.GetServerTime()
        self.login(history=history((now-86400,"Lyra",[run("party:Temple:0")])))
        self.enter("Maraudon")
        click(self.p.play)
        self.api.emit("BOSS_KILL", 5, "Landslide")
        self.enter("Zul'Farrak")
        self.loot(1)
        s = self.open()
        self.assertEqual(list(s.report.characters.values()), ["Lyra", "Vale"])
        self.assertIn("2 sessions", s.dashboard.range.text)
        s.character="Lyra"
        s.Refresh(s)
        self.assertEqual(len(s.left.list), 1)
        self.assertNotIn("LIVE", s.dashboard.status.text)
        s.character=None
        s.period=1
        s.Refresh(s)
        self.assertEqual(len(s.left.list), 3)
        self.api.advance(1)
        self.paint(s)
        self.assertEqual(len(s.left.list), 2)
        self.assertIn("1 session ", s.dashboard.range.text)
        self.change(s.search, "landslide")
        self.assertEqual(s.right.name.text, "Maraudon")
        s.period=-1
        s.Refresh(s)
        self.api.advance(61)
        self.paint(s)
        self.assertTrue(s.blank.shown)
        self.change(s.last, "bad date")
        self.api.emit("BOSS_KILL", 7, "Other")
        self.paint(s)
        self.assertTrue(s.invalid and s.blank.shown)

    def test_passive_refresh_preserves_dungeon_search_and_both_scroll_offsets(self):
        runs = [run(f"party:Temple {i:02}:0", {j: f"Boss {j:02}" for j in range(1,13)}) for i in range(12)]
        self.login(history=history((self.g.GetServerTime(), "Vale", runs)))
        self.enter("Temple 09")
        click(self.p.play)
        s = self.open()
        self.change(s.search, "boss")
        s.left.Scroll(s.left, 3)
        click(s.left.rows[4].pick)
        s.right.Scroll(s.right, 2)
        self.api.emit("BOSS_KILL", 10, "Boss 10")
        self.paint(s)
        for stopped in (False,True):
            if stopped:
                confirm(self.p, self.p.stop)
            self.assertEqual(s.right.name.text, "Temple 06")
            self.assertEqual((s.left.offset,s.right.offset), (3,2))
            self.assertEqual(s.search.GetText(s.search), "boss")
            self.assertEqual(s.left.list[1].group.name, "Temple 09")

    def test_full_history_does_not_claim_a_successful_save(self):
        self.enter()
        click(self.p.play)
        self.loot(1)
        s = self.open()
        self.assertEqual(s.right.runs.text, "1 run")
        self.ctrl.history.details=50000
        confirm(self.p, self.p.stop)
        self.assertIn("not saved", s.dashboard.status.text)
        self.assertTrue(s.blank.shown)
        self.assertEqual(len(s.dashboard.db.sessions), 0)

    def test_past_runs_by_physical_instance_not_farm_or_kills(self):
        now = self.g.GetServerTime()
        self.login(history=history(
            (now-400*86400, "Vale", [run("party:Maraudon:0"), run("party:Maraudon:1")]),
            (now-3600, "Vale", [run("party:Maraudon:0"), run("party:Sunken Temple:1"),
                                run("manual:closed:1"), run("manual:open")]),
            (now, "Thorn", [run("raid:Molten Core:1")]),
        ))
        before = plain_data(self.g.LootFlowHistoryDB)
        s = self.open()
        self.assertEqual(s.left.rows[1].name.text, "Maraudon")
        self.assertEqual(s.right.runs.text, "3 runs")
        self.assertEqual(s.right.sessions.text, "2 sessions")
        self.assertEqual(s.right.duration.text, "30m")
        self.assertTrue(s.left.rows[1].sub.text.endswith("30m"))
        self.assertTrue(s.right.empty.shown)
        self.assertEqual(s.right.note.text, "")
        self.assertEqual(s.report.unassigned, 1)
        self.assertIn("5 runs", s.dashboard.range.text)
        self.assertIn("3 sessions", s.dashboard.range.text)
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB), before)

    def test_run_and_boss_counts_ignore_route_order_skips_and_farm_profile(self):
        db = history()
        db["profiles"] = [dict(place="Maraudon", name="Gathering", default=True)]
        self.login(history=db)
        self.enter("Maraudon")
        click(self.p.play)
        self.assertEqual(self.ctrl.session.profile, 1)
        self.loot(1)
        confirm(self.p, self.p.stop)
        click(self.p.play)
        click(self.p.profile)
        click(self.ctrl.picker.rows[1].use)
        self.assertEqual(self.ctrl.session.profile, 0)
        bosses = {31: "Rotgrip", 72: "Landslide", 94: "Princess Theradras"}
        for i, order in enumerate([(94, 31, 72), (72, 31, 94), (31,)]):
            if i:
                confirm(self.p, self.p.nextRun)
            for key in order:
                self.api.emit("BOSS_KILL", key, bosses[key])
                self.api.emit("ENCOUNTER_END", key, bosses[key], 1, 5, 1)
        confirm(self.p, self.p.stop)
        self.login(history=plain_data(self.g.LootFlowHistoryDB))
        s = self.open()
        self.assertEqual(len(s.left.list), 1)
        self.assertEqual(s.right.name.text, "Maraudon")
        self.assertEqual((s.right.runs.text, s.right.sessions.text), ("4 runs", "2 sessions"))
        self.assertEqual(s.right.note.text, "Boss kills recorded in 3 of 4 runs")
        self.assertEqual({b.name: b.count for b in s.right.list.values()},
                         {"Rotgrip": 3, "Landslide": 2, "Princess Theradras": 2})

    def test_new_kills_only_in_active_instance_and_no_duplicate_credit(self):
        self.login(restricted=True)
        self.enter("Maraudon")
        emit = self.api.emit
        emit("BOSS_KILL", 7, "Idle")
        click(self.p.play)
        emit("ENCOUNTER_END", 5, "Wipe", 1, 5, 0)
        emit("BOSS_KILL", 7, "opaque")
        emit("BOSS_KILL", "opaque", "Secret")
        emit("BOSS_KILL", 8, "|cffffff")
        emit("BOSS_KILL", 0, "Invalid")
        emit("BOSS_KILL", 1, "Rotgrip")
        emit("ENCOUNTER_END", 1, "Rotgrip", 1, 5, 1)
        emit("ENCOUNTER_END", 2, "Princess Theradras", 1, 5, True)
        click(self.p.play)
        emit("BOSS_KILL", 3, "Paused")
        click(self.p.play)
        self.g.dungeon = None
        emit("BOSS_KILL", 4, "Outside")
        emit("ZONE_CHANGED_NEW_AREA")
        emit("BOSS_KILL", 5, "World")
        confirm(self.p, self.p.stop)
        emit("BOSS_KILL", 6, "Stopped")
        s = self.open()
        self.assertEqual(self.p.session.total.kills, 0)
        self.assertEqual(len(s.right.list), 2)
        self.assertEqual(s.right.list[1].name, "Princess Theradras")
        self.assertEqual(s.right.list[2].count, 1)
        self.assertEqual(self.ctrl.history.details, 3)
        r = self.ctrl.history.db.sessions[1]
        self.assertTrue(self.c.addon.DeleteHistory(self.ctrl.history, r))
        self.assertEqual(self.ctrl.history.details, 0)
        s.Refresh(s)
        self.assertTrue(s.blank.shown)
        self.assertFalse(s.right.thumb.shown or s.left.thumb.shown)

    def test_reload_manual_split_new_credit_and_history_round_trip(self):
        self.enter("Maraudon")
        click(self.p.play)
        self.api.emit("BOSS_KILL", 1, "Rotgrip")
        confirm(self.p, self.p.nextRun)
        self.api.emit("ENCOUNTER_END", 1, "Rotgrip", 1, 5, 1)
        self.api.emit("PLAYER_LOGOUT")
        self.login(saved=plain_data(self.g.LootFlowSessionDB), links=plain_data(self.g.LootFlowItemLinksDB))
        self.g.dungeon = "Maraudon"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.api.emit("BOSS_KILL", 1, "Rotgrip")
        self.assertEqual(self.open().right.list[1].live, 2)
        confirm(self.p, self.p.stop)
        self.login(history=plain_data(self.g.LootFlowHistoryDB))
        s = self.open()
        self.assertEqual(s.right.runs.text, "2 runs")
        self.assertEqual(s.right.list[1].count, 2)
        self.assertEqual(self.ctrl.history.details, 4)

    def test_reset_after_login_reassigns_only_new_kills(self):
        self.g.IsInGroup = self.c.lua.eval("function() return true end")
        self.enter()
        click(self.p.play)
        self.api.emit("BOSS_KILL", 1, "First")
        self.api.emit("PLAYER_LOGOUT")
        self.login(saved=plain_data(self.g.LootFlowSessionDB), links=plain_data(self.g.LootFlowItemLinksDB))
        self.enter()
        self.assertIsNotNone(self.ctrl.returning)
        self.api.emit("BOSS_KILL", 1, "First")
        self.api.emit("BOSS_KILL", 2, "Second")
        view = self.open()
        self.assertEqual(view.right.runs.text, "1 run")
        self.ctrl.ConfirmReturn(self.ctrl, self.ctrl.instance)
        self.paint(view)
        self.assertEqual(view.right.runs.text, "2 runs")
        self.assertEqual(view.right.list[1].live, 2)
        confirm(self.p, self.p.stop)
        s = self.open()
        self.assertEqual(s.right.list[1].count, 2)
        self.assertEqual(s.right.list[2].count, 1)

    def test_bad_optional_recovery_metadata_is_preserved_and_isolated(self):
        self.enter()
        click(self.p.play)
        self.loot(1)
        self.api.emit("PLAYER_LOGOUT")
        bad = {2: {"key": "party:Different:1", "bosses": {1: "Unrelated"}}}
        self.login(saved=plain_data(self.g.LootFlowSessionDB), links={"statistics": bad})
        self.enter()
        self.assertIsNone(self.ctrl.session.current.bosses)
        self.api.emit("BOSS_KILL", 2, "New")
        self.api.emit("PLAYER_LOGOUT")
        self.assertEqual(plain_data(self.g.LootFlowItemLinksDB.unrecognizedStatistics), bad)
        self.assertEqual(plain_data(self.g.LootFlowItemLinksDB.statistics[1].bosses), {2: "New"})

    def test_optional_signal_and_unavailable_history(self):
        self.login(unavailable="BOSS_KILL")
        self.enter()
        click(self.p.play)
        self.api.emit("ENCOUNTER_END", 1, "First", 1, 5, 1)
        confirm(self.p, self.p.stop)
        saved = plain_data(self.g.LootFlowHistoryDB)
        saved["sessions"][1]["runs"][1]["stats"]["bosses"][1] = "|bad"
        self.login(history=saved)
        self.assertIsNotNone(self.ctrl.history.warning)
        self.assertTrue(self.open().blank.shown)
        self.assertEqual(plain_data(self.g.LootFlowHistoryDB), saved)

    def test_dates_search_and_character_are_local_to_statistics(self):
        now = self.g.GetServerTime()
        self.login(history=history(
            (now-3*86400-1, "Vale", [run("party:Maraudon:0")]),
            (now-3*86400, "Vale", [run("party:Maraudon:1", {1: "Princess Theradras"})]),
            (now, "Lyra", [run("party:Zul'Farrak:1", {2: "Gahz'rilla"})]),
        ))
        s = self.open()
        d = s.dashboard
        click(d.controls.period)
        click(d.choices[3])
        self.assertIn("2 runs", d.range.text)
        self.change(s.search, "GAHZRILLA")
        self.assertEqual(s.right.name.text, "Zul'Farrak")
        self.change(s.search, "theradras")
        self.assertEqual(s.right.name.text, "Maraudon")
        click(d.controls.character)
        click(d.choices[2])
        self.assertTrue(s.left.empty.shown)
        click(d.reset)
        click(d.controls.period)
        click(d.choices[7])
        self.assertTrue(s.dates.shown)
        self.change(s.first, "2027-02-29 12:00")
        self.assertTrue(s.invalid and s.blank.shown)
        self.change(s.first, self.g.date("%Y-%m-%d %H:%M", now+3600))
        self.assertIn("before", s.note.text)
        self.change(s.first, self.g.date("%Y-%m-%d %H:%M", now))
        self.assertIn("1 run", d.range.text)
        click(d.overview)
        self.assertEqual(d.db.period, 7)
        self.assertFalse(len(d.filters))
        self.assertTrue(d.controls.farm.shown)
        click(d.statisticsButton)
        self.assertIn("1 run", d.range.text)
        click(d.reset)
        self.assertIn("3 runs", d.range.text)

    def test_last_30_days_uses_rolling_session_end_boundaries(self):
        now = self.g.GetServerTime()
        start = now - 30*86400
        self.login(history=history(*[
            (end, "Vale", [run(f"party:{name}:0")])
            for end, name in [(start-1, "Early"), (start, "Start"), (now, "End"), (now+1, "Future")]
        ]))
        s = self.open()
        d = s.dashboard
        click(d.controls.period)
        click(d.choices[6])
        self.assertEqual(d.controls.period.caption.text, "Last 30 days")
        self.assertEqual([s.left.rows[i].name.text for i in (1, 2)], ["End", "Start"])
        self.assertEqual(len(s.left.list), 2)
        self.assertFalse(s.dates.shown)
        self.assertEqual(d.db.period, 7)
        click(d.reset)
        self.assertEqual(len(s.left.list), 4)

    def test_rank_bars_and_boss_coverage_follow_selection(self):
        now = self.g.GetServerTime()
        runs = [run("party:Temple:0", {1: "First", 2: "Second", 3: "Third"})]
        runs += [run(f"party:Temple:{i}", {1: "First", 2: "Second"} if i<50 else {1: "First"})
                 for i in range(1, 100)]
        runs += [run("party:Temple:100"), run("party:Keep:0", {4: "Fourth"})]
        runs[-1]["elapsed"] = 45
        self.login(history=history((now, "Vale", runs)))
        s = self.open()
        a,b = s.left,s.right
        self.assertEqual(b.duration.text, "16h 50m")
        self.assertEqual(b.note.text, "Boss kills recorded in 100 of 101 runs")
        self.assertEqual((a.rows[1].bar.w, a.rows[2].bar.w), (355, 6))
        self.assertEqual([b.rows[i].bar.w for i in (1, 2, 3)], [431, 216, 6])
        self.change(s.search, "Second")
        self.assertEqual(b.rows[1].bar.w, 216)
        self.change(s.search, "")
        click(a.rows[2].pick)
        self.assertEqual(b.duration.text, "45s")
        self.assertEqual(b.rows[1].bar.w, 431)
        self.assertEqual(b.note.text, "Boss kills recorded in 1 of 1 run")
        self.assertFalse(b.rows[2].shown)

    def test_independent_overflow_scrollbars_and_exact_fit(self):
        now = self.g.GetServerTime()
        runs = [run(f"party:Dungeon {i:02}:0",
                    {j: f"Boss {j:02}" for j in range(1, (13 if i==0 else 10))}) for i in range(12)]
        self.login(history=history((now, "Vale", runs)))
        s = self.open()
        a,b = s.left,s.right
        self.assertTrue(a.thumb.shown and b.thumb.shown)
        for f in (a,b):
            self.assertEqual(plain_data(f.thumb.color), plain_data(self.c.addon.Graphite.mint))
        y = b.thumb.y
        for _ in range(8):
            b.rows[1].Fire(b.rows[1], "OnMouseWheel", -1)
        self.assertGreater(b.thumb.y, y)
        self.assertEqual(b.rows[9].name.text, "Boss 12")
        self.assertEqual(a.offset, 0)
        for _ in range(8):
            a.rows[1].pick.Fire(a.rows[1].pick, "OnMouseWheel", -1)
        self.assertEqual((a.offset, b.offset), (3, 3))
        self.assertEqual(a.rows[9].name.text, "Dungeon 11")
        click(a.rows[9].pick)
        self.assertEqual((a.offset,b.offset), (3, 0))
        self.assertFalse(b.thumb.shown)
        self.assertTrue(a.thumb.shown)
        self.change(s.search, "Dungeon 00")
        self.assertTrue(b.thumb.shown)
        self.assertFalse(a.thumb.shown)
        self.change(s.search, "Boss 12")
        self.assertFalse(a.thumb.shown or b.thumb.shown)
        self.assertEqual(b.rows[1].name.text, "Boss 12")
        self.change(s.search, "[")
        self.assertFalse(a.thumb.shown or b.thumb.shown)
        self.assertTrue(s.blank.shown)
