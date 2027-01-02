"""Check the versioned ZIP independently before executing packaged Lua."""
import hashlib
import runpy
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile

from client import ROOT
import run

VERSION = "0.2.1"
PACKAGE = ROOT / "dist" / f"LootFlow-{VERSION}-forever.zip"
EXPECTED = [
    "LootFlow/BRANDING.txt", "LootFlow/Bootstrap.lua", "LootFlow/Client/Controller.lua", "LootFlow/Client/Kills.lua",
    "LootFlow/Client/Messages.lua", "LootFlow/Client/Resets.lua", "LootFlow/Client/Trinkets.lua", "LootFlow/Client/Updates.lua", "LootFlow/Core/Clock.lua", "LootFlow/Core/Dungeons.lua", "LootFlow/Core/Expenses.lua", "LootFlow/Core/Farms.lua", "LootFlow/Core/Feed.lua", "LootFlow/Core/Inspection.lua", "LootFlow/Core/Lockouts.lua", "LootFlow/Core/Loot.lua", "LootFlow/Core/Overview.lua",
    "LootFlow/Core/Session.lua", "LootFlow/Core/Statistics.lua", "LootFlow/Core/Updates.lua",
    "LootFlow/Core/Valuation.lua", "LootFlow/LICENSE.txt", "LootFlow/LootFlow.toc",
    "LootFlow/Media/BarlowSemiCondensed-Medium.ttf", "LootFlow/Media/BarlowSemiCondensed-SemiBold.ttf",
    "LootFlow/Media/Brilliant.tga", "LootFlow/Media/Dashboard.tga", "LootFlow/Media/Graphite.tga", "LootFlow/Media/OFL.txt",
    "LootFlow/Pricing/Providers.lua", "LootFlow/Pricing/Rules.lua",
    "LootFlow/Storage/History.lua", "LootFlow/Storage/Session.lua",
    "LootFlow/UI/Bar.lua", "LootFlow/UI/CategoryBrowser.lua", "LootFlow/UI/Companion.lua", "LootFlow/UI/Dashboard.lua", "LootFlow/UI/Expenses.lua", "LootFlow/UI/FarmPicker.lua", "LootFlow/UI/Farms.lua", "LootFlow/UI/Feed.lua", "LootFlow/UI/Loot.lua", "LootFlow/UI/Minimap.lua", "LootFlow/UI/Panel.lua", "LootFlow/UI/PanelModel.lua", "LootFlow/UI/PriceEditor.lua",
    "LootFlow/UI/RouteBuilder.lua", "LootFlow/UI/Sessions.lua", "LootFlow/UI/Settings.lua", "LootFlow/UI/Statistics.lua", "LootFlow/UI/Unlock.lua", "LootFlow/UI/Values.lua",
]


def validate(archive):
    # Exact ordered inventory also rejects duplicates, nested roots and traversal.
    if archive.namelist() != EXPECTED:
        raise ValueError("Unexpected ZIP inventory")
    for entry in EXPECTED:
        name = entry.removeprefix("LootFlow/")
        source = {"LICENSE.txt": ROOT / "LICENSE", "BRANDING.txt": ROOT / "BRANDING.txt"}.get(name, ROOT / "src" / name)
        if archive.read(entry) != source.read_bytes():
            raise ValueError(f"Stale or changed ZIP entry: {entry}")


