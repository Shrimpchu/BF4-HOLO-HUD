---
name: hd2-patch-font-extract
description: >-
  Extract and verify embedded OTF/TTF fonts from Helldivers 2 .patch_0 files
  when the OpenType name table is spoofed for engine replacement.
---

# HD2 Patch Font Extraction & Verification

1. **Scan for SFNT headers**: Search `.patch_0` for `OTTO` (OTF) or `\x00\x01\x00\x00` (TTF) signatures.
2. **Do not trust the `name` table alone**: Modded HD2 font patches often spoof `name` (e.g. `MXiangHe Hei SC`) so the game engine replaces the target font.
3. **Verify weight & style**: Inspect `OS/2.usWeightClass` (e.g., `500` Medium/W5 vs `700` Bold) and render a sample preview if multiple font entries exist.
4. **Guard glyph generators**: Static/non-variable fonts extracted from patches may lack an `fvar` table; guard `tt['fvar']` access before reading variation axes.
