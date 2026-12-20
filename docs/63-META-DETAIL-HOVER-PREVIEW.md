# Meta deck detail — decktracker-style hover preview

User: “这个卡牌详情要和之前记牌器做的一样才行”.
- MetaDeckDetailView now mirrors deckbuilder/deck detail hover: hovered `FirestoneDeckCardRow` gets same 3D highlight (metallic bevel + glow + scale 1.06 + y lift), and a 260pt `HearthstoneCardRender` preview + card name appears adjacent.
- Implementation: `hoveredCard: RefCard?`, `cardFrames: [String: CGRect]` via `MetaCardFrameKey` PreferenceKey, GeometryReader on each card button using `.named("metaDetail")` coordinate space. Overlay places preview at frame.maxX+22 (flips to left if would overflow), y = frame.midY - (260*776/512+22)/2 → vertically centered.
- Frame dict keyed by lowercase card name (meta card id is prefixed e.g. standard0-TIME_218; RefCard.id is TIME_218 → key mismatch was a bug fixed after first attempt).
- Click still sets detailCard and opens MetaCardDetailSheet. Hover preview allowsHitTesting(false).
- `--meta-hover-card <name>` pinned screenshot hook; `pinnedHoverName` also passes highlighted to the pinned row.
- Screenshot 102.
