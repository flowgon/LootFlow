import unittest

from integration import ClientFixture
from panel import click, plain
from recovery import plain_data


class Rivals(ClientFixture, unittest.TestCase):
    network = """
        sent = {}
        function IsInGroup() return grouped or false end
        function IsInRaid() return false end
        function IsInGuild() return true end
        C_ChatInfo = {
            RegisterAddonMessagePrefix=function() return 0 end,
            SendAddonMessage=function(...) table.insert(sent,{...}) return 0 end,
        }
        C_FriendList = {
            GetNumFriends=function() return 1 end,
            GetFriendInfoByIndex=function() return {name="Fern",connected=true} end
        }
        TSM_API={GetCustomPriceValue=function(key,id)
            if key=="DBMarket" and id=="i:8170" then return 7500 end
        end}
    """

    def setUp(self):
        self.login(before_login=self.network)
        self.enter()

    def attempt(self, seconds=1800, line=1):
        self.ctrl.Action(self.ctrl, "play")
        self.loot(line)
        self.api.advance(seconds)
        self.ctrl.Action(self.ctrl, "stop")

    def view(self):
        self.g.SlashCmdList.LOOTFLOW("rivals")
        return self.ctrl.dashboard.rivals

    def choose(self, v, button, index):
        click(button)
        click(v.menu.grid.rows[index])

    def receive(self, data, sender="Fern", channel="GUILD"):
        self.api.emit("CHAT_MSG_ADDON", "LootFlowR1", data, channel, sender)

    def test_surnames_separate_owners_senders_and_party_changes(self):
        names = """
            function UnitName(unit)
                if unit == "player" then return "River", "Vale" end
                if unit == "party1" then return "River", companion end
            end
        """
        self.login(before_login=self.network + names)
        self.enter()
        self.attempt()
        v = self.view()
        self.assertEqual(v.group.me.name, "River Vale")
        history = plain_data(self.g.LootFlowHistoryDB)
        self.assertEqual(history["sessions"][1]["character"], "River")
        packet = f"0001:1/1:Sunken Temple;{v.group.me.entry.week};1800;1;0;D;0;1800;8170x2"
        self.receive(packet, "River Vale")
        self.assertIsNone(v.group.other)
        self.receive(packet, "River Fern")
        self.assertEqual(v.group.other.name, "River Fern")
        self.g.grouped, self.g.companion = True, "Fern"
        self.api.emit("GROUP_ROSTER_UPDATE")
        self.choose(v, v.scopeButton, 2)
        self.receive(packet, "River Fern", "PARTY")
        self.assertEqual(v.group.other.name, "River Fern")
        self.g.companion = "Ash"
        self.api.emit("GROUP_ROSTER_UPDATE")
        self.assertIsNone(v.group.other)
        self.login(history=history, before_login=self.network + names.replace("Vale", "Ash"))
        self.assertIsNone(self.view().group)
        self.assertEqual(len(self.g.LootFlowHistoryDB.sessions), 1)

    def test_rivals_and_reset_whispers_are_independent(self):
        self.attempt()
        v = self.view()
        self.choose(v, v.scopeButton, 3)
        packet = f"0001:1/1:Sunken Temple;{v.group.me.entry.week};1800;1;0;D;0;1800;8170x2"
        self.api.emit("CHAT_MSG_ADDON", "LootFlowReset1", packet, "WHISPER", "Fern")
        self.assertIsNone(v.group.other)
        self.receive(packet, "Fern", "WHISPER")
        self.assertEqual(v.group.other.name, "Fern")
        self.api.emit("CHAT_MSG_ADDON", "LootFlowReset1", "X", "WHISPER", "Fern")
        self.assertEqual(v.group.other.name, "Fern")
        self.assertEqual(len(self.g.sent), 0)
        self.login(before_login=self.network + """
            C_ChatInfo.RegisterAddonMessagePrefix=function(key) return key=="LootFlowReset1" end
        """)
        self.assertTrue(self.ctrl.resetChannel)
        self.assertFalse(self.ctrl.exchange.ready)
        self.receive(packet, "Fern", "WHISPER")
        self.assertEqual(len(self.ctrl.exchange.Friends), 0)

    def test_empty_and_unqualified_history(self):
        self.attempt(1799)
        v = self.view()
        self.assertIsNone(v.group)
        for key in ("Dungeon chase", "Head-to-head", "Sharing", "Prices", "Standings"):
            click(v.tabs[key])
        self.assertFalse(v.sendButtons.Detailed.enabled)
        self.attempt(1800, 2)
        self.assertEqual(v.group.me.entry.seconds, 1800)
        history = plain_data(self.g.LootFlowHistoryDB)
        self.login(history=history)
        self.assertEqual(self.view().group.me.entry.name, "Vale")
        del history["sessions"][2]["soloDungeon"]
        self.login(history=history)
        self.assertIsNone(self.view().group)
        self.assertEqual(len(self.g.LootFlowHistoryDB.sessions), 2)

    def test_solo_state_cannot_be_restored_by_leaving_group(self):
        self.ctrl.Action(self.ctrl, "play")
        for value in (True, False):
            self.g.grouped = value
            self.api.emit("GROUP_ROSTER_UPDATE")
        self.attempt()
        self.assertIsNone(self.view().group)
        self.assertEqual(len(self.g.sent), 0)

    def test_wrong_dungeon_and_outside_loot(self):
        self.ctrl.Action(self.ctrl, "play")
        self.enter("Maraudon")
        self.attempt()
        self.ctrl.Action(self.ctrl, "play")
        self.enter(None)
        self.attempt(1800, 2)
        self.assertIsNone(self.view().group)

    def test_market_ignores_saved_values_and_rates_use_whole_session(self):
        self.attempt(3600)
        self.attempt(1800, 2)
        raw = self.g.LootFlowHistoryDB.sessions[2]
        raw.drops[1].price = 999999999
        raw.drops[1].source = "personal"
        raw.costs = 1000000
        v = self.view()
        self.assertEqual(len(v.group.rows), 1)
        self.assertEqual(v.group.me.rate, 15000)
        click(v.tabs.Prices)
        self.assertEqual(v.index.data[1][2], "TSM Market")
        self.choose(v, v.modeButton, 2)
        self.assertEqual(v.group.me.rate, 5000)
        self.choose(v, v.periodButton, 2)
        self.assertIsNone(v.group)
        self.assertEqual(raw.drops[1].price, 999999999)
        self.assertEqual(len(self.g.sent), 0)

    def test_send_requires_confirmation_and_only_discloses_requested_fields(self):
        self.attempt()
        v = self.view()
        click(v.tabs.Sharing)
        self.assertFalse(v.sendButtons.Summary.enabled)
        click(v.sendButtons.Detailed)
        click(v.cancel)
        self.assertEqual(len(self.g.sent), 0)
        self.choose(v, v.modeButton, 2)
        click(v.sendButtons.Summary)
        self.assertEqual(len(self.g.sent), 0)
        click(v.send)
        packet = self.g.sent[1]
        self.assertEqual(packet[3], "GUILD")
        self.assertTrue(packet[2].endswith(";1800;1;0;S;2500"))
        self.assertNotIn("8170", packet[2])
        self.receive(packet[2])
        click(v.tabs.Standings)
        self.assertEqual(v.group.other.rank, 1)
        click(v.records.rows[1])
        self.assertEqual(len(v.details.data), 0)
        click(v.compare)
        self.assertIn("private", v.insight.text)
        click(v.compareTabs.Overview)
        self.assertEqual(len(v.duel.data), 3)
        self.assertTrue(v.summary.shown)
        self.assertFalse(v.insight.shown)
        for page in ("Breakdown", "Runs", "Loot"):
            click(v.compareTabs[page])
            self.assertFalse(v.summary.shown)
            self.assertTrue(v.insight.shown)
            self.assertIn("private", plain(v.insight))
            self.assertEqual(len(v.duel.data), 0)
        self.receive("X")
        self.assertIsNone(v.group.other)

    def test_comparison_insights_follow_units_and_opposing_gaps(self):
        self.attempt()
        v = self.view()
        week = v.group.me.entry.week
        self.receive(f"0001:1/1:Sunken Temple;{week};3600;1;0;D;2500;1851;8170x3")
        click(v.compare)
        self.assertIn("75% of the hourly gap", plain(v.insight))
        click(v.compareTabs.Breakdown)
        box = v.summary
        self.assertTrue(box.shown)
        self.assertEqual(plain(box.unit), "PER HOUR")
        self.assertIn("Item value accounts for 75%", plain(box.details[1]))
        self.assertIn("75s 00c / h less", plain(box.details[2]))
        self.assertIn("51s faster", plain(box.details[3]))
        click(v.compareTabs.Total)
        self.assertEqual(plain(box.unit), "TOTAL")
        self.assertIn("86% of the", plain(box.details[1]))
        self.assertIn("1g 50s less", plain(box.details[2]))
        self.assertNotIn("/ h", plain(box.details[2]))
        click(v.compareTabs["Per hour"])
        self.api.advance(5)
        self.receive(f"0002:1/1:Sunken Temple;{week};3600;1;0;D;2500;1800;8170x1")
        self.assertIn("offset", plain(box.details[1]))
        self.assertNotIn("%", plain(box.details[2]))
        self.assertIn("tied", plain(box.details[3]))
        self.api.advance(5)
        self.receive(f"0003:1/1:Sunken Temple;{week};3600;1;0;D;7500;1800;8170x1")
        self.assertIn("cancel out", plain(box.details[1]))
        self.assertNotIn("%", plain(box.details[2]))
        click(v.compareTabs.Overview)
        self.assertIn("Session pace", plain(box.heading))
        self.assertIn("30:00", plain(box.details[2]))
        self.assertIn("1:00:00", plain(box.details[2]))
        self.receive("X")
        self.assertFalse(box.shown)
        self.assertTrue(v.insight.shown)

    def test_run_gap_wording_and_unmatched_run(self):
        self.attempt()
        v = self.view()
        week = v.group.me.entry.week
        click(v.tabs["Head-to-head"])
        click(v.compareTabs.Runs)
        for i, (duration, expected) in enumerate(((1800, "Tied"), (1851, "51s faster"),
                                                  (1740, "1m slower"), (1672, "2m 8s slower")), 1):
            self.api.advance(5)
            self.receive(f"{i:04}:1/1:Sunken Temple;{week};3600;2;0;D;0;{duration},900;8170x1")
            self.assertEqual(plain(v.duel.rows[1].fields[4]), expected)
            self.assertEqual(plain(v.duel.rows[2].fields[4]), "—")
            self.assertIn(expected.lower(), plain(v.insight).lower())
            self.assertIn("only matched run", plain(v.insight))

    def test_pair_scale_zero_tie_and_missing_run(self):
        self.attempt()
        v = self.view()
        week = v.group.me.entry.week
        self.receive(f"0001:1/1:Sunken Temple;{week};1800;2;0;D;0;700,900;8170x2")
        click(v.compare)
        first = v.duel.rows[1]
        a, b = first.bars[1], first.bars[2]
        self.assertEqual(a.x, b.x)
        self.assertLess(a.y + a.h, b.y)
        self.assertEqual(a.w * 2, b.w)
        self.assertEqual(b.w, first.tracks[2].w)
        self.assertLess(b.x + b.w, first.fields[2].x)
        self.assertEqual(plain(v.opponentKey), "Fern")
        click(v.compareTabs.Breakdown)
        self.assertTrue(first.tracks[1].shown and first.tracks[2].shown)
        self.assertFalse(a.shown or b.shown)
        click(v.compareTabs.Runs)
        second = v.duel.rows[2]
        self.assertFalse(second.tracks[1].shown or second.bars[1].shown)
        self.assertTrue(second.bars[2].shown)
        self.assertEqual(plain(second.fields[2]), "—")
        self.assertEqual(plain(second.fields[4]), "—")
        click(v.compareTabs.Overview)
        self.assertTrue(second.tracks[1].shown)
        self.assertFalse(second.bars[1].shown or second.bars[2].shown)
        self.api.advance(5)
        self.receive(f"0002:1/1:Sunken Temple;{week};1800;1;0;D;0;1800;8170x1")
        click(v.compareTabs.Loot)
        self.assertTrue(a.shown and b.shown)
        self.assertEqual(a.w, b.w)

    def test_chase_scenes_follow_dungeon_when_scrolling(self):
        self.attempt()
        v = self.view()
        week = v.group.me.entry.week
        tiles = {"Blackrock Depths": 1, "Maraudon": 2, "Shadowfang Keep": 3,
                 "Sunken Temple": 4, "Unknown": 0, "Zul'Farrak": 5}
        for i, name in enumerate(tiles, 1):
            self.receive(f"{i:04}:1/1:{name};{week};1800;1;0;D;0;1800;8170x2")
        click(v.tabs["Dungeon chase"])
        seen = set()
        for step in (0, -1, 1):
            if step:
                v.chase.Fire(v.chase, "OnMouseWheel", step)
            for i in range(1, 6):
                row = v.chase.rows[i]
                name = row.item[1]
                seen.add(name)
                tile = tiles[name]
                x, y = tile % 2 * 256, tile // 2 * 80
                self.assertTrue(row.banner.icon.endswith("Dungeons.tga"))
                self.assertEqual([row.banner.coords[j] * 512 for j in range(1, 5)],
                                 [x + 1, x + 255, y + 1, y + 79])
        self.assertEqual(seen, set(tiles))

    def test_detailed_chase_duel_and_audience_isolation(self):
        self.attempt()
        v = self.view()
        click(v.tabs.Sharing)
        click(v.sendButtons.Detailed)
        click(v.send)
        data = self.g.sent[1][2]
        self.assertTrue(data.endswith(";D;0;1800;8170x1"))
        self.receive(data.replace("8170x1", "8170x2"))
        click(v.tabs.Standings)
        self.assertEqual(v.group.me.rank, 2)
        click(v.records.rows[1])
        self.assertEqual(v.details.data[1][2], "×2")
        click(v.right.tabs.Runs)
        self.assertEqual(v.details.data[1][3], "30:00")
        click(v.right.chase)
        self.assertIn("75s", plain(v.goal))
        click(v.challenge)
        self.assertEqual(v.duel.data[1][2], "2.0")
        click(v.compareTabs.Total)
        self.assertEqual(v.duel.data[1][2], "1")
        for name in ("Runs", "Overview", "Breakdown", "Loot"):
            click(v.compareTabs[name])
            self.assertTrue(len(v.duel.data))
        self.choose(v, v.scopeButton, 3)
        self.assertIsNone(v.group.other)
        self.receive(data, "Stranger", "WHISPER")
        self.assertIsNone(v.group.other)
        self.receive(data, "Fern", "WHISPER")
        self.assertEqual(v.group.other.name, "Fern")
        self.api.advance(5)
        click(v.tabs.Sharing)
        self.choose(v, v.recipient, 1)
        click(v.sendButtons.Withdraw)
        click(v.send)
        self.assertEqual([self.g.sent[2][i] for i in range(2, 5)], ["X", "WHISPER", "Fern"])

    def test_invalid_messages_and_incomplete_records_never_displace_good_data(self):
        self.attempt()
        v = self.view()
        week = v.group.me.entry.week
        data = f"0001:1/1:Sunken Temple;{week};1800;1;0;D;0;1800;8170x3"
        for msg in ("", "X", "X"*300, data.replace("1800", "1799"), data.replace("1800;1", "900;1"),
                    data.replace("x3", "x0"), data+"q", data.replace("1/1","2/2"), data.replace("Sun","|c"),
                    data.replace("x3", "x3,8170x1"), data.replace(";0;D", ";0;S")):
            self.receive(msg)
        self.assertIsNone(v.group.other)
        self.receive(data[:30].replace("1/1", "1/2"))
        self.receive("0001:2/2:" + data[30:])
        self.assertEqual(v.group.other.rate, 45000)
        self.receive(data.replace("x3", "x4"))
        self.assertEqual(len(v.group.rows), 2)
        self.assertEqual(v.group.other.rate, 60000)
        self.assertEqual(len(self.g.LootFlowHistoryDB.sessions), 1)
        self.assertEqual(len(self.g.sent), 0)

    def test_party_send_and_leave_clear_only_party(self):
        self.attempt()
        v = self.view()
        self.g.grouped = True
        self.api.emit("GROUP_ROSTER_UPDATE")
        self.choose(v, v.scopeButton, 2)
        click(v.tabs.Sharing)
        click(v.sendButtons.Detailed)
        click(v.send)
        self.assertEqual(self.g.sent[1][3], "PARTY")
        self.receive(self.g.sent[1][2], channel="PARTY")
        self.receive(self.g.sent[1][2])
        self.assertEqual(v.group.other.name, "Fern")
        self.api.emit("GROUP_ROSTER_UPDATE")
        self.assertEqual(v.group.other.name, "Fern")
        self.g.grouped = False
        self.api.emit("GROUP_ROSTER_UPDATE")
        self.assertIsNone(v.group.other)
        self.choose(v, v.scopeButton, 1)
        self.assertEqual(v.group.other.name, "Fern")

    def test_private_if_roster_event_unavailable_or_session_restored(self):
        self.login(before_login=self.network, unavailable="GROUP_ROSTER_UPDATE")
        self.enter()
        self.attempt()
        self.assertIsNone(self.view().group)
        self.setUp()
        self.ctrl.Action(self.ctrl, "play")
        self.api.advance(1200)
        self.api.emit("PLAYER_LOGOUT")
        self.login(before_login=self.network, saved=plain_data(self.g.LootFlowSessionDB))
        self.enter()
        self.attempt()
        self.assertIsNone(self.view().group)

    def test_confirmation_dismissed_by_new_session_and_dashboard_close(self):
        self.attempt()
        v = self.view()
        click(v.tabs.Sharing)
        click(v.sendButtons.Detailed)
        self.attempt(1800, 2)
        self.assertIsNone(v.confirm)
        click(v.sendButtons.Detailed)
        click(self.ctrl.dashboard.close)
        self.assertIsNone(v.confirm)
        self.assertEqual(len(self.g.sent), 0)

    def test_fragmented_record_and_throttled_withdraw(self):
        self.attempt()
        self.c.lua.execute("""
            C_Timer = {After=function(seconds, callback) timer=callback end}
            C_Item.GetItemInfo = function(id)
                return "Item "..id,nil,1,nil,nil,nil,nil,nil,nil,123,100
            end
        """)
        entry = self.g.LootFlowHistoryDB.sessions[1]
        entry.drops = self.c.lua.table_from(
            [dict(item=10000+i,quantity=3) for i in range(90)],recursive=True)
        v = self.view()
        click(v.tabs.Sharing)
        click(v.sendButtons.Detailed)
        click(v.send)
        self.assertTrue(self.ctrl.exchange.busy)
        for _ in range(7):
            if self.ctrl.exchange.busy:
                self.g.timer()
        self.assertFalse(self.ctrl.exchange.busy)
        self.assertGreater(len(self.g.sent), 1)
        for packet in self.g.sent.values():
            self.assertLessEqual(len(packet[2]), 210)
            self.receive(packet[2])
        self.assertEqual(v.group.other.total, 27000)
        click(v.sendButtons.Withdraw)
        click(v.send)
        self.assertIn("wait", v.shareStatus.text)

    def test_delayed_prices_and_monday_boundary(self):
        self.g.price = None
        self.attempt()
        v = self.view()
        self.assertEqual(v.board.pending, 1)
        self.assertIsNone(v.group.me)
        self.g.price = 123
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8170, True)
        self.assertEqual(v.group.me.rate, 15000)
        week = self.c.addon.Rivals.Week
        self.assertEqual(week(345599)+1,week(345600))
        self.assertEqual(week(345600),week(345600+604799))
