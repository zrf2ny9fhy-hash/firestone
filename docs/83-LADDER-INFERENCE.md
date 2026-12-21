# Ladder inference layer (0.3.4)

Lobby OCR can miss the post-match (or next pre-match) reading. `LadderInferenceEngine`
fills that gap from the last known reading + the game result, and compares the prediction
with any later OCR reading instead of silently overriding it.

## Rule model (baseline, assumes no seasonal Star Bonus)

- Five leagues x ten divisions x 3 stars. A rank's 3 stars and the next rank's 0 stars
  are the same progress (total = index * 3 + stars).
- Win: +1 star. Loss: -1 star. Loss at 0 stars drops to the previous rank with 2 stars.
- Rank floors every 5 ranks (10 and 5): a loss there only removes the star; no demotion.
- Winning the previous two non-drawn ranked games grants +2 stars per win, but only while
  the displayed rank is below Diamond 5 (Diamond 6 3 stars is still below D5).
- A win at Diamond 1 with 3 stars (total 150) promotes to Legend. Legend has no stars and
  stays Legend for the remainder of the season; its rank number is not predicted.
- A new calendar month resets the local streak and breaks the inference chain.

## Verification

`LocalGame.ladderInference` stores the prediction and `matchedObservation: Bool?`:
- if the game has an OCR `after` reading, the prediction is compared with it;
- else the next game's observed before-reading verifies the pending prediction;
- if OCR disagrees the OCR value is authoritative (e.g. a seasonal Star Bonus was active);
  a mismatch is recorded, never used to overwrite observed data.
`inferredBefore` fills a missing before-reading from the previous effective state.
UI shows inferred-after progression with `（推断）`.

CLI: `FirestoneUIPrototype --ladder-audit` prints the local history ledger.
