# Meta detail hover state machine — hover / leave / click-pin / outside-dismiss

User: “鼠标移上去可以看详情，移走消失，鼠标点击可以悬停，点击外处消失”.
Also the previously running app was launched for screenshot with `--meta-hover-card "Low Security Wing"`: it left `pinnedHoverName` set and the hover handler guarded on `pinnedHoverName == nil`, so all later hovers were locked out. This explains “问题依旧存在”. We now relaunch via `open dist/Firestone.app` with no hook after capture.

State changes in MetaDeckDetailView:
- `hoveredCard: RefCard?` transient; `pinnedCard: RefCard?` clicked pinned.
- preview source = `pinnedCard ?? hoveredCard`; row `highlighted` = `pinnedCard?.id == ref?.id`.
- Row Button click now pins/unpins preview (no longer sets detailCard / opens MetaCardDetailSheet).
- `.onHoverChange`: if pinnedCard != nil ignore; else sets hoveredCard in and clears only same card on exit.
- When pinned, a near-transparent full-content overlay (Color.black.opacity(0.001), contentShape Rectangle) captures tap and clears pinnedCard + hoveredCard, so click outside dismisses.
- `--meta-hover-card` screenshot hook now sets pinnedCard directly (verifies pinned state); after screenshot we kill that process and re-open the .app normally with no arguments.
- Footer hint: “Hover a card for details · click to pin · click outside to dismiss.”
- Screenshot 103.
