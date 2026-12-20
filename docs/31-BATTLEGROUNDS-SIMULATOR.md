# Battlegrounds · Simulator slice

Reference `Battlegrounds_App_window/043_e8d8e63e.png`.

- `BattlegroundsSimulatorBackend.swift`: Turn 9, hero health 7 (top) / 15 (bottom), 7 top minions (23/20, 10/11, 8/4, 21/22, 8/9, 3/2, 8/8) and 7 bottom (2/2, 57/59, 3/3, 21/20, 4/6, 6/6, 31/30) from screenshot; Global effects Undead Army / Eternal Legion inputs; Win 99.2%, Tie 0.8%, Loss 0.0%; 11.5 / 5.0 / 99.2% stats; Reposition and Reset state; Simulate async mock; Copy writes mock BGSIM code to clipboard.
- `BattlegroundsSimulatorViews.swift`: full board layout with Turn 9 + `?`, hero rows with hero power 11 badges, minion tiles with bottom attack/health and golden stars, global effect fields, Simulate/Reposition, Win/Tie/Loss with play triangles, 11.5/5.0 damage stats, Import/Copy/Reset footer.
- Removed duplicated central attack number after screenshot review (bottom-left attack + bottom-right health only, matching 043).
- Shell wires battlegrounds/simulator; new env object; self-test turn 9, 7/7 boards, health 7/15, 99.2/0.8/0.0, reposition + reset → PASS.
- Screenshot 47-en-bg-simulator.png.
- Limitation: original minion portrait art replaced by gradient tiles with symbols; board is a static mock (not a combat simulator); no drag-and-drop repositioning (button reverses order).
