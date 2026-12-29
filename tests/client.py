"""Isolated test client for trusted LootFlow sources and local test fixtures."""
from pathlib import Path

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


class Client:
    def __init__(self, source=ROOT / "src"):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        if self.lua.eval("_VERSION") != "Lua 5.1":
            raise RuntimeError("LootFlow tests require the Lua 5.1 backend")
        self.addon = self.lua.table()
        self.api = self.lua.execute((ROOT / "tests" / "fake_client.lua").read_text("utf-8"))
        self.loaded = []
        manifest = (source / "LootFlow.toc").read_text("utf-8-sig")
        for line in manifest.splitlines():
            entry = line.strip()
            if not entry or entry.startswith("#"):
                continue
            path = (source / entry).resolve()
            if not path.is_relative_to(source.resolve()) or path.suffix != ".lua":
                raise ValueError(f"Unexpected manifest entry {entry}")
            self.lua.execute(path.read_text("utf-8"), "LootFlow", self.addon, name="@" + entry)
            self.loaded.append(entry)

    def start(self):
        self.api.emit("ADDON_LOADED", "LootFlow")
        return self.addon.sessionClock
