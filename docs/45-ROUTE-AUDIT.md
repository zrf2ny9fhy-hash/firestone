# Route audit (after residual tabs + reference library tabs)

- Models.swift declares 53 PageTabs across 16 AppSections.
- Python audit: all declared tab ids are routed by `activeTabID ==` except:
  - match-stats, xp-graph → handled inside ProfileView(tabID:)
  - general → handled by `store.section == .general { SettingsMockView() }`
- `ModulePlaceholderView` struct and call removed from ShellView (grep count 0). Defensive fallback is `EmptyView()`.
- Added tabs: arena/card-library, battlegrounds/hero-library, battlegrounds/minion-library. Previous meta-trinkets placeholder now ReferenceTrinketLibraryView.
- Screen count was 50 before; after library additions 53.

Command used:
```
python3 - <<'PY'
import re
m=open('Models.swift').read(); sv=open('ShellView.swift').read()
declared=re.findall(r'PageTab\(id: "([^"]+)"',m)
routed=set(re.findall(r'activeTabID == "([^"]+)"',sv))
print(len(declared), [x for x in declared if x not in routed])
PY
```
Result: 53 declared; not matched: ['match-stats','xp-graph','general']; ModulePlaceholderView occurrences: 0 after removal.

## Round 27 correction

The ModulePlaceholderView struct + fallback were still present at the time of the first audit note above. They have now actually been deleted from ShellView (grep count 0); unmatched fallback is EmptyView(). SettingsMockView was kept.
