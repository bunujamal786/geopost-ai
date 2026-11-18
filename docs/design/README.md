# GEOPOST AI design (32 screens)
- `screens/*.dc.html`: one file per screen (HTML source, open in a browser for layout, colours, sizes, copy).
- `png/`: pictures of 8 key screens.
- Live canvas: https://claude.ai/artifact/8b9bXygKRqmxtgp5Wheqgh
Tokens: Paper #FAF8F4, Card #FFFFFF, Stone #DDD8CE, Ink #141413, Grey #6B675F, Verified #E6F0E8/#1D5F34, Coral #C93D1B (wordmark dot + lock icon only).
Fonts: Newsreader 400/500 (titles), Inter 400/500/600 (UI). Card radius 28, tile 20, buttons 56 px pill, touch targets >= 48 px.
Touch targets: 48 px minimum everywhere (owner decision, 2026-11-18). This replaces the 44 px shown in the screen mock-ups and in BUILD_PROMPT.md; build every icon button, link and tab at 48 px or larger.
Fix before building: do not name locked houses on the match screen; placeholder text use #6B675F; "Verified" = reviewed, not ownership.
