# How Roger is built

Roger is a native macOS app (Swift, SwiftUI). You record yourself talking to the camera; Roger transcribes it on the Mac, asks Claude how to edit it, and renders the result on the GPU. Everything except the transcript, a few frames and your requests stays on your Mac.

## The pieces

| Folder | What's there |
|---|---|
| `App/UI` | `Studio` (everything the app does: recording, editing, undo, export) and the views |
| `App/Core` | What's decided and drawn: the edit (`Plan`), pieces, places, letters, captions, the scene, the making-of, and the editor's answers turned into changes |
| `App/AI` | Claude: through the person's own API key, Roger's server (free videos, Starter), or Claude Code in Debug builds |
| `App/Media` | Camera, microphone (holding Space), the engine runner, images and web search, files |
| `App/Measure` | Anonymous usage events and problems (see the privacy page) |
| `Engine` | `studio`, a helper inside the app: hears (transcription), cuts, finds the face, renders, makes the making-of |
| `Shared` | What the app and the engine both read: the contract between them, the catalog of styles |
| `Resources/prompts` | What Claude is told: `assembler.txt` is the editor; the others find, choose and describe images |
| `tests` | `tests/all.sh` runs everything (`--quick`: without asking Claude). Tests on real recordings need `tests/takes` (not in git: they are people's faces) and are skipped without it |
| `scripts` | Helpers for development (see each script's first lines) |
| `web` | The download page and the update feed (Sparkle) |

## A video's journey

1. **Record**: the camera and the microphone, in parts if paused (`App/UI/Studio+Recording.swift`).
2. **Hear**: the engine transcribes on the Mac (`Engine/Hearing.swift`), finding the language the first time.
3. **Edit**: Claude reads the numbered words and answers what to cut, move and put on screen (`Resources/prompts/assembler.txt`, `App/Core/Assembler.swift`).
4. **Place**: pieces nobody placed are shown to Claude as pictures and placed by looking (`App/Core/Placing.swift`).
5. **Render**: the engine draws the result; a change only renders again what changed (`Engine/Render.swift`, `Engine/Parts.swift`).
6. **Ask for more**: holding Space, in any language; each change can be undone.

## Building

`./build.sh` builds `build/test/Roger.app` (Debug, as "Roger Dev", with its own data). `./build.sh Release` builds the release. Needs macOS 26, Apple silicon, Xcode and `xcodegen`. To sign with your own team, change `DEVELOPMENT_TEAM` in `project.yml`.

`./release.sh` signs, notarizes and packs a DMG (who signs comes from `.release.env`, not in git). `./publish.sh` puts it on the download page and in the update feed.
