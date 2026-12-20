# Meta detail: narrow 3-column cards like Firestone / deckbuilder

User: “仔细看原版做的很窄，你就做成套牌工具外观那样，交互保留可以吗”.

Firestone source (REA): `libs/legacy/feature-shell/src/lib/css/component/decktracker/main/constructed-meta-deck-details-cards.component.scss`
```
.constructed-meta-deck-details-cards { display:flex; justify-content:space-around; width:100%; }
.container { display:flex; flex-direction:column; flex-basis:23%; align-items:center; }
```
So columns are 23% of content width, not 3 equal flexible columns.
Our previous HStack(spacing:22) used `.frame(maxWidth:.infinity)` per column, stretching to ~380pt. Changed to fixed 284pt (=1232*23%≈283.4) per column, spacing95, HStack centered → 3 columns exactly space-around (95 edges/gaps). Looks like deckbuilder's 300-wide list.
All interactions preserved: hover 260 preview with 3D highlight, click pin, outside dismiss, duplicate-key state machine. Screenshot 105 (Low Security Wing pinned).
