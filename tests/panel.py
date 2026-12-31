import re
import unittest

from client import Client, ROOT


def temple(source):
    client = Client(source)
    client.start()
    for file in ("frames.lua", "temple.lua"):
        script = (ROOT / "tests" / file).read_text("utf-8")
        result = client.lua.execute(script, client.addon, client.api, name="@" + file)
    return client, *result


def click(widget):
    widget.Fire(widget, "OnClick")


def confirm(panel, widget):
    click(widget)
    click(panel.confirmation.accept)


def plain(field):
    text = re.sub(r"\|T[^|]+Graphite\.tga:12:12:0:0:128:128:96:128:64:96\|t", "◇", field.text)
    return re.sub(r"\|c[0-9a-f]{8}|\|r", "", text)


class Panel(unittest.TestCase):
    source = ROOT / "src"

    def setUp(self):
        self.c, self.p, self.s, self.events = temple(self.source)

    def test_graphite_style_and_controls(self):
        p = self.p
        self.assertTrue(p.fields.rate.fontPath.endswith("SemiBold.ttf"))
        self.assertTrue(p.rows[1].title.fontPath.endswith("Medium.ttf"))
        self.assertEqual([round(p.rateTitle.color[i]*255) for i in range(1,4)], [148,222,208])
        self.assertEqual(p.mark.symbol, "mark")
        self.assertEqual((p.mark.w, p.mark.h), (21, 21))
        self.assertEqual([p.mark.coords[i] for i in range(1, 5)], [0, .25, 0, .25])
        self.assertIsNone(p.mark.tint)
        self.assertEqual((p.mark.layer, p.live.layer), ("OVERLAY", "OVERLAY"))
        self.assertEqual((p.rows[1].title.size, p.rows[1].quantity.size, p.rows[1].price.size),
                         (13, 12, 13))
        self.assertEqual((p.fields.rate.size, p.fields.time.size), (32, 24))
        self.assertEqual((p.frame.w, p.frame.h, p.count), (320, 487, 7))
        self.assertTrue(p.live.shown and p.runTab.underline.shown)
        self.assertEqual(p.actionIcon.symbol, "pause")
        click(p.play)
        self.assertFalse(p.live.shown)
        self.assertEqual(p.actionIcon.symbol, "play")
        click(p.toggle)
        self.assertEqual(p.chevron.symbol, "right")
        self.c.lua.globals().failCustomFonts = True
        p.options.zone = "Zul'Farrak"
        p.Refresh(p)
        self.assertEqual(p.fields.zone.fontPath, "test")

    def test_panel_total_keeps_clear_of_label_and_divider(self):
        p = self.p
        for expenses in (False, True):
            p.options.expenses = expenses
            for width in (300, 310, 320, 480, 300):
                p.layout.geometry = self.c.lua.table(panel=self.c.lua.table(width=width))
                p.ApplyGeometry(p)
                label, total = p.fields.label, p.fields.total
                self.assertEqual(label.text, "Net profit" if expenses else "Gold total")
                self.assertEqual(total.x - (label.x + label.w), 6)
                self.assertEqual(total.x + total.w, width - 105)

    def test_tracker_fills_meet_at_shared_pixel_edges(self):
        p = self.p
        self.c.lua.execute("function GetPhysicalScreenSize() return 3440, 1440 end")
        for mode in ("panel", "compact", "bar"):
            for scale, opacity in ((90, 100), (125, 50), (100, 75)):
                p.layout.geometry = self.c.lua.table()
                p.layout.geometry[mode] = self.c.lua.table(scale=scale, opacity=opacity)
                p.SetLayout(p, mode)
                if mode == "panel":
                    click(p.toggle)
                    bands = [p.backgrounds[i] for i in range(1, 5)]
                elif mode == "compact":
                    bands = [p.compact.header, p.compact.body, p.compact.footer]
                else:
                    bands = [p.bar.body]
                frame = p.frame
                factor = frame.GetEffectiveScale(frame) * 1440 / 1080
                top = 0
                for band in bands:
                    self.assertEqual(band.x, 0)
                    self.assertAlmostEqual(band.y, top)
                    self.assertAlmostEqual(band.w * factor, int(frame.w * factor + .5))
                    self.assertAlmostEqual(band.alpha, opacity / 100)
                    top = band.y + band.h
                self.assertAlmostEqual(top * factor, int(frame.h * factor + .5))
                edges = [child for child in frame.children.values()
                         if child.kind == "texture" and child.layer == "OVERLAY"]
                sides = [e for e in edges if abs(e.h - top) < .001]
                self.assertEqual(len(sides), 2)
                self.assertEqual(min(e.x for e in sides), 0)
                self.assertAlmostEqual(max(e.x + e.w for e in sides), bands[0].w)
                self.assertTrue(any(abs(e.y + e.h - top) < .001 and e.w == bands[0].w
                                    for e in edges))

    def test_currency_and_scoped_coin(self):
        for amount, expected in [(0, "0c"), (9, "9c"), (99, "99c"), (100, "1s 00c"),
                                 (6500, "65s 00c"), (-1307, "-13s 07c"),
                                 (9999, "99s 99c"), (10000, "1g 00s")]:
            text = self.c.addon.PanelMoney(amount)
            self.assertEqual(re.sub(r"\|c[0-9a-f]{8}|\|r", "", text), expected)
        self.assertEqual(plain(self.p.coin), "Coin  1g 35s")
        click(self.p.sessionTab)
        self.assertEqual(plain(self.p.coin), "Coin  31g 26s")
        self.assertEqual(self.p.count, 7)
        self.assertLess(self.p.frame.h * self.p.frame.scale, 440)

    def test_browse_prior_runs_while_live_session_continues(self):
        p, s = self.p, self.s
        click(p.runsTab)
        runs = p.runList
        self.assertTrue(runs.shown and p.runsTab.underline.shown)
        self.assertFalse(p.list.shown)
        self.assertEqual([runs.rows[i].index for i in range(1,5)], [4,3,2,1])
        self.assertEqual(runs.average.text, "Average  08:20")
        self.assertEqual(runs.best.text, "Fastest  Run 1 · 08:11")
        self.assertTrue(runs.rows[1].current.shown)
        self.assertEqual(plain(runs.rows[1].gold), plain(p.fields.runGold))
        click(runs.rows[3])
        self.assertTrue(p.detail.shown and p.list.shown)
        self.assertEqual((p.detail.name.text, p.detail.duration.text, p.detail.kills.text),
                         ("Run 2", "08:34", "87 kills"))
        self.assertEqual(plain(p.coin), "Coin  9g 97s")
        self.assertEqual(p.rows[2].title.text, "Thick Leather")
        self.c.api.advance(10)
        s.Record(s, "live", "coins", 10000)
        s.Record(s, "new", "loot", 1, 999, self.c.lua.table_from(["vendor"]),
                 self.c.lua.table(vendor=900000))
        p.Refresh(p)
        self.assertEqual((p.fields.run.text, p.fields.runTime.text, p.fields.time.text),
                         ("RUN 4", "08:52", "37:05"))
        self.assertEqual((p.detail.duration.text, p.rows[1].item), ("08:34", 8170))
        click(p.detail.prev)
        self.assertEqual(p.detail.name.text, "Run 1")
        self.assertFalse(p.detail.prev.enabled)
        click(p.detail.next)
        click(p.detail.next)
        self.assertEqual(p.detail.name.text, "Run 3")
        click(p.detail.next)
        self.assertTrue(p.runTab.underline.shown)
        self.assertFalse(p.detail.shown)
        self.assertEqual(p.rows[1].item, 999)
        self.assertEqual((s.current.index,len(s.runs),len(self.events)), (4,4,0))

    def test_history_header_spacing_and_chevrons(self):
        p = self.p
        click(p.runsTab)
        height = p.frame.h
        click(p.runList.rows[3])
        d = p.detail
        self.assertEqual(p.frame.h, height)
        self.assertEqual((d.prev.arrow.symbol,d.next.arrow.symbol), ("right","right"))
        self.assertAlmostEqual(d.prev.arrow.rotation, 3.14159265)
        self.assertIsNone(d.next.arrow.rotation)
        self.assertGreater(d.prev.arrow.w, p.runList.rows[1].arrow.w)
        self.assertLess(d.fill.color[4], d.line.color[4])
        self.c.lua.execute("function GetPhysicalScreenSize() return 3440, 1440 end")
        for width,scale in ((300,90),(320,100),(480,125),(300,100)):
            p.layout.geometry = self.c.lua.table(panel=self.c.lua.table(width=width,scale=scale))
            p.ApplyGeometry(p)
            self.assertEqual((d.fill.w,d.fill.h), (width-2,d.h))
            self.assertAlmostEqual(d.line.h*d.GetEffectiveScale(d)*1440/1080, 1)
            self.assertGreaterEqual(d.kills.x-(d.duration.x+d.duration.w), 12)
            for left,right in zip((d.prev,d.name,d.duration,d.kills,d.gold),
                                  (d.name,d.duration,d.kills,d.gold,d.next)):
                self.assertLessEqual(left.x+left.w, right.x)
            for field in (d.name,d.duration,d.kills,d.gold):
                self.assertFalse(field.IsTruncated(field))
            self.assertEqual(d.y+d.h, p.list.y)
            self.assertEqual(p.list.h, (p.count-1)*20)
        click(d.prev)
        self.assertFalse(d.prev.enabled)
        self.assertLess(d.prev.alpha,d.next.alpha)
        self.s.runs[1].kills = 1
        p.Refresh(p)
        self.assertEqual(d.kills.text,"1 kill")

    def test_history_highlight_follows_arrows_and_allows_free_scrolling(self):
        p, s = self.p, self.s
        p.SetRows(p,4)
        click(p.runsTab)
        runs = p.runList
        def marked():
            return [r.index for r in runs.rows.values() if r.shown and r.inspected.shown]
        self.assertEqual(marked(), [])
        self.assertTrue(runs.rows[1].current.shown)
        click(runs.rows[2])
        click(p.runsTab)
        self.assertEqual(marked(), [3])
        self.assertTrue(runs.rows[1].current.shown)
        self.assertFalse(runs.rows[2].current.shown)
        click(runs.rows[2])
        click(p.detail.prev)
        click(p.detail.prev)
        click(p.runsTab)
        self.assertEqual((p.runOffset,marked()), (2,[1]))
        runs.Fire(runs,"OnMouseWheel",1)
        p.Refresh(p)
        self.assertEqual((p.runOffset,marked()), (1,[]))
        click(runs.rows[2])
        click(p.detail.next)
        click(p.runsTab)
        self.assertEqual((p.runOffset,marked()), (1,[3]))
        click(p.sessionTab)
        click(p.runsTab)
        self.assertEqual((p.runOffset,marked()), (0,[]))
        click(runs.rows[2])
        click(p.runsTab)
        s.Location(s,5)
        p.Refresh(p)
        self.assertTrue(p.runTab.underline.shown)
        click(p.runsTab)
        self.assertEqual(marked(), [])

    def test_history_scroll_resize_and_return_to_list(self):
        p, s = self.p, self.s
        for i in range(5,20):
            s.Location(s,i)
            self.c.api.advance(90)
        p.Refresh(p)
        p.SetRows(p,5)
        click(p.runsTab)
        runs = p.runList
        runs.Fire(runs,"OnMouseWheel",-100)
        self.assertEqual(p.coin.text, "17–19 / 19")
        self.assertTrue(runs.thumb.shown)
        click(runs.rows[3])
        self.assertEqual(p.detail.name.text, "Run 1")
        self.assertTrue(p.thumb.shown)
        p.list.Fire(p.list,"OnMouseWheel",-100)
        self.assertEqual(p.rows[4].item,12662)
        click(p.runsTab)
        self.assertEqual(runs.rows[3].index,1)
        click(p.toggle)
        self.assertFalse(runs.shown)
        click(p.runsTab)
        self.assertTrue(runs.shown)
        for width, count in ((300,1), (480,12), (320,3)):
            p.layout.geometry = self.c.lua.table(panel=self.c.lua.table(width=width))
            p.ApplyGeometry(p)
            p.SetRows(p,count)
            runs.Fire(runs,"OnMouseWheel",-100)
            self.assertEqual(runs.rows[max(1,count-2)].index,1)
            self.assertFalse(runs.best.IsTruncated(runs.best))
            self.assertLessEqual(runs.best.y+runs.best.h, runs.h)
            click(runs.rows[1])
            self.assertEqual(p.list.y, p.detail.y+p.detail.h)
            self.assertLessEqual(p.list.y+p.list.h,p.footer.y)
            self.assertLessEqual(p.detail.gold.x+p.detail.gold.w,p.detail.next.x)
            click(p.runsTab)
        click(p.runTab)
        self.assertEqual(p.frame.h,341+3*20+6)
        self.assertEqual(p.runTab.caption.text,"Run 19")

    def test_prior_run_reprices_and_new_entry_returns_to_current(self):
        p, s = self.p, self.s
        click(p.runsTab)
        click(p.runList.rows[3])
        before = plain(p.detail.gold)
        s.SetExpense(s, "test", 10000, 2)
        p.options.unknownKills = True
        p.Refresh(p)
        self.assertNotEqual(plain(p.detail.gold),before)
        self.assertEqual(p.detail.kills.text,"—")
        p.options.expenses = False
        p.Refresh(p)
        self.assertEqual(plain(p.detail.gold),before)
        s.Reprice(s,12662,self.c.lua.table(personal=100000),None,None)
        p.options.personal = True
        p.Refresh(p)
        self.assertIn("◇",plain(p.detail.gold))
        self.assertEqual(p.rows[1].item,12662)
        click(p.play)
        self.assertTrue(p.detail.shown)
        s.Location(s,None)
        p.Refresh(p)
        self.assertFalse(p.runTab.shown)
        self.assertEqual(p.detail.name.text, "Run 2")
        s.Location(s,5)
        p.Refresh(p)
        self.assertFalse(p.detail.shown)
        self.assertTrue(p.runTab.underline.shown and p.empty.shown)
        self.assertEqual(s.state,"paused")

    def test_history_zero_time_and_return_to_an_earlier_instance(self):
        p = self.p
        s = self.c.addon.StartSession(self.c.lua.globals().GetTime,1)
        s.Location(s,2)
        self.c.api.advance(10)
        p.SetSession(p,s)
        click(p.runsTab)
        self.assertEqual(p.runList.best.text,"")
        click(p.runList.rows[2])
        self.assertTrue(p.empty.shown)
        self.assertEqual(p.detail.duration.text,"00:00")
        s.Location(s,1)
        p.Refresh(p)
        self.assertTrue(p.runTab.underline.shown)
        click(p.runsTab)
        self.assertEqual(p.runList.best.text,"Fastest  Run 2 · 00:10")
        click(p.runList.rows[1])
        self.assertTrue(p.detail.prev.enabled)
        self.assertFalse(p.detail.next.enabled)
        click(p.detail.prev)
        self.assertTrue(p.runTab.underline.shown)
        self.assertEqual(s.current.index,1)

    def test_compact_reference_and_return(self):
        p, c = self.p, self.p.compact
        click(p.sessionTab)
        p.list.Fire(p.list, "OnMouseWheel", -1)
        top = p.rows[1].item
        click(p.layoutButton)
        click(self.p.layoutMenu.choices.compact)
        self.assertEqual((c.frame.w, c.frame.h), (266, 136))
        self.assertEqual((plain(c.rate), plain(c.total)), ("128g 75s", "79g 22s"))
        self.assertEqual((c.run.text, c.runTime.text, c.time.text), ("Run 4", "08:42", "36:55"))
        self.assertEqual(c.play.hint, "Pause")
        click(c.play)
        self.c.api.advance(30)
        c.frame.Fire(c.frame, "OnUpdate", 30)
        self.assertEqual((c.play.hint, c.status.text, c.time.text), ("Resume", "Paused", "36:55"))
        click(c.play)
        self.c.api.advance(3600)
        c.frame.Fire(c.frame, "OnUpdate", 3600)
        self.assertEqual(c.time.text, "1:36:55")
        self.assertFalse(c.time.IsTruncated(c.time))
        click(c.layoutButton)
        click(self.p.layoutMenu.choices.panel)
        self.assertTrue(p.full.shown and p.whole)
        self.assertFalse(c.frame.shown)
        self.assertEqual(p.rows[1].item, top)
        self.assertEqual(plain(p.fields.rate), plain(c.rate))
        self.assertEqual(len(self.events), 2)

    def test_bar_reference_segments_hover_and_loot(self):
        p = self.p
        click(p.layoutButton)
        click(self.p.layoutMenu.choices.bar)
        b = p.bar
        self.assertTrue(b.frame.shown and not p.full.shown)
        self.assertEqual((b.active, b.frame.h), (7, 52))
        self.assertEqual(plain(b.cells.entries.title), "Hour  ·  24h")
        self.assertEqual(plain(b.cells.entries.value), "1/5   7")
        click(b.editor.inline)
        self.assertEqual(b.frame.h, 36)
        self.assertEqual(plain(b.cells.rate.value), "GOLD / H  128g 75s")
        self.assertEqual(plain(b.cells.run.value), "Run 4  08:42")
        self.assertEqual(plain(b.cells.session.value), "Session  36:55")
        self.assertEqual(plain(b.cells.entries.value), "H 1/5   24h 7")
        self.assertFalse(b.cells.kills.shown)
        b.cells.entries.Fire(b.cells.entries, "OnEnter")
        b.cells.entries.Fire(b.cells.entries, "OnUpdate", 1)
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual(tip.title.text, "Hourly lockouts")
        self.assertEqual(tip.rows[1].left.text, "Entry history unavailable")
        b.cells.entries.Fire(b.cells.entries, "OnLeave")
        self.assertFalse(tip.shown)
        total = b.cells.total
        total.Fire(total, "OnEnter")
        total.Fire(total, "OnUpdate", .4)
        self.assertFalse(tip.shown)
        total.Fire(total, "OnLeave")
        total.Fire(total, "OnUpdate", 1)
        self.assertFalse(tip.shown)
        total.Fire(total, "OnEnter")
        total.Fire(total, "OnUpdate", .7)
        self.assertTrue(tip.shown)
        self.assertEqual(tip.title.text, "Session earnings")
        self.assertEqual(tip.rows[8].left.text, "Click for session details")
        self.assertLess(tip.y+tip.h, 1080-(540+b.frame.h/2)*b.frame.scale)
        total.Fire(total, "OnLeave")
        self.assertFalse(tip.shown)
        click(b.cells.loot)
        view = b.loot
        self.assertTrue(view.box.shown)
        self.assertEqual(plain(view.coin), "Coin  1g 35s")
        click(view.scopeButton)
        self.assertEqual(plain(view.coin), "Coin  31g 26s")
        view.list.Fire(view.list, "OnMouseWheel", -1)
        self.assertEqual(view.offset, 1)
        row = view.rows[1]
        row.Fire(row, "OnEnter")
        self.assertEqual(self.c.lua.globals().GameTooltip.link, f"item:{row.item}")
        click(row)
        self.assertEqual(self.events[1], row.item)
        self.assertFalse(view.box.shown)

    def test_scaled_card_docks_outside_and_preserves_input(self):
        p, ui, g = self.p, self.c.addon.Graphite, self.c.lua.globals()
        g.UIParent.scale = .72
        f = p.frame
        f.scale = 1.2
        for x,y in [(200, 300), (1400, 620)]:
            f.center, f.centerY = x,y
            p.summary.center, p.summary.centerY = x-50,y+150
            p.summary.Fire(p.summary,"OnEnter")
            tip = ui.tooltip
            self.assertTrue(tip.shown and tip.clamped and not tip.mouse)
            self.assertEqual((tip.strata,tip.title.text,tip.meta.text),("TOOLTIP","Session earnings","4 runs"))
            self.assertEqual(tip.title.fontPath,p.fields.rate.fontPath)
            self.assertGreaterEqual(tip.y,0)
            self.assertLessEqual(tip.y+tip.h,1080)
            if x==200:
                self.assertGreater(tip.x,(x+f.w/2)*f.scale)
            else:
                self.assertLess(tip.x+tip.w,(x-f.w/2)*f.scale)
            self.assertFalse(g.GameTooltip.visible)
            p.summary.Fire(p.summary,"OnDragStart")
            self.assertTrue(f.moving and not tip.shown)
            p.summary.Fire(p.summary,"OnDragStop")
            self.assertFalse(f.moving)
        p.entries.Fire(p.entries,"OnEnter")
        p.layoutButton.Fire(p.layoutButton,"OnEnter")
        p.entries.Fire(p.entries,"OnLeave")
        self.assertTrue(tip.shown)
        self.assertEqual(tip.title.text,"Switch tracker layout")
        p.rows[1].Fire(p.rows[1],"OnEnter")
        self.assertTrue(g.GameTooltip.visible and not tip.shown)
        p.layoutButton.Fire(p.layoutButton,"OnLeave")
        self.assertTrue(g.GameTooltip.visible)

    def test_bar_configuration_and_sizing(self):
        p = self.p
        click(p.layoutButton)
        click(self.p.layoutMenu.choices.bar)
        b = p.bar
        click(b.settings)
        e = b.editor
        self.assertTrue(e.shown)
        click(e.stacked)
        self.assertEqual(b.frame.h, 52)
        self.assertEqual(plain(b.cells.rate.value), "128g 75s")
        self.assertEqual(b.cells.rate.title.text, "GOLD / H")
        for i in [8, 9, 10]:
            click(e.rows[i])
        self.assertEqual(b.active, 10)
        self.assertEqual(plain(b.cells.kills.value), "84 / 347")
        self.assertEqual(plain(b.cells.runGold.value), "21g 48s")
        self.assertEqual(plain(b.cells.next.value), "23:05")
        self.assertTrue(e.rows[10].check.shown and e.stacked.underline.shown)
        click(e.rows[2].earlier)
        self.assertLess(b.cells.rate.x, b.cells.zone.x)
        click(e.rows[1].later)
        self.assertGreater(b.cells.rate.x, b.cells.zone.x)
        click(e.inline)
        for width in [260, 1000, 1700]:
            b.Arrange(b, width)
            end = b.move.x + b.move.w
            for i in range(1, 11):
                cell = b.cells[b.cfg.order[i]]
                self.assertGreaterEqual(cell.x, end)
                end = cell.x + cell.w
            self.assertLessEqual(end, b.layoutButton.x)
            self.assertLessEqual(b.reset.x + b.reset.w, b.resize.x)
        for i in range(1, 11):
            click(e.rows[i])
        self.assertEqual(b.active, 1)
        self.assertTrue(b.move.shown and b.resize.shown)

    def test_graphite_session(self):
        p = self.p
        for key, text in {
            "zone": "Sunken Temple", "rate": "128g 75s", "total": "79g 22s", "time": "36:55",
            "kills": "347 kills", "run": "RUN 4", "runTime": "08:42", "runKills": "84",
            "runGold": "21g 48s", "hourly": "1 / 5", "entries24h": "7", "nextEntry": "23:05",
        }.items():
            self.assertEqual(plain(p.fields[key]), text, key)
        top = p.rows[1]
        self.assertEqual((top.title.text, top.quantity.text, plain(top.price)),
                         ("Rugged Leather", "×35", "8g 75s"))
        self.assertFalse(p.thumb.shown)
        click(top)
        self.assertEqual(self.events[1], 8170)
        self.s.Reprice(self.s, 12662, self.c.lua.table(personal=100000), None, None)
        p.options.personal = True
        p.Refresh(p)
        self.assertEqual(top.item, 12662)
        self.assertEqual(plain(top.price), "◇ 20g 00s")
        self.assertEqual(plain(p.fields.rate), "◇ 226g 27s")
        p.options.expenses = False
        p.Refresh(p)
        self.assertEqual(plain(p.fields.total), "◇ 144g 22s")

    def test_native_tooltip_tracks_reused_rows(self):
        p, tip = self.p, self.c.lua.globals().GameTooltip
        click(p.sessionTab)
        row = p.rows[1]
        row.center = 1700
        row.Fire(row, "OnEnter")
        self.assertEqual(tip.side, "ANCHOR_LEFT")
        self.assertEqual(tip.link, "item:8170")
        p.list.Fire(p.list, "OnMouseWheel", -1)
        self.assertNotEqual(row.item, 8170)
        self.assertEqual(tip.link, f"item:{row.item}")
        self.assertEqual(tip.right, row.price.text)
        p.rows[2].Fire(p.rows[2], "OnEnter")
        row.Fire(row, "OnLeave")
        self.assertTrue(tip.visible)
        p.rows[2].Fire(p.rows[2], "OnHide")
        self.assertFalse(tip.visible)

    def test_scroll_anchor_resize_and_collapse(self):
        p, s = self.p, self.s
        click(p.sessionTab)
        self.assertTrue(p.thumb.shown)
        p.list.Fire(p.list, "OnMouseWheel", -1)
        item = p.rows[1].item
        self.assertEqual(p.offset, 1)
        s.Record(s, "rare", "loot", 1, 999, self.c.lua.table_from(["vendor"]),
                 self.c.lua.table(vendor=900000))
        p.Refresh(p)
        self.assertEqual(p.rows[1].item, item)
        self.assertEqual(p.offset, 2)
        p.list.Fire(p.list, "OnMouseWheel", -100)
        self.assertEqual(p.offset, len(p.loot) - p.count)
        total = plain(p.fields.total)
        p.SetRows(p, 9)
        self.assertFalse(p.thumb.shown)
        self.assertEqual(p.offset, 0)
        click(p.toggle)
        self.assertFalse(p.list.shown)
        self.assertEqual(p.frame.h, 341)
        click(p.toggle)
        p.SetRows(p, 3)
        self.assertFalse(p.rows[4].shown)
        click(p.runTab)
        self.assertEqual(p.rows[1].item, 999)
        self.assertEqual(plain(p.fields.total), total)
        self.assertEqual(p.footer.y + p.footer.h, p.frame.h - 1)

    def test_controls_and_isolation(self):
        p, s = self.p, self.s
        f = p.frame
        f.Fire(f, "OnDragStart")
        self.assertTrue(f.moving and f.clamped)
        f.Fire(f, "OnDragStop")
        self.assertFalse(f.moving)
        click(p.reset)
        self.assertEqual(len(self.events), 1)
        self.assertEqual(self.events[1], "reset")
        self.assertEqual(len(s.runs), 4)
        click(p.play)
        self.assertEqual(p.fields.status.text, "PAUSED")
        self.c.api.advance(10)
        click(p.play)
        click(p.hide)
        self.c.api.advance(5)
        p.Refresh(p)
        self.assertEqual(p.fields.time.text, "36:55")
        f.Show(f)
        self.assertEqual(p.fields.time.text, "37:00")
        self.c.api.advance(1)
        f.Fire(f, "OnUpdate", 1)
        self.assertEqual(p.fields.time.text, "37:01")
        confirm(p, p.stop)
        self.assertEqual(s.state, "stopped")
        self.assertEqual(len(self.c.api.actions), 0)

    def test_empty_pending_unknown_and_overflow(self):
        p = self.p
        p.SetSession(p, None)
        self.assertTrue(p.empty.shown)
        self.assertEqual(p.play.caption.text, "Start")
        click(p.play)
        self.assertEqual(self.events[1], "play")
        s = self.c.addon.StartSession(self.c.lua.globals().GetTime)
        p.options.hourly = None
        p.options.unknownKills = True
        p.SetSession(p, s)
        self.assertEqual(p.fields.rate.text, "—")
        self.assertEqual(p.fields.hourly.text, "—")
        self.assertEqual(p.fields.runTime.text, "—")
        self.assertEqual(p.sessionTab.caption.text, "Session")
        self.c.api.advance(1)
        p.options["items"][8170].name = "Leather " * 20
        s.Record(s, "pending", "loot", 1, 8170, self.c.lua.table_from(["vendor"]), self.c.lua.table())
        s.SetExpense(s, 1, 99999999)
        p.Refresh(p)
        row = p.rows[1]
        self.assertTrue(row.title.IsTruncated(row.title))
        self.assertFalse(row.title.wrap)
        self.assertLessEqual(row.title.x + row.title.w, row.quantity.x)
        self.assertEqual(row.price.text, "Pending")
        self.assertTrue(plain(p.fields.rate).startswith("-"))
        self.assertTrue(plain(p.fields.rate).endswith("?"))
        self.assertFalse(p.fields.rate.IsTruncated(p.fields.rate))
