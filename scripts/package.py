"""Build a versioned WoW Forever archive. No deployment or publishing."""
import hashlib
import re
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "src"
NOTICES = {"LICENSE.txt": ROOT / "LICENSE", "BRANDING.txt": ROOT / "BRANDING.txt"}
FILES = (
    *NOTICES,
    "LootFlow.toc", "Bootstrap.lua", "Core/Clock.lua", "Core/Valuation.lua",
    "Core/Session.lua", "UI/PanelModel.lua", "UI/Panel.lua",
    "Client/Messages.lua", "Client/Trinkets.lua", "Client/Controller.lua",
    "Storage/Session.lua", "Storage/History.lua", "Core/Overview.lua", "Core/Inspection.lua", "Core/Dungeons.lua", "Core/Farms.lua", "Core/Feed.lua", "Core/Loot.lua", "UI/Dashboard.lua", "UI/Sessions.lua", "UI/FarmPicker.lua", "UI/RouteBuilder.lua", "UI/Companion.lua", "UI/Farms.lua", "UI/Feed.lua", "UI/Loot.lua", "UI/Settings.lua",
    "Pricing/Providers.lua", "Pricing/Rules.lua", "UI/PriceEditor.lua", "UI/CategoryBrowser.lua",
    "UI/Values.lua", "UI/Bar.lua", "UI/Unlock.lua", "UI/Minimap.lua",
    "Core/Lockouts.lua", "Client/Kills.lua", "Client/Resets.lua",
    "Core/Updates.lua", "Client/Updates.lua",
    "Core/Expenses.lua", "UI/Expenses.lua",
    "Core/Statistics.lua", "UI/Statistics.lua",
    "Media/Brilliant.tga", "Media/Dashboard.tga", "Media/Graphite.tga", "Media/OFL.txt",
    "Media/BarlowSemiCondensed-Medium.ttf", "Media/BarlowSemiCondensed-SemiBold.ttf",
)


def manifest_version(text):
    versions = [line.partition(":")[2].strip() for line in text.splitlines()
                if line.startswith("## Version:")]
    if len(versions) != 1 or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:-dev)?", versions[0]):
        raise ValueError("Expected one numeric addon version with optional -dev suffix")
    return versions[0]


VERSION = manifest_version((SOURCE / "LootFlow.toc").read_text(encoding="utf-8"))
OUTPUT = ROOT / "dist" / f"LootFlow-{VERSION}-forever.zip"


def build(output=OUTPUT):
    output.parent.mkdir(exist_ok=True, parents=True)
    with ZipFile(output, "w") as archive:
        for entry in sorted(FILES):
            path = NOTICES.get(entry, SOURCE / entry)
            base = ROOT if entry in NOTICES else SOURCE
            if not path.resolve().is_relative_to(base.resolve()):
                raise ValueError(f"Outside source directory: {entry}")
            data = (path.read_bytes() if path.suffix in (".ttf", ".tga")
                    else path.read_text(encoding="utf-8").encode("utf-8"))
            info = ZipInfo("LootFlow/" + entry, (1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data, compress_type=ZIP_DEFLATED)


if __name__ == "__main__":
    build()
    print(OUTPUT.name, hashlib.sha256(OUTPUT.read_bytes()).hexdigest())
