import unittest

from integration import ClientFixture
from panel import click, plain
from recovery import plain_data


class Expenses(ClientFixture, unittest.TestCase):
    def open(self):
        self.g.SlashCmdList.LOOTFLOW("settings")
        settings = self.ctrl.dashboard.preferences
        click(settings.tabs.Expenses)
        return settings.expenseView

    def preset(self, automatic=True):
        self.enter()
        v = self.open()
        click(v.new)
        v.name.SetText(v.name, "Supplies")
        click(v.save)
        click(v.farm)
        click(v.buttons[2])
        self.assertEqual(v.preset.place, "Sunken Temple")
        if automatic:
            click(v.auto)
        for i, unit in enumerate((12000, 7500, 4000), 1):
            v.item.SetText(v.item, str(8170+i))
            self.ctrl.options["items"][8170+i] = self.c.lua.table(
                vendor=unit, quality=1, name=f"Supply {i}", icon=123)
            click(v.add)
            click(v.rows[i].source)
            click(v.buttons[5])
            v.amount.Set(v.amount, unit)
            click(v.save)
        for _ in range(4):
            click(v.rows[2].more)
        click(v.rows[3].more)
        click(v.rows[2].frequency)
        return v

    def test_partial_item_data_refreshes_visible_expense_icons(self):
        v = self.preset(False)
        click(self.p.play)
        v.frame.Fire(v.frame, "OnUpdate", 1)
        cache = self.ctrl.options["items"]
        cache[8171].icon = None
        cache[8172].icon = None
        self.c.lua.execute("""
            function C_Item.GetItemInfoInstant(id)
                if id == 8172 then return id, nil, nil, "", 882 end
            end
        """)
        v.Refresh(v)
        self.assertEqual(v.rows[1].icon.icon, 134400)
        self.assertEqual(v.rows[2].icon.icon, 882)
        self.assertEqual(v.rows[1].name.text, "Supply 1")
        self.c.lua.execute("""
            function C_Item.GetItemInfo(id)
                if id == 8171 then
                    return "Supply 1", nil, 1, nil, nil, nil, nil, nil, "", 881, 12000
                end
            end
        """)
        self.api.emit("GET_ITEM_INFO_RECEIVED", 8171, True)
        self.assertEqual(v.rows[1].icon.icon, 881)
        self.assertIsNone(v.missing[8171])
        click(v.apply)
        self.assertEqual(v.rows[1].icon.icon, 882)
        self.assertEqual(v.rows[2].icon.icon, 881)
        self.assertEqual(self.ctrl.session.total.costs, 57500)

    def test_expense_control_hints_and_read_only_ledger_columns(self):
        v = self.preset(False)
        row = v.rows[2]
        for control, symbol, hint in ((row.frequency, "swap", "once per session"),
                                      (row.source, "down", "fixed cost")):
            self.assertEqual(control.symbol.symbol, symbol)
            self.assertLessEqual(control.caption.x + control.caption.w, control.symbol.x)
            control.Fire(control, "OnEnter")
            self.assertTrue(v.hint.shown)
            self.assertIn(hint, v.hint.text)
            self.assertFalse(v.feedback.shown)
            control.Fire(control, "OnLeave")
            self.assertTrue(v.feedback.shown)
        click(row.frequency)
        self.assertEqual(row.frequency.caption.text, "Session")
        row.frequency.Fire(row.frequency, "OnEnter")
        self.assertIn("each run", v.hint.text)
        row.frequency.Fire(row.frequency, "OnHide")
        self.assertFalse(v.hint.shown)
        click(row.source)
        self.assertIn("Supply 2", v.menuTitle.text)
        click(v.buttons[4])
        self.assertEqual(row.row.source, "vendor")
        click(v.tabs.Ledger)
        self.assertIn("Start or resume", v.feedback.text)
        self.assertNotIn("frequency", v.feedback.text)
        click(self.p.play)
        v.frame.Fire(v.frame, "OnUpdate", 1)
        click(v.apply)
        self.assertFalse(row.frequency.shown or row.source.shown)
        self.assertTrue(row.unit.shown and row.scope.shown)

    def test_preset_manual_application_correction_and_history(self):
        v = self.preset(False)
        click(self.p.play)
        v.frame.Fire(v.frame, "OnUpdate", 1)
        s = self.ctrl.session
        self.assertEqual(s.total.costs, 0)
        click(v.apply)
        self.assertEqual(v.page, "Ledger")
        self.assertEqual((s.total.costs, s.current.costs), (57500, 37500))
        self.assertTrue(self.ctrl.options.expenses)
        click(v.apply)
        self.assertEqual(s.total.costs, 57500)
        click(v.rows[1].less)
        self.assertEqual((s.total.costs, s.current.costs), (50000, 30000))
        self.assertEqual(v.preset["items"][2].qty, 5)
        click(v.manual)
        v.amount.Set(v.amount, 333)
        click(v.save)
        self.assertEqual(s.current.costs, 30333)
        manual = next(b for b in v.rows.values() if b.row and not b.row.item)
        click(manual.edit)
        v.amount.Set(v.amount, 222)
        click(v.save)
        self.assertEqual(s.total.costs, 50222)
        click(manual.remove)
        self.assertEqual(s.total.costs, 50000)
        click(v.toggle)
        self.assertEqual(plain(v.stats[3]), "0c")
        click(v.toggle)
        self.assertEqual(plain(v.stats[3]), "-5g 00s")
        self.api.advance(10)
        click(self.p.stop)
        record = self.ctrl.history.db.sessions[1]
        self.assertEqual(record.costs, 50000)
        click(v.rows[1].remove)
        self.assertEqual(s.total.costs, 50000)
        click(v.tabs.Presets)
        click(v.delete)
        click(v.save)
        self.assertEqual(len(self.ctrl.expenseDB.presets), 0)
        self.assertEqual(record.costs, 50000)
        self.assertEqual(sum(r.amount for r in record.expenses.values()), 50000)

    def test_automatic_boundaries_reload_and_empty_restart(self):
        self.preset()
        click(self.p.play)
        s = self.ctrl.session
        self.assertEqual(s.total.costs, 57500)
        click(self.p.nextRun)
        self.enter(None)
        self.enter()
        self.assertEqual(s.total.costs, 57500)
        self.loot(1)
        click(self.p.nextRun)
        self.assertEqual(s.total.costs, 95000)
        self.assertEqual(s.current.costs, 37500)
        self.api.emit("PLAYER_LOGOUT")
        self.login(plain_data(self.g.LootFlowSessionDB), expenses=plain_data(self.g.LootFlowExpenseDB))
        self.enter()
        s = self.ctrl.session
        self.assertFalse(self.ctrl.expensesLocked)
        self.assertEqual((s.total.costs, s.current.costs), (95000, 37500))
        self.p.summary.Fire(self.p.summary, "OnMouseUp", "RightButton")
        v = self.ctrl.dashboard.preferences.expenseView
        self.assertEqual(v.page, "Ledger")
        click(v.apply)
        self.assertEqual(s.total.costs, 95000)
        click(v.rows[1].more)
        self.assertEqual(s.current.costs, 45000)
        self.enter(None)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.enter()
        self.assertEqual(s.total.costs, 140000)
        click(self.p.play)
        self.assertEqual(s.state, "paused")
        self.enter(None)
        self.api.emit("CHAT_MSG_SYSTEM", "Sunken Temple has been reset.")
        self.enter()
        self.assertEqual(s.total.costs, 140000)
        click(v.apply)
        self.assertEqual(s.total.costs, 140000)

    def test_missing_market_quote_is_atomic_and_prices_are_frozen(self):
        v = self.preset(False)
        click(v.rows[3].source)
        click(v.buttons[1])
        click(self.p.play)
        v.frame.Fire(v.frame, "OnUpdate", 1)
        click(v.apply)
        self.assertIn("No quote", plain(v.feedback))
        self.assertEqual(self.ctrl.session.total.costs, 0)
        self.c.lua.execute("TSM_API={GetCustomPriceValue=function() return 5000 end}")
        click(v.apply)
        self.assertEqual(self.ctrl.session.total.costs, 59500)
        self.c.lua.execute("TSM_API.GetCustomPriceValue=function() return 8000 end")
        click(v.apply)
        self.assertEqual(self.ctrl.session.total.costs, 59500)
        row = next(b for b in v.rows.values() if b.row and b.row.item == 8173)
        click(row.more)
        self.assertEqual(self.ctrl.session.total.costs, 64500)

    def test_outdoor_scope_and_unknown_database(self):
        v = self.preset()
        self.enter(None)
        click(self.p.play)
        v.frame.Fire(v.frame, "OnUpdate", 1)
        self.assertEqual(self.ctrl.session.total.costs, 0)
        click(v.apply)
        self.assertEqual(self.ctrl.session.total.costs, 20000)
        db = plain_data(self.g.LootFlowExpenseDB)
        db["presets"][1]["items"][1]["qty"] = -2
        for invalid in [db, {"version": 2, "unknown": True}]:
            self.login(expenses=invalid)
            self.enter()
            click(self.p.play)
            self.assertTrue(self.ctrl.expensesLocked)
            self.assertEqual(self.ctrl.session.total.costs, 0)
            self.assertEqual(plain_data(self.g.LootFlowExpenseDB), invalid)

    def test_bag_input_and_provider_choice(self):
        self.login(before_login="""
            function ChatEdit_InsertLink() end
            function hooksecurefunc(name, callback)
                local prior = bagHook
                bagHook=function(link) if prior then prior(link) end callback(link) end
            end
        """)
        self.enter()
        click(self.p.play)
        v = self.open()
        click(v.new)
        v.name.SetText(v.name, "Leather")
        click(v.save)
        v.item.SetFocus(v.item)
        self.g.bagHook("|Hitem:8170:0|h[Rugged Leather]|h")
        self.assertEqual(v.item.text, "8170")
        click(v.add)
        click(v.rows[1].source)
        click(v.buttons[4])
        click(v.apply)
        self.assertEqual(self.ctrl.session.total.costs, 2500)
        click(v.tabs.Presets)
        click(v.rename)
        v.name.SetText(v.name, "Updated")
        click(v.save)
        click(v.apply)
        self.assertEqual(self.ctrl.session.total.costs, 2500)

    def test_select_previous_run_switch_frequency_and_restore_scope(self):
        v = self.preset(False)
        click(self.p.play)
        self.loot(1)
        click(self.p.nextRun)
        v.frame.Fire(v.frame, "OnUpdate", 1)
        click(v.tabs.Ledger)
        click(v.scope)
        click(v.buttons[2])
        click(v.apply)
        s = self.ctrl.session
        self.assertEqual((s.runs[1].costs, s.runs[2].costs), (37500, 0))
        click(v.tabs.Presets)
        click(v.rows[2].frequency)
        click(v.apply)
        self.assertEqual(s.total.costs, 57500)
        click(v.rows[2].frequency)
        click(v.apply)
        self.assertEqual((s.runs[1].costs, s.runs[2].costs), (37500, 37500))
        click(v.scope)
        click(v.buttons[1])
        click(v.manual)
        v.amount.Set(v.amount, 750)
        click(v.save)
        self.assertEqual((s.current.costs, s.total.costs), (37500, 95750))

    def test_custom_farm_auto_scope_and_duplicate_assignment(self):
        self.login(history={"version": 1, "period": 0, "sessions": {},
                            "profiles": {1: {"name": "Dragons", "place": "Sunken Temple", "default": True}}})
        v = self.preset(False)
        click(v.farm)
        click(v.buttons[2])
        self.assertEqual(v.preset.profile, 1)
        click(v.auto)
        click(v.new)
        v.name.SetText(v.name, "Another")
        click(v.save)
        click(v.farm)
        click(v.buttons[2])
        click(v.auto)
        self.assertIn("Supplies", plain(v.feedback))
        self.assertFalse(v.preset.auto)
        click(self.p.play)
        self.assertEqual(self.ctrl.session.total.costs, 57500)
        self.ctrl.Action(self.ctrl, "profile")
        self.loot(1)
        click(self.p.nextRun)
        self.assertEqual(self.ctrl.session.total.costs, 57500)

    def test_late_item_cancel_no_duplicate_and_ledger_shortcut(self):
        self.enter()
        click(self.p.play)
        v = self.open()
        click(v.new)
        v.name.SetText(v.name, "Invalid|markup")
        click(v.save)
        self.assertTrue(v.modal.shown)
        v.name.SetText(v.name, "Test")
        click(v.save)
        v.item.SetText(v.item, "130")
        click(v.add)
        self.assertEqual(v.waiting, 130)
        click(v.tabs.Ledger)
        self.ctrl.options["items"][130] = self.c.lua.table(vendor=10, quality=1, name="Test")
        self.api.emit("GET_ITEM_INFO_RECEIVED", 130, True)
        self.assertEqual(len(v.preset["items"]), 0)
        click(v.tabs.Presets)
        for _ in range(2):
            v.item.SetText(v.item, "130")
            click(v.add)
        self.assertEqual(len(v.preset["items"]), 1)
        self.ctrl.Action(self.ctrl, "breakdown")
        click(self.ctrl.editor.ledger)
        self.assertEqual(v.page, "Ledger")
        self.assertFalse(self.ctrl.editor.frame.shown)
