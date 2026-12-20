# Meta detail: hover and click both show the same card face only

User: “我想要的是卡牌详情，鼠标点击所看到的和鼠标移上去看到的一致，就看到卡面即可”.

- Removed the modal detail path from MetaDeckDetailView: `detailCard` state, `.sheet(item:)`, and `--meta-card-detail` hook removed. Single click now only toggles pinned preview.
- Hover and click-pinned preview share the exact same view state (`preview = pinnedCard ?? hoveredCard`) and the same 260pt HearthstoneCardRender.
- Removed the name Text under the card preview; just the card face is shown. Centering uses image-only height 260*776/512.
- Kept narrow 284pt 23% columns and 3D row highlight, hover show/leave hide, click pin, outside click dismiss, duplicate-key state machine.
- `--meta-hover-card` screenshot hook remains (verifies pinned state); after capture the app is relaunched normally with no hook.
- Screenshot 106.
