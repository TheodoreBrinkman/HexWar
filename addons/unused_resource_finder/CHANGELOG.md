# Changelog

## 1.2.2 — 2026-11-04
- Fixed a false positive that hit almost every project: the "unused" check never read `project.godot` itself, so any image set as the project icon, boot splash or default cursor in Project Settings was always wrongly flagged as unused even while actively in use. Found by running the scanner against a real third-party open-source project, where it flagged the project's own icon.png as unused. `project.godot` is now scanned for references like every other project file.

## 1.2.1 — 2026-11-04
- Renamed the dock's internal panel so its tab reads "UnusedResDock" instead of the generic "FinderDock" it shared with Broken Reference Finder — the two tabs were indistinguishable when both plugins were installed together.

## 1.2.0 — 2026-10-12
- New "Dead folders" check: flags whole folders where every asset file placed directly inside is unused, so you can review a leftover folder in one line instead of file by file.
- New "No license nearby" check: flags folders holding asset files (art, audio, fonts, models) that have no LICENSE, CREDITS, ATTRIBUTION or NOTICE file anywhere from that folder up to the project root — the most common reason bundled third-party content gets a store listing rejected or a DMCA complaint later.
- "Unused" results now carry a confidence tier: files whose name looks like part of a numbered set (`frame_07.png`) are marked "Low confidence" when the shared prefix (`frame_`) still appears in your code, since that's a strong sign they're loaded procedurally rather than genuinely orphaned. Everything else stays "High confidence".
- Export and dock list now cover all four checks.

## 1.1.0 — 2026-10-11
- "Unused" check now also resolves each asset's `uid://` (via `ResourceLoader.get_resource_uid`) and checks that against the project text too, so a resource referenced only by uid is never wrongly flagged.
- New "Oversized" check: flags image files over 2048px on either side, shown with their real pixel dimensions, independent of whether the image is used.
- Results list and exported report now show both categories together; export renamed `asset_audit.md`.

## 1.0.0 — 2026-10-10
- Initial release.
- Scans the whole project for image, audio, font, theme and resource files.
- Flags any file whose `res://` path does not appear as text anywhere in your `.tscn`, `.tres`, `.gd`, `.cs`, `.cfg` or `.import` files.
- Shows file size next to each result.
- Double-click a result to reveal it in your system file manager.
- "Export Markdown" button writes an `orphaned_resources.md` checklist.
