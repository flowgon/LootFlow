"""Exercise optional addon contracts through the production controller and UI."""
import unittest

from integration import ClientFixture
from panel import click, confirm, plain
from recovery import plain_data


class Pricing(ClientFixture, unittest.TestCase):
    def test_setup_follows_tracker_and_respects_manual_drag_until_reopened(self):
        p = self.p.frame
        p.center = 1800
        click(self.p.settings)
        e = self.ctrl.editor
        self.assertEqual((e.frame.anchor,e.frame.relative), ("TOPRIGHT","TOPLEFT"))
        self.assertAlmostEqual(e.frame.x*e.frame.scale,-10)
        self.assertEqual(e.heading.text,"QUALITY DEFAULTS")
        for row in e.cells.values():
            self.assertEqual(len(list(row.values())),5)
            for b in row.values():
                self.assertEqual((b.w,b.h),(100,42))
                self.assertAlmostEqual(b.boxEdge.w*e.frame.scale,round(18*e.frame.scale))
        click(e.sessionButton)
        self.assertFalse(e.heading.shown)
        p.center = 240
        p.Fire(p,"OnDragStop")
        self.assertEqual((e.frame.anchor,e.frame.relative), ("TOPLEFT","TOPRIGHT"))
        e.frame.Fire(e.frame,"OnDragStart")
        e.frame.Fire(e.frame,"OnDragStop")
        p.center = 1750
        p.Fire(p,"OnDragStop")
        click(e.pricingButton)
        self.assertIsNone(e.attached)
        self.assertTrue(e.heading.shown)
        click(self.p.settings)
        self.assertEqual(e.frame.anchor,"TOPRIGHT")

    def test_setup_vertical_fallback_hidden_tracker_and_dashboard(self):
        self.g.UIParent.w = 1100
        p = self.p.frame
        p.center,p.centerY = 550/p.scale, 900/p.scale
        self.g.SlashCmdList.LOOTFLOW("setup")
        e = self.ctrl.editor
        self.assertEqual((e.frame.anchor,e.frame.relative), ("TOP","BOTTOM"))
        p.centerY = 130/p.scale
        self.api.emit("UI_SCALE_CHANGED")
        self.assertEqual((e.frame.anchor,e.frame.relative), ("BOTTOM","TOP"))
        self.g.SlashCmdList.LOOTFLOW("hide")
        self.g.SlashCmdList.LOOTFLOW("setup")
        self.assertEqual(e.frame.anchor,"CENTER")
        self.assertFalse(p.shown)
        self.g.SlashCmdList.LOOTFLOW("settings")
        click(self.ctrl.dashboard.preferences.tabs.Pricing)
        e.CenterOnDashboard(e,self.ctrl.dashboard.frame)
        click(e.sessionButton)
        click(e.pricingButton)
        self.assertEqual((e.frame.strata,e.frame.anchor),("FULLSCREEN_DIALOG","CENTER"))
        self.assertIsNone(e.attached)

    def test_checkbox_insets_survive_fractional_scales(self):
        self.enter()
        click(self.p.settings)
        cells = self.ctrl.editor.cells
        for height in (1080, 1440, 900):
            self.c.lua.execute(f"function GetPhysicalScreenSize() return 1920,{height} end")
            self.api.emit("DISPLAY_SIZE_CHANGED")
            scale = height / 1080 * .82
            for row in cells.values():
                for button in row.values():
                    a, b = button.boxEdge, button.boxFill
                    for gap in (b.x-a.x, b.y-a.y, a.x+a.w-b.x-b.w, a.y+a.h-b.y-b.h):
                        self.assertAlmostEqual(gap * scale, 1)
        self.assertTrue(cells[1].vendor.check.shown)
        self.assertEqual(cells[1].vendor.boxFill.layer, "ARTWORK")
        self.assertEqual(cells[1].vendor.check.layer, "OVERLAY")

    def test_graphite_settings_follow_rules_and_navigation(self):
        self.providers()
        self.enter()
        click(self.p.play)
        self.loot(1, "x3")
        click(self.p.settings)
        e = self.ctrl.editor
        self.assertTrue(e.pricingButton.underline.shown)
        self.assertFalse(e.sessionButton.underline.shown)
        self.assertTrue(e.cells[1].vendor.check.shown)
        self.assertFalse(e.cells[1].auctionator.check.shown)
        click(e.cells[1].auctionator)
        self.assertTrue(e.cells[1].auctionator.check.shown)
        click(self.p.rows[1])
        self.assertTrue(e.offers.vendor.check.shown)
        self.assertFalse(e.offers.vendor.winning.shown)
        self.assertTrue(e.offers.auctionator.winning.shown)
        self.assertFalse(e.inherit.enabled)
        click(e.offers.tsmMarket)
        self.assertTrue(e.inherit.enabled and e.offers.tsmMarket.winning.shown)
        click(e.sessionButton)
        self.assertTrue(e.sessionButton.underline.shown and e["values"].shown)
        self.assertFalse(e.pricingButton.underline.shown or e.detail.shown)
        click(e.deduct)
        self.assertEqual(e.deduct.check.shown, self.ctrl.options.expenses)
        click(e.autoStart)
        self.assertTrue(e.autoStart.check.shown)
        self.assertFalse(e.askStart.enabled)
        click(e.pricingButton)
        self.assertTrue(e.matrix.shown and e.pricingButton.underline.shown)
        click(self.p.rows[1])
        self.assertEqual(e.title.text, "Rugged Leather")
        self.assertEqual(self.ctrl.session.total.market, 13200)

    def test_idle_setup_inputs_release_keyboard(self):
        self.login()
        click(self.p.settings)
        editor = self.ctrl.editor
        self.assertTrue(editor.frame.IsShown(editor.frame))
        for inputs in (editor.personal, editor.cost):
            for i in range(1, 4):
                box = inputs[i]
                self.assertIs(box.auto, False)
                for event in ("OnEnterPressed", "OnEscapePressed", "OnHide"):
                    box.focus = True
                    box.Fire(box, event)
                    self.assertFalse(box.focus)

    def providers(self):
        self.c.lua.execute("""
            requests = {}
            auction, days, minBuy, market = 3200, 1, 2000, 4400
            Auctionator = { API = { v1 = {
                GetAuctionPriceByItemID = function(caller, id)
                    assert(caller == "LootFlow" and id == 8170)
                    table.insert(requests, "auction")
                    return auction
                end,
                GetAuctionAgeByItemID = function(caller, id)
                    assert(caller == "LootFlow" and id == 8170)
                    return days
                end,
            } } }
            TSM_API = { GetCustomPriceValue = function(source, item)
                assert(item == "i:8170")
                table.insert(requests, source)
                if source == "DBMinBuyout" then return minBuy end
                assert(source == "DBMarket")
                return market
            end }
        """)

    def test_disenchant_gear_only_highest_and_materials(self):
        self.c.lua.execute("""
            C_Item.GetItemInfo = function(id)
                local class = ({ [1001]=4, [1002]=2 })[id] or 7
                return "Example", nil, id == 1001 and 2 or 3, nil,nil,nil,nil,nil,nil,123,800,class
            end
            calls = 0
            TSM_API = { GetCustomPriceValue = function(key, item)
                assert(key == "Destroy")
                calls = calls + 1
                if item == "i:1001" then return 22000 end
                return 100
            end }
            function GetNumLootItems() return 1 end
            function GetLootSlotLink() return "|Hitem:1003|h[Dust]|h" end
            function GetLootSlotInfo() return 1, "Dust", 2 end
            function GetLootSourceInfo() return source end
        """)
        self.enter("Zul'Farrak")
        click(self.p.play)
        click(self.p.settings)
        for quality in (2, 3):
            click(self.ctrl.editor.cells[quality].tsmDisenchant)
        def drop(item, suffix=""):
            self.api.emit("CHAT_MSG_LOOT", f"You receive loot: |Hitem:{item}|h[Test]|h{suffix}.")
        drop(1001)
        drop(1002)
        t = self.ctrl.session.total
        self.assertEqual((t.market, t.vendor), (22000, 800))
        self.api.emit("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 13262)
        self.api.emit("LOOT_READY")
        self.api.emit("LOOT_OPENED")
        self.api.emit("LOOT_CLOSED")
        drop(1003, "x2")
        self.assertEqual(t.vendor, 800)
        self.g.source = "Creature-0-1"
        self.api.emit("LOOT_OPENED")
        drop(1003, "x2")
        self.assertEqual(t.vendor, 2400)
        self.assertEqual(self.g.calls, 2)
        self.g.TSM_API = None
        drop(1001)
        self.assertEqual(t.vendor, 3200)

    def test_disenchant_accessory_slots_without_armor_class(self):
        self.c.lua.execute("""
            C_Item.GetItemInfo = function(id)
                local slots = { "INVTYPE_FINGER", "INVTYPE_TRINKET", "INVTYPE_NECK" }
                return "Accessory",nil,2,nil,nil,nil,nil,nil,slots[id],123,700,15
            end
            TSM_API = { GetCustomPriceValue = function(key, item)
                if key == "Destroy" then return 3500 end
            end }
        """)
        self.ctrl.ChangeRule(self.ctrl, 2, None, "tsmDisenchant")
        click(self.p.play)
        for i, slot in enumerate(["ring", "trinket", "necklace"], 1):
            with self.subTest(slot=slot):
                self.api.emit("CHAT_MSG_LOOT", f"You receive loot: |Hitem:{i}|h[{slot}]|h.")
                batch = self.ctrl.session.batches[i]
                self.assertEqual((batch.source, batch.price), ("tsmDisenchant", 3500))
        click(self.p.rows[1])
        self.assertIn("TSM Disenchant", self.ctrl.editor.winner.text)

    def category_page(self):
        self.g.SlashCmdList.LOOTFLOW("settings")
        s = self.ctrl.dashboard.preferences
        click(s.tabs.Pricing)
        self.assertTrue(s.qualityGrid.shown)
        click(s.categoryTab)
        self.assertFalse(s.qualityGrid.shown)
        self.assertTrue(s.categoryGrid.shown)
        return s

    def browser(self, group="Herbs"):
        s = self.category_page()
        click(s.categoryNames[group])
        self.assertFalse(s.matrixPage.shown)
        b = s.browser
        self.assertTrue(b.frame.shown)
        for _ in range(24):
            b.frame.Fire(b.frame, "OnUpdate", 0.1)
        return b

    def search_members(self, b, text):
        b.search.SetText(b.search, text)
        b.search.Fire(b.search, "OnTextChanged")

    def test_browser_scrollbar_and_category_context(self):
        b = self.browser()
        self.assertIsNotNone(b.back.border)
        self.assertEqual((b.track.layer, b.thumb.layer), ("BORDER", "ARTWORK"))
        self.assertTrue(b.track.shown and b.thumb.shown)
        self.assertEqual(b.track.y, b.thumb.y)
        self.assertLess(b.thumb.h, b.track.h)
        for _ in range(len(b.list)):
            b.rows[1].action.Fire(b.rows[1].action, "OnMouseWheel", -1)
        self.assertAlmostEqual(b.thumb.y + b.thumb.h, b.track.y + b.track.h, delta=1)
        self.search_members(b, "13463")
        self.assertFalse(b.track.shown or b.thumb.shown)
        self.search_members(b, "")
        self.assertTrue(b.track.shown and b.thumb.shown)
        self.assertEqual(b.track.y, b.thumb.y)
        descriptions = set()
        for name, button in b.groups.items():
            click(button)
            self.assertEqual(b.title.text, name)
            self.assertFalse(b.subtitle.IsTruncated(b.subtitle))
            descriptions.add(b.subtitle.text)
        self.assertEqual(len(descriptions), 6)
        click(b.groups.Gear)
        self.assertEqual(b.groups.Gear.caption.text, "Known gear")
        self.assertTrue(b.empty.shown)
        self.assertIn("loot", b.empty.text)
        self.search_members(b, "ring")
        self.assertEqual(b.empty.text, "No matching items")

    def test_inputs_follow_barlow_and_selected_font_with_readable_recovery(self):
        b = self.browser()
        s = self.ctrl.dashboard.preferences
        click(self.p.settings)
        fields = (s.search, b.search, self.ctrl.editor.personal[1], self.ctrl.editor.cost[2])
        for box in fields:
            self.assertTrue(box.fontPath.endswith("BarlowSemiCondensed-Medium.ttf"))
        ui = self.c.addon.Graphite
        ui.selectFont("game")
        for box in fields:
            self.assertEqual(box.fontPath, self.g.STANDARD_TEXT_FONT)
        self.assertTrue(s.fontSearch.fontPath.endswith("Medium.ttf"))
        ui.selectFont(None)
        for box in fields:
            self.assertTrue(box.fontPath.endswith("Medium.ttf"))
        self.login(before_login="failCustomFonts = true")
        self.assertEqual(self.browser().search.fontPath, self.g.STANDARD_TEXT_FONT)

    def test_move_cancel_confirm_and_restore_across_categories(self):
        self.login(categories={"Herbs":["tsmMarket"], "Skinning":["tsmMin"]})
        self.providers()
        click(self.p.play)
        self.loot(1)
        c = self.ctrl
        total = c.session.total
        b = self.browser()
        herbs = int(b.groups.Herbs.count.text)
        skin = int(b.groups.Skinning.count.text)
        click(b.add)
        self.search_members(b, "RUGGED")
        self.assertEqual(b.rows[1].item, 8170)
        click(b.rows[1].action)
        self.assertIn("Skinning", b.dialog.line1.text)
        self.assertIn("Herbs", b.dialog.title.text)
        self.assertEqual(b.dialog.item.text, "Rugged Leather")
        self.assertEqual(b.dialog.itemID.text, "ID 8170")
        self.assertEqual(b.dialog.icon.icon, 123)
        self.assertFalse(b.dialog.resetLabel.shown)
        click(b.dialog.cancel)
        self.assertEqual((total.market, len(list(c.membership))), (2000, 0))
        click(b.rows[1])
        click(b.dialog.confirm)
        self.assertEqual((total.market, c.session.batches[1].observedPrice), (4400, 2000))
        self.assertEqual(int(b.groups.Herbs.count.text), herbs + 1)
        self.assertEqual(int(b.groups.Skinning.count.text), skin - 1)
        click(b.filters.Custom)
        self.assertEqual((len(b.list), b.rows[1].item), (1, 8170))
        click(self.p.rows[1])
        self.assertEqual(c.editor.inherit.caption.text, "Using Herbs rule")
        c.editor.frame.Hide(c.editor.frame)
        click(b.groups.Skinning)
        click(b.filters.Excluded)
        click(b.rows[1].action)
        self.assertIn("Herbs", b.dialog.line1.text)
        click(b.dialog.confirm)
        self.assertIsNone(c.membership[8170])
        self.assertEqual(total.market, 2000)
        click(b.back)
        self.assertTrue(c.dashboard.preferences.matrixPage.shown)
        self.assertFalse(b.frame.shown)

    def test_exclude_reload_and_restore_reprice_only_inherited_items(self):
        self.login(categories={"Skinning":["tsmMin"]})
        self.providers()
        click(self.p.play)
        self.loot(1)
        b = self.browser("Skinning")
        self.search_members(b, "8170")
        click(b.rows[1].action)
        self.assertEqual(self.ctrl.session.total.vendor, 2500)
        self.assertFalse(self.g.LootFlowMembershipDB[8170].category)
        self.api.emit("PLAYER_LOGOUT")
        self.login(plain_data(self.g.LootFlowSessionDB), categories={"Skinning":["tsmMin"]},
                   before_login='LootFlowMembershipDB={[8170]={original="Skinning",category=false}}')
        self.api.emit("PLAYER_ENTERING_WORLD",False,True)
        self.providers()
        self.loot(2)
        c = self.ctrl
        self.assertEqual(c.session.total.vendor, 5000)
        b = self.browser("Skinning")
        click(b.filters.Excluded)
        click(b.rows[1].action)
        self.assertEqual(c.session.total.market, 4000)
        c.ChangeRule(c,1,8170,None,12345)
        c.SetMembership(c,8170,"Herbs","Skinning")
        self.assertEqual(c.session.total.personal, 24690)
        c.RestoreMembership(c,"Herbs")
        self.assertEqual(c.session.total.personal, 24690)
        self.assertEqual(c.pricing["items"][8170].personal, 12345)

    def test_membership_lookup_late_metadata_and_restore_scope(self):
        self.c.lua.execute("""
            ITEM_QUALITY_COLORS[2] = {r=0,g=1,b=0}
            local get = C_Item.GetItemInfo
            function C_Item.GetItemInfo(id)
                if newDrop and id==999 then return "New Bloom",nil,2,nil,nil,nil,nil,nil,nil,125,24,7,0 end
                return get(id)
            end
        """)
        b = self.browser()
        click(b.add)
        self.search_members(b, "|Hitem:999:0|h[New Bloom]|h")
        click(b.add)
        self.assertEqual(b.waiting, 999)
        self.search_members(b, "998")
        self.g.newDrop = True
        self.api.emit("GET_ITEM_INFO_RECEIVED", 999, True)
        self.assertFalse(b.prompt.shown)
        self.g.newDrop = False
        self.search_members(b, "999")
        click(b.add)
        self.g.newDrop = True
        self.api.emit("GET_ITEM_INFO_RECEIVED", 999, True)
        self.assertIn("New Bloom", b.dialog.item.text)
        self.assertEqual(tuple(b.dialog.item.color[i] for i in (1, 2, 3)), (0, 1, 0))
        self.assertEqual(b.dialog.icon.icon, 125)
        click(b.dialog.confirm)
        click(b.filters.Custom)
        self.assertEqual(b.rows[1].name.text, "New Bloom")
        click(b.rows[1].action)
        self.assertEqual(len(b.list), 0)
        c = self.ctrl
        c.SetMembership(c,999,"Herbs",False)
        c.SetMembership(c,8170,"Ore","Skinning")
        c.SetMembership(c,13463,False,"Herbs")
        c.ChangeCategory(c,"Herbs","vendor")
        b.Refresh(b)
        click(b.restore)
        self.assertTrue(b.dialog.resetLabel.shown)
        self.assertFalse(b.dialog.icon.shown or b.dialog.item.shown or b.dialog.itemID.shown)
        click(b.dialog.cancel)
        self.assertEqual(c.membership[999].category, "Herbs")
        click(b.restore)
        click(b.dialog.confirm)
        self.assertIsNone(c.membership[13463])
        self.assertIsNone(c.membership[999])
        self.assertEqual(c.membership[8170].category, "Ore")
        self.assertEqual(c.categories.Herbs[1], "vendor")

    def test_category_known_gear_tooltip_scrolling_and_stopped_session(self):
        self.c.lua.execute("""
            local get = C_Item.GetItemInfo
            function C_Item.GetItemInfo(id)
                if id==507 then return "New ring",nil,1,nil,nil,nil,nil,nil,"INVTYPE_FINGER",125,24 end
                return get(id)
            end
        """)
        click(self.p.play)
        self.api.emit("CHAT_MSG_LOOT", "You receive loot: |Hitem:507|h[New ring]|h.")
        self.api.advance(10)
        confirm(self.p, self.p.stop)
        b = self.browser("Gear")
        self.assertEqual(b.rows[1].item, 507)
        click(b.rows[1].action)
        self.assertEqual(self.ctrl.session.total.vendor, 24)
        self.assertEqual(self.g.LootFlowHistoryDB.sessions[1].drops[1].price, 24)
        click(b.groups.Herbs)
        row = b.rows[1]
        row.Fire(row, "OnEnter")
        link = self.g.GameTooltip.link
        row.Fire(row, "OnMouseWheel", -1)
        self.assertNotEqual(link,self.g.GameTooltip.link)
        self.assertEqual(self.g.GameTooltip.link, f"item:{row.item}")
        click(b.done)
        self.assertFalse(self.g.GameTooltip.visible)

    def test_membership_data_guards_and_pending_cancel(self):
        self.login(before_login='LootFlowMembershipDB={[8170]={original="Skinning",category="Unknown"}}')
        b = self.browser("Skinning")
        self.assertFalse(b.add.enabled)
        self.assertFalse(b.rows[1].action.enabled)
        self.ctrl.SetMembership(self.ctrl,8170,"Herbs","Skinning")
        self.assertEqual(self.g.LootFlowMembershipDB[8170].category, "Unknown")
        self.login()
        b = self.browser()
        self.ctrl.SetMembership(self.ctrl,8170,"Herbs","Gear")
        self.assertIsNone(self.g.LootFlowMembershipDB[8170])
        click(b.add)
        self.search_members(b, "999")
        click(b.add)
        click(self.ctrl.dashboard.preferences.tabs.Appearance)
        self.api.emit("GET_ITEM_INFO_RECEIVED",999,True)
        self.assertIsNone(b.waiting)
        self.assertIsNone(b.pending)
        self.assertFalse(b.search.focus)

    def test_membership_keeps_quality_quotes_and_updates_only_relevant_sources(self):
        self.providers()
        c = self.ctrl
        c.ChangeRule(c,1,None,"tsmMarket")
        click(self.p.play)
        self.loot(1)
        self.g.market = 5000
        c.SetMembership(c,8170,"Herbs","Skinning")
        self.assertEqual(c.session.total.market, 4400)
        c.ChangeCategory(c,"Skinning","vendor")
        self.assertEqual(c.session.total.market, 4400)
        c.ChangeCategory(c,"Herbs","tsmMin")
        self.assertEqual(c.session.total.market, 2000)
        c.RestoreMembership(c,"Herbs")
        self.assertEqual(c.session.total.vendor, 2500)

    def test_membership_add_by_bag_and_already_recognized_items(self):
        self.c.lua.execute("""
            function GetCursorInfo() return "item",8170 end
            function ClearCursor() cursorCleared=true end
        """)
        b = self.browser("Skinning")
        click(b.add)
        b.search.Fire(b.search,"OnReceiveDrag")
        self.assertTrue(self.g.cursorCleared)
        click(b.add)
        self.assertIn("Already in Skinning",b.message.text)
        self.assertEqual(len(b.list),1)
        self.assertEqual(b.rows[1].item,8170)
        self.assertFalse(b.prompt.shown)
        self.assertIsNone(self.ctrl.membership[8170])

    def test_category_grid_reprices_across_runs_and_resets_to_quality(self):
        self.providers()
        self.enter()
        click(self.p.play)
        self.loot(1)
        confirm(self.p, self.p.nextRun)
        self.loot(2, "x2")
        click(self.p.play)
        session = self.ctrl.session
        page = self.category_page()
        cells = page.categoryCells.Skinning
        self.assertFalse(page.resets.Skinning.enabled)
        self.assertIsNone(cells.tsmDisenchant)
        click(cells.tsmMin)
        self.assertTrue(cells.tsmMin.check.shown)
        self.assertFalse(cells.vendor.check.shown)
        self.assertEqual((session.total.market, session.current.market), (6000, 4000))
        self.assertEqual(session.batches[1].observedPrice, 2500)
        click(cells.vendor)
        self.assertEqual(session.total.vendor, 7500)
        click(cells.tsmMarket)
        self.assertEqual(session.total.market, 13200)
        click(page.qualityTab)
        self.g.market = 5200
        click(page.matrix[1].auctionator)
        self.assertEqual(session.total.market, 13200)
        click(page.categoryTab)
        click(page.resets.Skinning)
        self.assertFalse(page.resets.Skinning.enabled)
        self.assertEqual(session.total.market, 9600)
        self.assertIsNone(self.g.LootFlowCategoryDB.Skinning)

    def test_item_editor_inherits_and_restores_category(self):
        self.providers()
        click(self.p.play)
        self.loot(1)
        c = self.ctrl
        c.ChangeCategory(c, "Skinning", "tsmMin")
        click(self.p.rows[1])
        e = c.editor
        self.assertEqual(e.inherit.caption.text, "Using Skinning rule")
        click(e.offers.auctionator)
        self.assertTrue(e.offers.tsmMin.check.shown)
        self.assertFalse(e.offers.vendor.check.shown)
        c.ChangeCategory(c, "Skinning", "tsmMarket")
        self.assertEqual(c.session.total.market, 3200)
        e.personal.Set(e.personal, 12345)
        click(e.apply)
        c.ChangeCategory(c, "Skinning", "vendor")
        self.assertEqual(c.session.total.personal, 12345)
        click(e.inherit)
        self.assertEqual(c.session.total.market, 4400)
        confirm(self.p, self.p.stop)
        c.ChangeCategory(c, "Skinning", None)
        self.assertEqual(c.session.total.market, 4400)
        click(self.p.play)
        self.loot(2)
        self.assertEqual(c.session.total.vendor, 2500)

    def test_categories_recognize_materials_and_leave_other_items_alone(self):
        self.c.lua.execute("""
            C_Item.GetItemInfo = function(id)
                local sub = ({[505]=9, [506]=12, [2840]=7, [2835]=7})[id] or 0
                return "Material",nil,id==13468 and 2 or 1,nil,nil,nil,nil,nil,
                    id==507 and "INVTYPE_FINGER" or nil,123,100,id==508 and 2 or 7,sub
            end
            TSM_API = { GetCustomPriceValue = function(key) return key=="Destroy" and 800 or 400 end }
        """)
        click(self.p.play)
        c = self.ctrl
        for group in ("Herbs", "Ore", "Skinning", "Cloth", "Enchanting", "Gear"):
            c.ChangeCategory(c, group, "tsmDisenchant" if group=="Gear" else "tsmMarket")
        groups = {
            "Herbs": [13468, 13463, 248821, 505], "Ore": [2770, 10620, 248815],
            "Skinning": [8170, 249429, 15412], "Cloth": [14047], "Enchanting": [16204, 506],
            "Gear": [507, 508], None: [2840, 2835, 12363, 2996, 12662],
        }
        for group, ids in groups.items():
            for item in ids:
                with self.subTest(item=item):
                    self.api.emit("CHAT_MSG_LOOT", f"You receive loot: |Hitem:{item}|h[Material]|h.")
                    batch = c.session.batches[len(c.session.batches)]
                    self.assertEqual(self.c.addon.PriceCategory(item,c.options["items"][item]), group)
                    self.assertEqual(batch.price, 800 if group=="Gear" else 400 if group else 100)
        c.ChangeCategory(c, "Herbs", None)
        self.assertEqual(c.session.batches[1].price, 100)
        self.assertFalse(c.session.batches[5].edited)

    def test_late_metadata_and_history_use_the_right_rule(self):
        self.login(categories={"Herbs":["tsmMarket"]})
        self.c.lua.execute("""
            C_Item.GetItemInfo = function()
                if ready then return "Herb",nil,2,nil,nil,nil,nil,nil,nil,123,100,7,9 end
            end
            TSM_API = { GetCustomPriceValue = function(key)
                if key=="DBMarket" then return market end
            end }
            market = 500
        """)
        click(self.p.play)
        self.api.emit("CHAT_MSG_LOOT", "You receive loot: |Hitem:505|h[Herb]|h.")
        total = self.ctrl.session.total
        self.assertEqual(total.pending, 1)
        self.g.ready = True
        self.api.emit("GET_ITEM_INFO_RECEIVED", 505, True)
        self.assertEqual((total.market, total.pending), (500, 0))
        self.api.advance(10)
        confirm(self.p, self.p.stop)
        drop = self.g.LootFlowHistoryDB.sessions[1].drops[1]
        self.ctrl.ChangeCategory(self.ctrl, "Herbs", None)
        self.g.market = 900
        self.assertEqual(self.c.addon.CurrentQuote(self.ctrl, self.c.lua.table(), drop), 900)
        self.assertEqual((drop.source, drop.price, total.market), ("tsmMarket", 500, 500))

    def test_category_reload_missing_provider_and_unknown_settings(self):
        self.login(categories={"Skinning": ["tsmMin"]})
        click(self.p.play)
        self.loot(1)
        self.assertEqual(self.ctrl.session.total.vendor, 2500)
        self.api.emit("PLAYER_LOGOUT")
        self.login(plain_data(self.g.LootFlowSessionDB), categories=plain_data(self.g.LootFlowCategoryDB))
        self.api.emit("PLAYER_ENTERING_WORLD",False,True)
        self.providers()
        self.loot(2)
        self.assertEqual(self.ctrl.session.total.market, 2000)
        for bad in ({"Herbs":["tsmDisenchant"]}, {"Unknown":["vendor"]}, {"Cloth":[]}):
            self.login(categories=bad)
            self.assertTrue(self.ctrl.categoriesLocked)
            self.assertFalse(self.ctrl.pricingLocked)
            page = self.category_page()
            self.assertFalse(page.categoryCells.Herbs.vendor.enabled)
            self.ctrl.ChangeCategory(self.ctrl,"Herbs","vendor")
            self.assertEqual(plain_data(self.g.LootFlowCategoryDB), plain_data(self.c.lua.table_from(bad,recursive=True)))

    def test_quality_matrix_highest_and_snapshot(self):
        self.providers()
        click(self.p.play)
        self.loot(1)
        self.assertEqual(len(self.g.requests), 0)
        click(self.p.settings)
        e = self.ctrl.editor
        self.assertTrue(e.matrix.shown)
        click(e.cells[1].auctionator)
        s = self.ctrl.session
        self.assertEqual(s.total.market, 3200)
        self.assertEqual(s.batches[1].observedPrice, 2500)
        click(e.cells[1].tsmMarket)
        self.assertEqual(s.total.market, 4400)
        self.g.market = 2800
        self.loot(2)
        self.assertEqual(s.total.market, 7600)
        self.assertEqual(s.batches[1].source, "tsmMarket")
        self.assertEqual(s.batches[2].source, "auctionator")
        # Isolate session pricing from the independent all-loot display while paused.
        self.g.LootFlowLayoutDB.feed = self.c.lua.table_from({"sessionsOnly": True})
        calls = len(self.g.requests)
        self.loot(2)
        self.p.frame.Fire(self.p.frame, "OnUpdate", 1)
        click(self.p.play)
        self.loot(3)
        self.assertEqual(len(self.g.requests), calls)

    def test_sunken_temple_editor_expenses_and_tooltip(self):
        self.c.lua.execute("""
            C_Item.GetItemInfo = function(id)
                return "Demonic Rune",nil,2,nil,nil,nil,nil,nil,nil,123,0,7
            end
        """)
        self.enter()
        click(self.p.play)
        s = self.ctrl.session
        for i, duration in enumerate([491, 514, 496, 522]):
            if i:
                self.enter(None)
                self.api.advance(64)
                self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
                self.enter()
            self.api.advance(duration)
            self.api.emit("CHAT_MSG_LOOT", "You receive loot: |Hitem:12662|h[Rune]|hx%d." % [1,2,1,2][i])
        s.Record(s, "coins", "coins", 312600)
        s.Record(s, "other", "loot", 1, 90001, self.c.lua.table_from(["vendor"]),
                 self.c.lua.table(vendor=529600))
        self.p.Refresh(self.p)
        click(self.p.rows[2])
        e = self.ctrl.editor
        e.personal.Set(e.personal, 100000)
        click(e.apply)
        self.assertEqual(s.total.personal, 600000)
        self.assertEqual(s.current.personal, 200000)
        self.assertEqual(plain(self.p.fields.rate), "◇ 234g 40s")
        click(e.sessionButton)
        e.cost.Set(e.cost, 50000)
        click(e.save)
        self.assertEqual(plain(self.p.fields.total), "◇ 139g 22s")
        self.assertEqual(plain(self.p.fields.rate), "◇ 226g 27s")
        self.assertEqual(s.current.costs, 0)
        self.p.summary.Fire(self.p.summary, "OnEnter")
        tip = self.c.addon.Graphite.tooltip
        self.assertEqual((tip.rows[7].left.text, plain(tip.rows[7].right)), ("Financial / h","128g 75s"))
        self.assertEqual(plain(tip.rows[8].right), plain(self.p.fields.rate))
        self.assertTrue(tip.rows[8].fill.shown)
        self.assertEqual(tip.rows[9].left.text,"Right-click for the expense ledger")
        click(e.include)
        self.assertEqual(plain(self.p.fields.rate), "128g 75s")
        click(e.deduct)
        self.assertEqual(plain(self.p.fields.rate), "136g 88s")
        self.api.emit("PLAYER_LOGOUT")
        self.login(plain_data(self.g.LootFlowSessionDB), pricing=plain_data(self.g.LootFlowPricingDB))
        self.g.dungeon = "Sunken Temple"
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.assertEqual(self.ctrl.session.total.personal, 600000)
        self.assertEqual(self.ctrl.session.total.costs, 50000)
        self.assertEqual(plain(self.p.fields.total), "84g 22s")
        self.assertEqual(self.ctrl.pricing["items"][12662].personal, 100000)

    def test_edit_costs_and_replace_personal_value(self):
        click(self.p.play)
        self.loot(1)
        click(self.p.rows[1])
        e = self.ctrl.editor
        e.personal.Set(e.personal, 12345)
        click(e.apply)
        t = self.ctrl.session.total
        self.assertEqual((t.vendor, t.personal), (0, 12345))
        click(e.inherit)
        self.assertEqual((t.vendor, t.personal), (2500, 0))
        click(e.sessionButton)
        for amount in (200000, 5012):
            e.cost.Set(e.cost, amount)
            click(e.save)
        self.assertEqual(t.costs, 205012)
        click(e.previous)
        e.cost.Set(e.cost, 10000)
        click(e.save)
        self.assertEqual(t.costs, 210000)
        click(e.previous)
        click(e.remove)
        self.assertEqual(t.costs, 200000)
        for bad in ["-5", "100", "3.5", "abc", ""]:
            e.cost[2].SetText(e.cost[2], bad)
            click(e.save)
        click(self.p.play)
        e.cost.Set(e.cost, 2000)
        click(e.save)
        self.assertEqual(t.costs, 200000)

    def test_rugged_leather_override_and_restore(self):
        self.providers()
        self.enter()
        click(self.p.play)
        self.loot(1, "x15")
        self.enter("Maraudon")
        self.loot(2, "x20")
        self.p.frame.center = 1400
        click(self.p.rows[1])
        e, s = self.ctrl.editor, self.ctrl.session
        self.assertEqual(e.frame.anchor, "TOPRIGHT")
        self.assertEqual(e.offers.auctionator.note.text, "1d")
        self.assertEqual(plain(e.offers.tsmMin.amount), "20s 00c")
        self.assertLess(e.frame.w * e.frame.scale, 530)
        click(e.offers.tsmMin)
        click(e.offers.vendor)
        self.assertEqual(s.total.vendor, 0)
        self.assertEqual(s.total.market, 70000)
        self.assertEqual(s.runs[1].market, 30000)
        self.assertEqual(s.current.market, 40000)
        self.assertIn("TSM Min Buyout", e.recorded.text)
        self.assertEqual(plain_data(self.g.LootFlowPricingDB)["quality"], {})
        self.p.frame.center = 200
        click(self.p.rows[1])
        self.assertEqual(e.frame.anchor, "TOPLEFT")
        click(e.inherit)
        self.assertEqual(s.total.market, 0)
        self.assertEqual(s.total.vendor, 87500)
        self.assertIsNone(self.ctrl.pricing["items"][8170])

    def test_provider_isolation_and_fallback(self):
        self.providers()
        click(self.p.play)
        self.ctrl.ChangeRule(self.ctrl, 1, None, "auctionator")
        self.ctrl.ChangeRule(self.ctrl, 1, None, "tsmMarket")
        self.ctrl.ChangeRule(self.ctrl, 1, None, "vendor")
        self.g.TSM_API = None
        self.loot(1)
        self.assertEqual(self.ctrl.session.batches[1].price, 3200)
        self.providers()
        self.g.Auctionator = None
        self.loot(2)
        self.assertEqual(self.ctrl.session.batches[2].price, 4400)
        self.g.TSM_API = None
        self.loot(3)
        self.assertEqual(self.ctrl.session.batches[3].source, "vendor")
        click(self.p.rows[1])
        self.assertIn("Vendor fallback", self.ctrl.editor.winner.text)
        self.assertIn("Unavailable", self.ctrl.editor.offers.tsmMarket.note.text)
        self.providers()
        self.c.lua.execute('TSM_API.GetCustomPriceValue = function() error("starting") end')
        self.loot(4)
        self.assertEqual(self.ctrl.session.batches[4].price, 3200)
        self.c.lua.execute('Auctionator.API.v1.GetAuctionPriceByItemID = function() error("busy") end')
        self.loot(5)
        self.assertEqual(self.ctrl.session.batches[5].price, 2500)

    def test_invalid_missing_stale_and_zero_vendor(self):
        self.providers()
        self.g.price = 0
        self.ctrl.ChangeRule(self.ctrl, 1, None, "auctionator")
        click(self.p.play)
        for i, value in enumerate([None, 0, -1, 1.5, "invalid", float("inf"), float("nan")]):
            self.g.auction = value
            self.loot(i + 1)
        self.g.auction = 4200
        self.g.days = 22
        self.loot(8)
        self.assertEqual(self.ctrl.session.total.pending, 0)
        self.assertEqual(self.ctrl.session.total.market, 0)
        click(self.p.rows[1])
        self.assertEqual(self.ctrl.editor.offers.auctionator.note.text, "Stale")
        self.g.days = None
        self.loot(9)
        self.assertEqual(self.ctrl.session.total.market, 4200)

    def test_delayed_quality_and_account_rules_across_reload(self):
        self.providers()
        self.g.price = None
        self.ctrl.ChangeRule(self.ctrl, 1, None, "tsmMarket")
        click(self.p.play)
        self.loot(1, "x2")
        self.assertEqual(self.ctrl.session.total.pending, 2)
        self.api.emit("PLAYER_LOGOUT")
        self.login(plain_data(self.g.LootFlowSessionDB), pricing=plain_data(self.g.LootFlowPricingDB))
        self.providers()
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.assertEqual(self.ctrl.session.total.market, 8800)
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8170, True)
        self.assertEqual(self.ctrl.session.total.market, 8800)
        confirm(self.p, self.p.stop)
        self.ctrl.ChangeRule(self.ctrl, 1, 8170, "tsmMarket")
        self.assertEqual(self.ctrl.session.total.market, 8800)
        click(self.p.play)
        self.loot(2)
        self.assertEqual(self.ctrl.session.total.vendor, 2500)

    def test_unsupported_account_data_untouched(self):
        for db in [{"version": 2}, {"version": 1, "items": {}, "quality": {1: {1: "bad"}}}]:
            self.login(pricing=db)
            self.assertTrue(self.ctrl.pricingLocked)
            self.ctrl.ChangeRule(self.ctrl, 1, None, "auctionator")
            self.assertEqual(plain_data(self.g.LootFlowPricingDB), db)
            click(self.p.play)
            self.loot(1)
            self.assertEqual(self.ctrl.session.total.vendor, 2500)

    def test_explicit_override_survives_reload_and_quality_changes(self):
        self.providers()
        click(self.p.play)
        self.loot(1)
        self.ctrl.ChangeRule(self.ctrl, 1, 8170, "tsmMin")
        self.ctrl.ChangeRule(self.ctrl, 1, 8170, "vendor")
        self.api.emit("PLAYER_LOGOUT")
        self.login(plain_data(self.g.LootFlowSessionDB), pricing=plain_data(self.g.LootFlowPricingDB))
        self.providers()
        self.g.minBuy = 1500
        self.api.emit("PLAYER_ENTERING_WORLD", False, True)
        self.ctrl.ChangeRule(self.ctrl, 1, None, "auctionator")
        self.assertEqual(self.ctrl.session.total.market, 2000)
        self.loot(2)
        self.assertEqual(self.ctrl.session.total.market, 3500)
        self.ctrl.ChangeRule(self.ctrl, 1, 8170, None)
        self.assertEqual(self.ctrl.session.total.market, 6400)
