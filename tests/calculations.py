"""Exercise the Lua calculation engine using synthetic observations only."""
import random
import unittest

from lupa.lua51 import LuaError

from client import Client, ROOT


class Calculations(unittest.TestCase):
    source = ROOT / "src"

    def setUp(self):
        c = Client(self.source)
        c.start()
        self.core = c.addon
        self.advance = c.api.advance
        self.table = c.lua.table_from
        self.now = c.lua.globals().GetTime
        self.s = self.core.StartSession(self.now, "A")
        self.vendor = self.table(["vendor"])

    def drop(self, event, count, item, **quotes):
        return self.s.Record(self.s, event, "loot", count, item, self.vendor, self.table(quotes))

    def test_sunken_temple(self):
        s = self.s
        s.SetExpense(s, "supplies", 50000)
        # Synthetic split of the documented totals. Gaps add up to 03:12.
        for i, duration in enumerate([491, 514, 496, 522]):
            if i:
                s.Location(s, None)
                self.advance(64)
                s.Location(s, chr(65 + i))
            s.Record(s, f"coins{i}", "coins", [78150, 80200, 75100, 79150][i])
            s.Record(s, f"kills{i}", "kills", [87, 85, 88, 87][i])
            self.drop(f"leather{i}", 35, 8170, vendor=2500)
            self.drop(f"gear{i}", 1, 90001, vendor=44900)
            self.drop(f"rune{i}", [1, 2, 1, 2][i], 12662, vendor=0)
            self.advance(duration)
        self.assertEqual(len(s.runs), 4)
        self.assertEqual([self.core.Totals(s.runs[i]).seconds for i in range(1, 5)],
                         [491, 514, 496, 522])
        self.assertEqual(s.total.coins, 312600)
        self.assertEqual(s.total.vendor, 529600)
        self.assertEqual(s.total.kills, 347)
        s.Reprice(s, 12662, self.table({"personal": 100000}), self.vendor, self.table({}))
        self.assertEqual(s.current.personal, 200000)
        self.assertEqual(s.current.costs, 0)
        self.assertEqual(s.total.personal, 600000)
        self.assertEqual(self.core.SortedLoot(s.current)[1].item, 12662)
        for costs, personal, copper, silver_rate in [
            (False, False, 842200, 13688), (True, False, 792200, 12875),
            (True, True, 1392200, 22627), (False, True, 1442200, 23440),
        ]:
            with self.subTest(costs=costs, personal=personal):
                t = self.core.Totals(s.total, costs, personal)
                self.assertEqual(t.seconds, 2215)
                self.assertEqual(t.display, copper)
                self.assertAlmostEqual(t.displayRate, copper * 3600 / 2215)
                self.assertEqual(round(t.displayRate / 100), silver_rate)
                self.assertEqual(round(t.financialRate / 100), 12875 if costs else 13688)

    def test_reentry_pause_and_fresh_runs(self):
        s = self.s
        self.advance(60)
        s.Location(s, None)
        self.advance(180)
        s.Location(s, "A")
        self.advance(20)
        s.Pause(s)
        self.advance(500)
        self.assertFalse(self.drop("paused", 1, 1, vendor=100))
        self.assertFalse(s.Record(s, 2, "coins", 20))
        self.assertFalse(s.Record(s, 3, "kills", 1))
        self.assertFalse(s.SetExpense(s, 1, 10))
        s.Location(s, "B")
        self.advance(300)
        s.Resume(s)
        self.assertFalse(self.drop("paused", 1, 1, vendor=100))
        self.advance(30)
        self.assertEqual(len(s.runs), 2)
        self.assertEqual(self.core.Totals(s.runs[1]).seconds, 80)
        self.assertEqual(self.core.Totals(s.current).seconds, 30)
        self.assertEqual(self.core.Totals(s.total).seconds, 290)
        self.assertEqual(self.core.Totals(s.total).net, 0)
        self.assertEqual(s.total.kills, 0)
        for instance in "CDEF":
            s.Location(s, instance)
        self.assertEqual(len(s.runs), 6)
        self.assertEqual(s.state, "running")

    def test_outdoors_stacks_duplicates_and_sales(self):
        self.s = s = self.core.StartSession(self.now)
        self.assertTrue(self.drop(1, 15, 8170, vendor=2500))
        self.assertTrue(self.drop(2, 15, 8170, vendor=2500))
        self.assertFalse(self.drop(2, 15, 8170, vendor=2500))
        self.drop(3, 5, 8170, vendor=2500)
        self.drop(4, 1, 90002, vendor=75000)
        self.assertFalse(s.Record(s, 5, "sale", 162500))
        self.assertFalse(s.Record(s, 6, "wallet", 162500))
        row = self.core.SortedLoot(s.total)[1]
        self.assertEqual((row.item, row.quantity, row.value), (8170, 35, 87500))
        self.assertEqual(s.total.vendor, 162500)
        self.assertEqual(len(s.runs), 0)

    def test_reprice_and_freeze(self):
        s = self.s
        self.drop(1, 10, 8170, vendor=2000)
        s.Location(s, "B")
        self.drop(2, 10, 8170, vendor=1200)
        self.assertEqual(s.total.vendor, 32000)
        rule = self.table(["auctionator", "tsmMin"])
        quotes = self.table({"auctionator": 1400, "tsmMin": 1500, "vendor": 3000})
        s.Reprice(s, 8170, rule, self.vendor, quotes)
        self.assertEqual(s.total.market, 30000)
        self.assertEqual(s.total.vendor, 0)
        for i in (1, 2):
            self.assertEqual(s.runs[i].market, 15000)
        self.assertEqual(s.batches[1].observedPrice, 2000)
        self.assertEqual(s.batches[2].observedSource, "vendor")
        self.assertEqual(s.batches[1].source, "tsmMin")
        quotes.tsmMin = 1800
        self.advance(10)
        s.Stop(s)
        s.Stop(s)
        s.Resume(s)
        self.advance(1000)
        self.assertFalse(s.Reprice(s, 8170, rule, self.vendor, quotes))
        self.assertFalse(s.SetExpense(s, 1, 300))
        self.assertFalse(self.drop(3, 1, 8170, vendor=9000))
        self.assertEqual(self.core.Totals(s.total).seconds, 10)
        self.assertEqual(self.core.Totals(s.current).seconds, 10)
        self.assertEqual(s.total.market, 30000)

    def test_override_future_drops_personal_replaces_and_inherit(self):
        s = self.s
        s.Reprice(s, 1, self.table(["tsm"]), self.vendor, self.table({}))
        self.drop(1, 2, 1, vendor=50, tsm=200)
        self.drop(2, 1, 2, vendor=100, tsm=500)
        self.assertEqual(s.total.market, 400)
        self.assertEqual(s.total.vendor, 100)
        s.Reprice(s, 1, self.table({"personal": 150}), self.vendor, self.table({}))
        self.assertEqual(s.total.market, 0)
        self.assertEqual(s.total.personal, 300)
        s.Reprice(s, 1, None, self.vendor, self.table({"vendor": 80}))
        self.drop(3, 1, 1, vendor=90, tsm=500)
        self.assertEqual(s.total.personal, 0)
        self.assertEqual(s.total.vendor, 350)

    def test_pending_resolution_after_reset(self):
        s = self.s
        self.drop(1, 3, 1)
        self.drop(2, 2, 2, vendor=0)
        self.assertEqual(s.total.pending, 3)
        s.Location(s, "B")
        quote = self.table({"vendor": 400})
        self.assertFalse(s.Resolve(s, 2, quote))
        self.assertTrue(s.Resolve(s, 1, quote))
        self.assertFalse(s.Resolve(s, 1, quote))
        self.assertEqual(s.runs[1].vendor, 1200)
        self.assertEqual(s.current.vendor, 0)
        self.assertEqual(s.total.pending, 0)
        self.drop(3, 4, 3)
        s.Stop(s)
        self.assertFalse(s.Resolve(s, 3, quote))
        self.assertEqual(s.total.pending, 4)

    def test_running_totals_match_rebuilt_ledger(self):
        rng = random.Random(8170)
        s = self.s
        ledger, rules = [], {}
        for i in range(300):
            run = i // 30 + 1
            if i % 30 == 0 and i:
                s.Location(s, str(run))
            item = rng.randrange(1, 7)
            quotes = {"vendor": rng.randrange(100), "market": rng.randrange(200)}
            if i % 4:
                count = rng.randrange(1, 21)
                self.drop(i, count, item, **quotes)
                field = rules.get(item, "vendor")
                price = 37 if field == "personal" else quotes[field]
                ledger.append([run, item, count, field, price])
            else:
                field = rules[item] = rng.choice(["vendor", "market", "personal"])
                rule = {"vendor": None, "market": self.table(["market"]),
                        "personal": self.table({"personal": 37})}[field]
                s.Reprice(s, item, rule, self.vendor, self.table(quotes))
                for entry in ledger:
                    if entry[1] == item:
                        entry[3:] = [field, 37 if field == "personal" else quotes[field]]
            for index in range(run + 1):
                scope = s.runs[index] if index else s.total
                expected = dict(vendor=0, market=0, personal=0)
                for owner, _, qty, category, unit in ledger:
                    if index == 0 or index == owner:
                        expected[category] += qty * unit
                self.assertEqual({key: scope[key] for key in expected}, expected, (i, index))

    def test_expense_corrections_negative_and_zero_time(self):
        s = self.s
        self.assertIsNone(self.core.Totals(s.total).displayRate)
        s.SetExpense(s, "start", 200000)
        s.SetExpense(s, "refresh", 120000, 1)
        s.SetExpense(s, "refresh", 100000, 1)
        self.advance(5400)
        self.assertEqual(self.core.Totals(s.total, True).displayRate, -200000)
        self.assertEqual(s.current.costs, 100000)
        s.Record(s, 1, "coins", 2400000)
        self.assertEqual(self.core.Totals(s.total, True).displayRate, 1400000)
        self.assertEqual(self.core.Totals(s.total).displayRate, 1600000)
        s.SetExpense(s, "refresh", 0)
        self.assertEqual(s.current.costs, 0)
        self.assertEqual(s.total.costs, 200000)
        for bad in (-1, 1.5):
            with self.assertRaises(LuaError):
                s.SetExpense(s, "start", bad)
        self.assertEqual(s.total.costs, 200000)
