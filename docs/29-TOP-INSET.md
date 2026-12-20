# Global page top inset

User feedback on `Categories ›`: heading was too tight against the top tab divider.
- Added `.padding(.top, 8)` to `ShellView.pageBody` so every page starts 8pt lower from the divider (existing per-view top paddings remain).
- Recaptured `41-en-achievements-categories.png`; the Categories heading now has readable gap to the top divider while content still fits.
