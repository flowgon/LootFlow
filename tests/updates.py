"""Synthetic addon traffic only. Each client owns an isolated Lua 5.1 runtime."""
import unittest

from integration import ClientFixture
from panel import click
from recovery import plain_data

PREFIX = "LootFlowVer1"
FAKES = """
    sent, lines, prefixes = {}, {}, {}
    guild, party = true, true
    function IsInGuild() return guild end
    function IsInGroup() return party end
    function IsInRaid() return raid end
    function InCombatLockdown() return locked end
    function UnitAffectingCombat() return fighting end
    function UnitName() return "Vale", "Green" end
    function GetAddOnMetadata() return installed end
    function DEFAULT_CHAT_FRAME:AddMessage(text) table.insert(lines,text) end
    C_ChatInfo = {
        RegisterAddonMessagePrefix=function(key) prefixes[key]=true return 0 end,
        SendAddonMessage=function(...) table.insert(sent,{...}) return 0 end,
    }
"""


class UpdateNotices(ClientFixture, unittest.TestCase):
    def setUp(self):
        self.start_client()

    def start_client(self, version="0.2.1", extra="", unavailable=None):
        self.login(before_login=FAKES + f' installed="{version}" ' + extra,
                   restricted=True, unavailable=unavailable)
        self.api.emit("PLAYER_ENTERING_WORLD")
        self.db = self.g.LootFlowUpdatesDB

    def tick(self, seconds=15):
        self.api.advance(seconds)
        t = self.ctrl.expenseTimer
        t.Fire(t, "OnUpdate", seconds)

    def receive(self, version, channel="GUILD", sender="Vale Blue", key=PREFIX):
        self.api.emit("CHAT_MSG_ADDON", key, version, channel, sender)

    def messages(self):
        return [tuple(row.values()) for row in self.g.sent.values()]

    def notices(self):
        return [line for line in self.g.lines.values() if " detected." in line]

    def settings(self):
        self.g.SlashCmdList.LOOTFLOW("settings")
        return self.ctrl.dashboard.preferences.updates

    def test_numeric_compare_and_one_local_line_for_a_burst(self):
        self.receive("0.2.9")
        self.receive("0.2.10", "PARTY")
        self.receive("0.2.4")
        self.tick(4)
        self.assertEqual(self.notices(), [])
        self.tick(1)
        line, = self.notices()
        for expected in ("Brilliant", "LootFlow", "v0.2.10", "v0.2.1.", "CurseForge", "GitHub Releases"):
            self.assertIn(expected, line)
        self.assertNotIn("Vale", line)
        self.receive("0.2.10")
        self.tick()
        self.assertEqual(len(self.notices()), 1)
        self.receive("0.3.0")
        self.tick()
        self.assertEqual(len(self.notices()), 2)
        self.assertEqual(len(self.api.actions), 0)
        self.assertEqual(plain_data(self.db), dict(version=1, enabled=True, seen="0.3.0", shown="0.3.0"))

    def test_opt_out_cancels_both_directions_and_preserves_reset_transport(self):
        self.receive("0.2.2")
        button = self.settings()
        self.assertTrue(button.check.shown)
        click(button)
        self.assertFalse(button.check.shown)
        self.assertFalse(self.db.enabled)
        self.assertTrue(self.ctrl.resetChannel)
        self.assertTrue(self.g.prefixes.LootFlowReset1)
        self.receive("0.2.3")
        self.api.emit("GROUP_ROSTER_UPDATE")
        self.tick()
        self.assertIsNone(self.db.seen)
        self.assertEqual(self.messages(), [])
        click(button)
        self.tick()
        self.assertEqual(self.notices(), [])
        self.assertEqual(len(self.messages()), 2)

    def test_disabled_on_login_and_status_is_local(self):
        self.start_client(extra="LootFlowUpdatesDB={version=1,enabled=false}")
        self.assertIsNone(self.g.prefixes[PREFIX])
        self.g.SlashCmdList.LOOTFLOW("version")
        self.assertIn("sharing off", self.g.lines[1])
        click(self.settings())
        self.g.SlashCmdList.LOOTFLOW(" VERSION ")
        self.assertIn("No newer version seen", self.g.lines[2])
        self.receive("0.2.2")
        self.g.SlashCmdList.LOOTFLOW("version")
        self.assertIn("v0.2.2", self.g.lines[3])
        self.assertIsNone(self.db.shown)
        self.assertEqual(self.messages(), [])

    def test_recovery_alt_dedup_and_upgrade(self):
        self.g.locked = True
        self.receive("0.2.2")
        self.tick()
        self.assertEqual(self.notices(), [])
        self.assertIsNone(self.db.shown)
        pending = 'LootFlowUpdatesDB={version=1,enabled=true,seen="0.2.2"}'
        self.start_client(extra=pending)
        self.tick()
        self.assertEqual(len(self.notices()), 1)
        self.start_client(extra=pending + ' LootFlowUpdatesDB.shown="0.2.2"')
        self.receive("0.2.2")
        self.tick()
        self.assertEqual(self.notices(), [])
        self.start_client("0.2.2", pending)
        self.tick()
        self.assertEqual(self.notices(), [])

    def test_run_combat_and_lockdown_defer_until_safe(self):
        self.enter()
        click(self.p.play)
        self.receive("0.2.2")
        self.tick()
        self.assertEqual(self.notices(), [])
        click(self.p.play)
        self.g.fighting = True
        self.tick()
        self.g.fighting, self.g.locked = False, True
        self.tick()
        self.assertEqual(self.notices(), [])
        self.g.locked = False
        self.tick()
        self.assertEqual(len(self.notices()), 1)
        self.assertEqual(self.ctrl.session.state, "paused")

    def test_invalid_unreadable_self_and_unrelated_packets(self):
        self.tick()
        for bad in ("", "00.2.8", "0.2.02", "0.2.2-dev", "0.2.2-beta", "0.2.3\n",
                    "v0.2.8", "0.2.8|H", "0.2", "99999.0.0", "opaque", "9"*240, 1, None):
            self.receive(bad)
        for channel in ("WHISPER", "SAY", "CHANNEL", "INSTANCE_CHAT", "RAID", "opaque"):
            self.receive("0.2.2", channel)
        for sender in ("", None, "Vale", "Vale Green", "Vale Green-Realm", "opaque"):
            self.receive("0.2.2", sender=sender)
        for key in ("opaque", "LootFlowReset1", "Other"):
            self.receive("0.2.2", key=key)
        self.receive("0.2.1")
        self.tick()
        self.assertIsNone(self.db.seen)
        self.assertEqual(self.notices(), [])
        self.assertEqual(len(self.messages()), 2)

    def test_channel_changes_throttle_and_only_advertise_installed(self):
        self.receive("0.3.0")
        self.tick()
        self.assertCountEqual(self.messages(), [(PREFIX, "0.2.1", ch) for ch in ("GUILD", "PARTY")])
        for _ in range(10):
            self.api.emit("GROUP_ROSTER_UPDATE")
            self.receive("0.2.0")
        self.tick()
        self.assertEqual(len(self.messages()), 2)
        self.receive("0.2.1")
        self.g.raid = True
        self.api.emit("GROUP_ROSTER_UPDATE")
        self.tick()
        self.assertEqual(self.messages()[-1], (PREFIX, "0.2.1", "RAID"))
        self.tick(70)
        self.receive("0.2.0")
        self.receive("0.2.1")
        self.tick()
        self.assertEqual(len(self.messages()), 3)
        for _ in range(10):
            self.receive("0.2.0")
        self.tick()
        self.assertEqual(len(self.messages()), 4)
        self.assertEqual(self.messages()[-1], (PREFIX, "0.2.1", "GUILD"))

    def test_late_joiners_share_one_deferred_reply(self):
        self.start_client("0.2.2", "party=false")
        self.tick()
        for _ in range(10):
            self.receive("0.2.1")
        self.tick(59)
        self.assertEqual(self.messages(), [(PREFIX, "0.2.2", "GUILD")])
        self.tick(6)
        self.tick(120)
        self.assertEqual(self.messages(), [(PREFIX, "0.2.2", "GUILD")]*2)

    def test_leaving_dungeon_displays_pending_notice_between_runs(self):
        self.enter()
        click(self.p.play)
        self.receive("0.2.2")
        self.tick()
        self.assertFalse(self.notices())
        self.g.dungeon = None
        self.api.emit("ZONE_CHANGED_NEW_AREA")
        self.tick()
        self.assertEqual(self.ctrl.session.state, "running")
        self.assertIsNone(self.ctrl.session.current)
        self.assertEqual(len(self.notices()), 1)

    def test_leaving_and_solo_are_silent(self):
        self.g.party = self.g.guild = False
        self.api.emit("PLAYER_GUILD_UPDATE")
        self.tick()
        self.receive("0.2.3")
        self.assertIsNone(self.db.seen)
        self.g.party = True
        self.api.emit("GROUP_ROSTER_UPDATE")
        self.g.party = False
        self.tick()
        self.assertEqual(self.messages(), [])

    def test_unknown_saved_data_and_unavailable_transport(self):
        for raw in ('{version=2}', '{version=1,enabled="yes"}', '{version=1,enabled=true,other=2}',
                    '{version=1,enabled=true,seen="broken"}', '{version=1,enabled=true,shown="0.3.0"}'):
            self.start_client(extra="LootFlowUpdatesDB="+raw)
            self.assertEqual(plain_data(self.db), plain_data(self.c.lua.eval(raw)))
            self.assertIsNone(self.g.prefixes[PREFIX])
            self.assertFalse(self.settings().enabled)
        for extra in ("C_ChatInfo=nil", "C_ChatInfo.RegisterAddonMessagePrefix=function() error('off') end"):
            self.start_client(extra=extra)
            self.tick()
            self.assertEqual(self.messages(), [])
        self.start_client(unavailable="CHAT_MSG_ADDON")
        self.tick()
        self.assertEqual(self.messages(), [])

    def test_dev_and_unreleased_manifests_are_silent(self):
        for version in ("0.2.0", "0.2.1-dev", "0.3.0-alpha", "", "opaque"):
            self.start_client(version)
            self.receive("0.3.1")
            self.tick()
            self.assertIsNone(self.g.prefixes[PREFIX])
            self.assertEqual(self.messages(), [])
            self.assertEqual(self.notices(), [])
            self.g.SlashCmdList.LOOTFLOW("version")
            self.assertIn("inactive", self.g.lines[1])