class Package(unittest.TestCase):
    def test_brilliant_panel_mark(self):
        with ZipFile(PACKAGE) as z:
            atlas = z.read("LootFlow/Media/Graphite.tga")
        # Preserve every edge and gap of the original single-colour tile.
        tile = b"".join(atlas[i:i+128] for i in (18+(127-y)*512 for y in range(32)))
        self.assertEqual(hashlib.sha256(tile[3::4]).hexdigest(),
                         "6cb8b7a26ec27d7ee4803fd2e2cd93a4e873e0c57028a8d6b7762f68163a1b24")
        mint, gold = (208, 222, 148, 255), (114, 202, 255, 255)
        centre = [tuple(tile[i:i+4]) for i in range(16*4, len(tile), 128)]
        self.assertEqual([centre[y] for y in (8, 16, 23)], [mint, gold, mint])
        # Bottom-up BGRA. Sample through the centre of the 21-unit header mark.
        alpha = [atlas[18 + 4*((127-int((y+.5)*32/21))*128+16) + 3] for y in range(21)]
        bands = [a >= 128 for a in alpha]
        self.assertEqual(sum(on and not prev for prev, on in zip([False]+bands, bands)), 3)
        self.assertFalse(bands[0] or bands[-1])

    def test_drawer_crop_preserves_gold_ribbon_mark(self):
        with ZipFile(PACKAGE) as z:
            data = z.read("LootFlow/Media/Brilliant.tga")
        self.assertEqual(len(data), 18 + 64 * 64 * 4)
        alpha = data[21::4]
        self.assertEqual(hashlib.sha256(alpha).hexdigest(),
                         "a32e82cf655cdd3f6c4bb57442f68272679f239255a0fdf2b3cf8c521c114bd1")
        # Sample the original diamond on both sides of the gold stream.
        mint, gold = (208, 222, 148, 255), (114, 202, 255, 255)
        column = [tuple(data[i:i+4]) for i in range(18+32*4, len(data), 64*4)]
        self.assertEqual([column[63-y] for y in (18, 33, 45)], [mint, gold, mint])
        for i, a in enumerate(alpha):
            if a:
                self.assertTrue(4 <= i % 64 < 60 and 4 <= i // 64 < 60)
        centre = [a >= 128 for a in alpha[32::64]]
        self.assertEqual(sum(on and not prev for prev, on in zip([False]+centre, centre)), 3)

    def test_distribution_notices(self):
        with ZipFile(PACKAGE) as z:
            self.assertIn(b"MIT License", z.read("LootFlow/LICENSE.txt"))
            self.assertIn(b"Original Brilliant", z.read("LootFlow/BRANDING.txt"))

    def test_graphite_assets(self):
        icons = runpy.run_path(str(ROOT / "scripts/icons.py"))
        with ZipFile(PACKAGE) as z:
            self.assertEqual(z.read("LootFlow/Media/Graphite.tga"), icons["sheet"]())
            self.assertEqual(z.read("LootFlow/Media/Dashboard.tga"), icons["dashboard"]())
            self.assertEqual(z.read("LootFlow/Media/Brilliant.tga"), icons["minimap"]())
            self.assertIn(b"SIL OPEN FONT LICENSE", z.read("LootFlow/Media/OFL.txt"))
            for entry in EXPECTED:
                if entry.endswith(".ttf"):
                    self.assertTrue(z.read(entry).startswith(bytes([0, 1, 0, 0])))

    def test_inventory_and_manifest(self):
        with ZipFile(PACKAGE) as z:
            validate(z)
            toc = z.read("LootFlow/LootFlow.toc").decode("utf-8").splitlines()
            self.assertEqual([line for line in toc if line.startswith("## Version:")],
                             [f"## Version: {VERSION}"])
            self.assertIn("## Notes: Gold Farming & Profit Tracker", toc)
            self.assertFalse(any("development build" in line for line in toc))
            self.assertIn("## Interface: 16001", toc)
            self.assertIn("## Title: LootFlow", toc)
            self.assertEqual([line for line in toc if line.startswith("## IconTexture:")],
                             [r"## IconTexture: Interface\AddOns\LootFlow\Media\Brilliant.tga"])
            self.assertIn("## SavedVariablesPerCharacter: LootFlowSessionDB, LootFlowEntriesDB, LootFlowLayoutDB, LootFlowItemLinksDB", toc)
            self.assertIn("## SavedVariables: LootFlowPricingDB, LootFlowHistoryDB, LootFlowCategoryDB, LootFlowMembershipDB, LootFlowExpenseDB, LootFlowUpdatesDB", toc)
            self.assertIn("## OptionalDeps: Auctionator, TradeSkillMaster", toc)
            loaded = ["LootFlow/" + line.strip() for line in toc if line.strip() and not line.startswith("#")]
            self.assertCountEqual(loaded, [path for path in EXPECTED if path.endswith(".lua")])
            self.assertCountEqual(loaded, ["LootFlow/" + p.relative_to(ROOT / "src").as_posix()
                                           for p in (ROOT / "src").rglob("*.lua")])

    def test_reject_bad_inventory(self):
        for extra in ("../escape.lua", "LootFlow/test.lua", "lootflow/Bootstrap.lua"):
            with self.subTest(extra=extra), tempfile.TemporaryFile() as temp:
                with ZipFile(temp, "w") as z:
                    for entry in EXPECTED:
                        z.writestr(entry, "")
                    z.writestr(extra, "")
                    with self.assertRaisesRegex(ValueError, "inventory"):
                        validate(z)

    def test_release_identity(self):
        builder = runpy.run_path(str(ROOT / "scripts" / "package.py"))
        self.assertEqual(builder["OUTPUT"], PACKAGE)
        if not VERSION.endswith("-dev"):
            notes = (ROOT / "docs" / "releases" / f"v{VERSION}.md").read_text("utf-8")
            self.assertIn(f"LootFlow v{VERSION}", notes)
            self.assertIn(PACKAGE.name, notes)
        for invalid in ("", "## Version: ../bad", "## Version: 0.1.0\n## Version: 0.1.1"):
            with self.assertRaises(ValueError):
                builder["manifest_version"](invalid)

    def test_reproducible_build(self):
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "repeat.zip"
            builder = runpy.run_path(str(ROOT / "scripts" / "package.py"))
            builder["build"](output)
            self.assertEqual(PACKAGE.read_bytes(), output.read_bytes())


class Extracted:
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        with ZipFile(PACKAGE) as archive:
            validate(archive)
            archive.extractall(temp.name)
        cls.source = Path(temp.name) / "LootFlow"


class PackagedFoundation(Extracted, run.Foundation):
    pass


class PackagedCalculations(Extracted, run.Calculations):
    pass


class PackagedPanel(Extracted, run.Panel):
    pass


class PackagedFeed(Extracted, run.Feed):
    pass


class PackagedIntegration(Extracted, run.Integration):
    pass


class PackagedRecovery(Extracted, run.Recovery):
    pass


class PackagedPricing(Extracted, run.Pricing):
    pass


class PackagedUpdates(Extracted, run.UpdateNotices):
    pass


class PackagedTracking(Extracted, run.Tracking):
    pass


class PackagedLoot(Extracted, run.Loot):
    pass


class PackagedFarms(Extracted, run.Farms):
    pass


class PackagedTrinkets(Extracted, run.Trinkets):
    pass


class PackagedSessions(Extracted, run.Sessions):
    pass


class PackagedExpenses(Extracted, run.Expenses):
    pass


class PackagedStatistics(Extracted, run.Statistics):
    pass


class PackagedOverview(Extracted, run.Overview):
    pass


if __name__ == "__main__":
    unittest.main(verbosity=2)
