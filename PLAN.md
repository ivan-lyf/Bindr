# Bindr: Project Plan

> **Your whole course, AI-ready.**
> A macOS menu bar app that turns course material (PDFs, slides, docs, photos, lectures) into a well-organized library that a student's own AI (Claude or ChatGPT) can tutor them from, using the plan they already pay for.

---

## 0. Principles

1. **It lives in the menu bar.** No Dock icon and no main window. Everything happens in a popover under the menu bar icon.
2. **The student never sees anything technical.** No Markdown, Git, terminal or API keys. They see courses, files, progress and a "Study" button.
3. **Files are the single source of truth.** The app, the MCP server and coding agents all read and write the same folder.
4. **Local first, cloud optional.** Everything works offline on the Mac. iCloud or GitHub backup is optional.
5. **No AI inside the app.** Conversion uses Apple frameworks and local tools. The student's own AI does the tutoring on their own plan.
6. **One click to connect.** Choose Claude or ChatGPT, click once, and start studying.

**Target user:** a student with no technical background who uses ChatGPT or Claude like a search box and pastes PDFs until the chat breaks.

**Core idea:** instead of uploading whole PDFs (which fills the context window), the AI searches the library and reads only the sections it needs, and remembers progress between sessions.

---

## 1. Features

### Getting material in
- **Drop on the menu bar icon.** The icon highlights while a file is dragged over it. On drop, the popover opens with "Add to…" and a suggested course and section.
- **"Add to Bindr" in Finder** (right-click → Quick Actions) and from the Share menu.
- **Watched folders.** Files dragged into a course folder in Finder are converted automatically.
- **Supported formats:** PDF, DOCX, PPTX, XLSX, images (PNG, JPG, HEIC), audio (M4A, MP3) and video (MP4, MOV).
- **Background queue.** The icon shows a progress ring, and a notification appears when conversion finishes ("Week 3 slides are ready to study").

### Organizing
- Courses (name, emoji, color, optional exam date) containing sections ("Week 1," "Midterm review"…).
- Rename, reorder, move or delete items. Changes are mirrored to the folders.
- **Version history:** "Restore an earlier version" for any file, powered by local Git behind the scenes.

### Studying
- **One-click Connect to Claude or ChatGPT** (MCP mode), the main path.
- **Open in Claude Code / Codex / Cursor** (coding mode) for more advanced users.
- **Study actions:** Quiz me, Flashcards, Review my weak spots, Exam plan, Explain a topic.
- **Progress:** each topic is marked new, learning, shaky or mastered. The app shows "due for review today" and an exam countdown.
- **Exports:** flashcards to Anki (CSV/TSV), practice exams to PDF.

### Settings (inside the popover)
- **How I learn:** teaching style, honesty guard (hints, not answers), "only use my material," citations, language, quiz length.
- **Library location** (default `~/Documents/Bindr`).
- **Backup:** iCloud status and the optional GitHub toggle.
- **Connections:** status of Claude, ChatGPT, Claude Code and Codex, with "Fix it" buttons.
- **Smart reading:** download the transcription model for videos.

---

## 2. Design: Apple-native, menu bar only

### Menu bar icon
A template SF Symbol (a ring-binder glyph, or `books.vertical` for now), so it adapts to light and dark mode automatically.

| State | Icon |
|---|---|
| Idle | Binder glyph |
| Drag hovering | Filled and highlighted, with a light haptic bump on Force Touch trackpads |
| Converting | Small circular progress ring |
| Done | Brief checkmark |
| Needs attention | Small dot badge |

- **Left-click** opens the popover. **Right-click** opens a classic `NSMenu`: Add Files…, Open Library in Finder, Pause Backup, Quit Bindr.
- **Global hotkey** (⌥⌘B by default) opens the popover from anywhere.

### Popover (about 380 × 560 pt, NavigationStack inside)

```
┌──────────────────────────────────────┐
│  🔍 Search notes…              ⚙︎    │
├──────────────────────────────────────┤
│  CONTINUE                            │
│  ┌────────────────────────────────┐  │
│  │ 🧬 BIO 110 · Week 3            │  │
│  │ 4 topics due · Exam in 9 days  │  │
│  │ [ Study with Claude ▸ ]        │  │
│  └────────────────────────────────┘  │
│  COURSES                             │
│  🧬 BIO 110            ◔ 62%    ›    │
│  💻 CS 101             ◑ 48%    ›    │
│  📐 MATH 221           ○ new    ›    │
│  ＋ New Course                       │
├──────────────────────────────────────┤
│  ⟳ Converting "Lecture 7.mp4" 41%    │
└──────────────────────────────────────┘
```

**Course view:** progress ring at the top, sections as an inset list, files with type icons (Quick Look on space bar), and a prominent **Study** menu button (Quiz / Flashcards / Weak spots / Exam plan).

**Drop flow:**
```
Add "Lecture 7.pdf" to…
  Course   [ 💻 CS 101        ▾ ]
  Section  [ Week 7 (new)     ▾ ]
                     [ Cancel ] [ Add ]
```

**Connect screen:**
```
┌──────────────────────────────────────┐
│  Which AI do you study with?         │
│                                      │
│  ┌──────────────┐  ┌──────────────┐  │
│  │   ✳ Claude   │  │  ◎ ChatGPT   │  │
│  │   Connect    │  │   Connect    │  │
│  └──────────────┘  └──────────────┘  │
│                                      │
│  ✓ Works with your existing plan.    │
│    Your files stay on this Mac.      │
└──────────────────────────────────────┘
```

### Visual language
- SwiftUI with `.regularMaterial` backgrounds, and Liquid Glass (`glassEffect`) on macOS 26 with a fallback on older versions.
- SF Pro, SF Symbols throughout, system accent color, and per-course tint colors.
- Native controls only: `Toggle`, `Picker`, `Gauge`, `ProgressView`, `ContentUnavailableView`.
- Quick Look (`QLPreviewPanel`) previews converted notes. It's the system panel, so there's still no app window.
- Full keyboard support: ⌘N new course, ⌘F search, ⌘, settings, Esc to close.
- **Launch at login** through `SMAppService` (on by default, can be turned off).

### Onboarding (4 cards inside the popover, about 3 minutes)
1. **Name your first course** (name, emoji, optional exam date).
2. **Drop a file**, with conversion shown live. This step also prepares the student for the "Allow access to Documents" prompt.
3. **How do you learn?** Pick a style card + honesty guard.
4. **Connect your AI:** Claude or ChatGPT, one click, then a starter prompt to try ("Quiz me on what I just added").

---

## 3. Tech stack

| Layer | Choice | Why |
|---|---|---|
| Language/UI | **Swift 6 + SwiftUI**, AppKit for the shell | Native feel |
| Menu bar shell | **`NSStatusItem` + `NSPopover`** hosting SwiftUI | `MenuBarExtra` can't accept file drops on the icon or open itself from code |
| No Dock icon | `LSUIElement = YES` in Info.plist | Menu-bar-only app |
| Minimum OS | macOS 14, with macOS 26 enhancements | Covers most current students |
| Shared core | Swift package **`BindrCore`**: folder layout, models, event log, search | Used by both the app and the MCP helper |
| Search index | **SQLite FTS5** via the system `SQLite3` library, in WAL mode | Fast full-text search, safe concurrent reads; rebuildable from the files; no dependency |
| File watching | **FSEvents** | Notices files added in Finder or edited by an agent |
| PDF/Office → MD | **Native converters** in `BindrConvert`: PDFKit (text layer, bookmarks → headings), AppKit text importers (DOCX, DOC, RTF, ODT, HTML), PPTX slide XML read via the system `unzip` | No Python, no sidecar, tiny app. MarkItDown stays a fallback only if real course files show native quality isn't enough (§9) |
| PDF rendering | **PDFKit** | Page images and detecting empty (scanned) pages |
| OCR | **Vision** (`VNRecognizeTextRequest`) | Free, offline, accurate |
| Audio/video | **AVFoundation** (extract audio and frames) + **WhisperKit** (local transcription with Core ML) | No ffmpeg, no API key |
| Slide-change detection | Vision `VNGenerateImageFeaturePrintRequest` distance between sampled frames | Built in |
| MCP server | Swift command-line helper **`bindr-mcp`** inside the app bundle: a small hand-written JSON-RPC loop over stdio (tools, prompts, resources) | Shares `BindrCore` with the app; no SDK dependency for a few hundred lines of protocol |
| Git | A small built-in **Git object writer** in `BindrCore` (SHA-1 via CryptoKit, zlib via Foundation), with the Git data stored outside Documents | Real Git format (`git log`, `git status` and agents work) without libgit2 or the macOS developer-tools prompt; avoids iCloud corruption. GitHub push (Phase 4) may still need libgit2 or a pack writer |
| GitHub | OAuth **device flow**, token in **Keychain**, REST API to create the repo | No password typing |
| Notifications | UserNotifications | "Ready to study" |
| Shortcuts | App Intents | "Add file to course" in Shortcuts and Spotlight |
| Updates | **Sparkle** | Standard for apps distributed outside the App Store |
| Distribution | Notarized DMG, Developer ID signing | The App Store sandbox would block the Python sidecar and the AI-app config integration |

**No third-party dependencies:** everything above is an Apple framework or a system library. App size: about 4 MB (measured, release build). The Whisper model (about 150–600 MB) downloads only when the student first adds a video.

---

## 4. Library location and folder structure

### Default location: `~/Documents/Bindr`
That's where beginners expect their files. The student can change it in Settings → Library location; the app moves the library and updates every server path.

Documents brings three side effects, each handled:

| Issue | Fix |
|---|---|
| **macOS permission prompts:** "Bindr would like to access your Documents folder," and later the same for Claude or ChatGPT when the server reads files | Onboarding prepares the student: "You'll see a permission popup next, click **Allow**," with a screenshot. It appears once per app. |
| **iCloud "Desktop & Documents" sync** can corrupt a `.git` folder and creates `file 2.md` duplicates | Git's data lives in `~/Library/Application Support/Bindr/git/<library-id>/`. The library contains only a small `.git` *file* that points there (libgit2 supports this). The student sees no difference. |
| **iCloud "Optimize Mac Storage"** can move files to the cloud, so the server finds empty placeholders | `BindrCore` checks whether a file is downloaded before reading it, and asks iCloud to download it if not. Onboarding suggests right-clicking the folder → **Keep Downloaded**. |

If iCloud Documents sync is on, the popover shows **"Backed up with iCloud ✓"**, and GitHub becomes optional (needed only for studying in Claude Code on the web or on a phone).

### Layout
```
~/Documents/Bindr/
├── AGENTS.md                    # generated: how to tutor, how the library is organized
├── CLAUDE.md                    # one line: @AGENTS.md
├── .mcp.json                    # lets Claude Code use the Bindr tools (§7)
├── .claude/
│   ├── settings.json            # pre-allows the Bindr tools
│   └── skills/
│       ├── quiz/SKILL.md
│       ├── flashcards/SKILL.md
│       ├── review-weak-spots/SKILL.md
│       ├── exam-plan/SKILL.md
│       └── explain/SKILL.md
├── .bindr/
│   ├── library.json             # course order, app version, schema version
│   ├── preferences.json         # study preferences (source of truth)
│   ├── jobs.json                # conversion queue (survives quitting)
│   ├── mcp-status.json          # heartbeat from bindr-mcp (which AI, last used)
│   └── index.sqlite             # search index (gitignored, rebuildable)
├── .git                         # a file pointing to ~/Library/Application Support/Bindr/git/…
├── .gitignore                   # _sources/, .bindr/index.sqlite, .bindr/jobs.json, .DS_Store
├── .gitattributes               # *.jsonl merge=union
│
└── cs101/
    ├── course.md                # front matter: name, emoji, color, exam_date, overrides
    ├── INDEX.md                 # generated map: sections → files → topics
    ├── week-03-sorting/
    │   ├── lecture-07.md        # converted notes
    │   ├── lecture-07.assets/   # page images, slide snapshots
    │   └── recording-07.md      # transcript, timestamps + slides
    ├── _sources/                # originals (gitignored)
    │   └── week-03-sorting/Lecture 7.pdf
    └── _study/
        ├── log.jsonl            # ★ source of truth for progress (append-only)
        ├── progress.md          # generated from the log
        ├── mistakes.md          # generated from the log
        ├── flashcards.csv
        └── notes/               # summaries, exam plans saved by the AI
```

### How folders get created
| Student action | What Bindr does |
|---|---|
| **New Course** "CS 101 – Intro to Programming" 💻 | Creates `cs101/` (short slug) with `course.md`, `_study/` and an empty `INDEX.md`, adds it to `library.json`, regenerates `AGENTS.md`, commits. |
| **New Section** "Week 3: Sorting" | Creates `week-03-sorting/` and updates `INDEX.md`. |
| **Drops a file** | Copies the original to `_sources/<section>/`, converts it to `<section>/<name>.md` plus `.assets/`, indexes it, regenerates `INDEX.md`, commits. |
| **Renames** | Updates the display name in `course.md` only. The folder slug stays the same, so links and progress don't break. |
| **Drops a file into a folder in Finder** | FSEvents notices it, and the file is converted in place. |

### Converted file format
```md
---
title: Lecture 7 – Merge Sort
source: _sources/week-03-sorting/Lecture 7.pdf
type: slides
pages: 34
ocr_pages: [12, 13]
converted: 2026-12-15
converter: markitdown 0.x + vision
---
## Divide and conquer  <!-- p.3 -->
...
![Page 12](lecture-07.assets/p012.jpg)
**Text found on page 12 (OCR):** …
```
Page images are JPEGs about 1,200 px wide (roughly 100 KB each), saved only for pages with figures or pages that needed OCR.

---

## 5. Progress, mistakes and study preferences

### Design rule: an append-only event log, with views generated from it
- **`_study/log.jsonl` is the source of truth.** Each line is one event and nothing is ever rewritten, so it merges cleanly across Macs and GitHub (`merge=union`).
- **Bindr generates `progress.md` and `mistakes.md`** from the log, so they're always clean and readable by agents.
- **All writes go through the Bindr tools** (MCP), in both modes. `AGENTS.md` says: "Files in `_study/` are generated. Record progress using the Bindr tools."

```jsonl
{"t":"2026-12-15T14:02Z","type":"session_start","course":"cs101","mode":"quiz","agent":"claude-desktop"}
{"t":"2026-12-15T14:05Z","type":"answer","topic":"merge-sort","correct":false,"q":"Why is merge sort O(n log n)?","note":"Thought splitting was O(n)","ref":"week-03-sorting/lecture-07.md#p12"}
{"t":"2026-12-15T14:09Z","type":"answer","topic":"merge-sort","correct":true}
{"t":"2026-12-15T14:20Z","type":"session_end","summary":"Merge sort mostly solid; recursion depth still shaky."}
```

### Topics
- On import, Bindr extracts headings into `INDEX.md` as candidate topics, with stable ids such as `merge-sort`.
- The `list_topics` tool returns the known topics, so the AI reuses existing names instead of inventing duplicates. It can still add new ones.

### Progress and spaced repetition
- Topic status (new → learning → shaky → mastered) is based on recent answers.
- **Leitner boxes** schedule reviews: correct answers move a topic up (1 → 3 → 7 → 14 → 30 days), wrong answers move it back to box 1. FSRS can be swapped in later.
- Bindr shows "due today" on the home card. The AI gets it from `get_due_reviews`.

### Mistakes
- A wrong answer creates a mistake entry: topic, question, what the student thought, the correct idea, and a source reference.
- The mistake is **resolved automatically** after two later correct answers on that topic.
- `mistakes.md` lists open mistakes first, which feeds "Review my weak spots."

### Study preferences
Source of truth: **`.bindr/preferences.json`**, edited only from the "How I learn" screen, with per-course overrides in `course.md`:
```json
{
  "style": "socratic",
  "honesty_guard": true,
  "only_my_material": true,
  "cite_sources": true,
  "language": "en",
  "quiz": { "length": 5, "format": "mixed" },
  "session_wrapup": true
}
```
`style` is one of `socratic`, `clear`, `brief` or `beginner`. `honesty_guard` means hints, not answers, on homework.

From that one file, Bindr generates **two outputs**, one per mode:
- **Coding mode:** the managed block in `AGENTS.md`, between `<!-- bindr:managed:start -->` and `<!-- bindr:managed:end -->`. Anything outside the markers is left untouched.
- **MCP mode:** the server's `instructions` (sent when the connection starts) plus the `get_study_preferences` tool, which always returns the latest values.

Within 7 days of a course's exam date, sessions automatically focus on due topics and practice exams.

---

## 6. MCP mode: one-click connect (main path)

### How it runs
```
Claude Desktop / ChatGPT ──starts──► Bindr.app/Contents/MacOS/bindr-mcp --library ~/Documents/Bindr
          ▲     stdio (JSON-RPC)            │ reads files + index.sqlite
          └──────────────────────────────────┘ appends to _study/log.jsonl
```
- `bindr-mcp` is a small command-line program inside the app bundle. The AI app starts it and talks to it over stdin/stdout.
- It works even if the menu bar app isn't running, because both share `BindrCore` and the files.
- Bindr watches `log.jsonl`, so the progress UI updates live while the student studies.

### Connect to Claude (one click)
1. The button opens the bundled **`Bindr.mcpb`** desktop extension.
2. Claude Desktop shows its own **Install** dialog, and the student clicks Install.
3. If Claude isn't installed, the button changes to "Get Claude" and links to the download page.
4. **Fallback:** Bindr adds the server to `~/Library/Application Support/Claude/claude_desktop_config.json` itself (after a backup) and shows "Restart Claude to finish."

### Connect to ChatGPT (one click)
1. The ChatGPT desktop app can run local MCP servers, and it shares that setting with Codex. The button adds a `bindr` entry to `~/.codex/config.toml` (after a backup):
   ```toml
   [mcp_servers.bindr]
   command = "/Applications/Bindr.app/Contents/MacOS/bindr-mcp"
   args = ["--library", "/Users/<name>/Documents/Bindr"]
   ```
2. It shows "Restart ChatGPT to finish," then confirms the connection through the heartbeat.
3. **Official route:** apply early to list Bindr as a "Desktop only" plugin in OpenAI's plugin directory. Plugins with a local server are currently limited to approved partners. Once approved, the button simply opens the directory listing.

**Verify early:** whether a server added through the Codex config appears in **regular ChatGPT chats** or only in the **Codex** part of the app. That decides whether this is truly one click for beginners.

**ChatGPT on the web and phone** needs a remote server (HTTPS). That's Phase 4.

### Connection status
- `bindr-mcp` writes a heartbeat to `.bindr/mcp-status.json` (which AI, last used).
- The popover shows **"✓ Connected to Claude · last used 5 min ago,"** or a **"Fix it"** button that re-runs the setup.
- A student can connect both apps. Progress is shared because both write to the same log.

### Tools
| Tool | Purpose |
|---|---|
| `list_courses` | Courses with progress summaries and exam dates |
| `get_course(course)` | `course.md` + `INDEX.md` + what's due |
| `search(query, course?)` | FTS5 results with snippets and `file#page` references |
| `read_material(path, from?)` | Returns the file in chunks of about 4k tokens with a `next` cursor |
| `list_topics(course)` | Known topics, to avoid duplicates |
| `get_study_preferences(course?)` | Latest preferences, including course overrides |
| `get_due_reviews(course?)` | Spaced-repetition queue |
| `get_mistakes(course, open_only=true)` | Weak spots |
| `record_answer(course, topic, correct, question, note?, ref?)` | Updates progress and mistakes |
| `start_session` / `end_session(summary)` | Session log; the summary is shown to the student next time |
| `save_flashcards(course, cards[])` | Appends to `flashcards.csv` |
| `save_note(course, title, markdown)` | Saves summaries and exam plans into `_study/notes/` |

The server also offers:
- **Prompts** that appear as menu items in the AI app: Quiz me · Flashcards · Review weak spots · Exam plan · Explain a topic.
- **Resources:** each converted file as `bindr://cs101/week-03-sorting/lecture-07.md`.

**Safety:** every path is resolved and must stay inside the library. Writes only append to `_study/`, and the tools can't delete anything.

**Study buttons in the popover:** "Quiz me on Week 3" copies the prompt to the clipboard, brings Claude or ChatGPT to the front, and shows the hint "Paste (⌘V) and press Return."

---

## 7. Coding mode (Claude Code, Codex, Cursor)

The library root opens as a ready-made **Claude Code project**:

| File | Role |
|---|---|
| `AGENTS.md` | Tutor instructions (managed block) + "how this library is organized" + "record progress only with Bindr tools" |
| `CLAUDE.md` | `@AGENTS.md`, because Claude Code reads `CLAUDE.md` while Codex and others read `AGENTS.md` |
| `.claude/skills/*` | Quiz, flashcards, weak spots, exam plan, explain. Each skill says which Bindr tools to call. |
| `.mcp.json` | Points Claude Code at the **same `bindr-mcp` server**, so progress tracking is identical in both modes |
| `.claude/settings.json` | Pre-allows the Bindr tools and reading the library, to avoid a flood of permission prompts |

```json
{ "mcpServers": { "bindr": {
    "command": "/Applications/Bindr.app/Contents/MacOS/bindr-mcp",
    "args": ["--library", "/Users/<name>/Documents/Bindr"] } } }
```
Bindr rewrites the absolute paths on launch, in case the app or the library was moved. Claude Code asks once to trust a project's `.mcp.json` servers, and onboarding explains that step with a screenshot.

### "Open in…" menu
- **Claude Code (desktop app):** if there's no link to open a folder directly in its Code tab, the button brings Claude to the front and shows a 2-step guide ("Code tab → Choose folder → Bindr"), with the folder revealed in Finder.
- **Claude Code / Codex CLI:** opens Terminal and runs `cd ~/Documents/Bindr && claude` (or `codex`), but only if the command is installed. Otherwise the option is hidden.
- **Cursor / VS Code:** `open -a "Cursor" ~/Documents/Bindr`.
- **Codex:** reads `AGENTS.md`, and gets the Bindr tools from the same `~/.codex/config.toml` entry as ChatGPT.

**Always open the library root**, not a course folder, so the instructions and skills load. The starter prompt names the course ("We're studying CS 101, Week 3. Quiz me.").

### MCP vs. coding mode
| | MCP mode | Coding mode |
|---|---|---|
| Who it's for | Every student, especially beginners | Curious or technical students |
| Where they chat | Normal Claude or ChatGPT chat | Claude Code, Codex, Cursor |
| Reads material through | Bindr tools | Reading files directly + Bindr search |
| Records progress through | Bindr tools | **The same Bindr tools** (via `.mcp.json`) |
| Gets preferences from | Server instructions + tool | `AGENTS.md` managed block |
| Can create new files | Through `save_note` / `save_flashcards` | Freely, inside the library |

Both modes write through one server into one append-only log, so progress carries over between them.

---

## 8. Backup

### iCloud (automatic, if the student uses it)
If iCloud Documents sync is on, the library is already backed up and appears on the student's other Macs. Git's data lives outside iCloud (§4), so there's no corruption.

### GitHub (optional): "Back up & study anywhere"
1. **Sign in with GitHub** using the device flow: the popover shows a code, opens the browser, and the student approves. The token goes in the Keychain.
2. Bindr creates a **private** repo `bindr-library` (one repo for the whole library).
3. It pushes using the embedded libgit2.

**How syncing works**
- **Auto-commit:** 60 seconds after changes stop, with plain messages ("Added Lecture 7 to CS 101," "Study session: CS 101").
- **Pull** on launch and before every push. **Push** every few minutes while online, and before the Mac sleeps.
- **Conflicts:** `log.jsonl` merges automatically (union). Generated files are regenerated after a merge. Converted notes are written only by Bindr, so they rarely conflict.
- **Never committed:** `_sources/` and `.bindr/index.sqlite`. Bindr warns if the repo approaches GitHub's size limits.
- **Copyright:** the repo is always private. If the student makes it public, Bindr shows a warning about course materials.

**What GitHub adds:** studying in Claude Code on the web or on a phone (by opening the repo there), and history in the cloud.

---

## 9. Conversion pipeline

```
Drop ─► Job queue (.bindr/jobs.json, survives quitting)
          │
          ├─ PDF ─► PDFKit text + bookmarks ─► check pages
          │            └─ empty or low-text page ─► render ─► Vision OCR ─► merge
          │            └─ page with images ─► save JPEG + link
          ├─ DOCX/DOC/RTF/ODT ─► AppKit importer (font size → headings, lists, tables)
          ├─ PPTX ─► slide XML (titles, bullet levels, tables, speaker notes, slide pictures)
          ├─ XLSX ─► not yet (planned: sheet XML → Markdown tables)
          ├─ Image ─► Vision OCR ─► .md with image + "text found"
          └─ Audio/Video ─► AVFoundation audio ─► WhisperKit (timestamped)
                         └─ frames every 2 s ─► feature-print distance ─► slide snapshots ─► OCR
                         └─ merge: "### Slide 4 [12:34]" + snapshot + slide text + what was said
          ▼
       write .md + assets ─► update INDEX.md ─► FTS index ─► git commit ─► notification
```

- **No AI keys anywhere.** Diagrams and handwriting are kept as images next to the text. The student's AI reads them with its own vision ability at study time.
- Conversion runs at background priority, so the Mac doesn't slow down.
- The `converter` field in the front matter allows a "Re-convert with a newer version" option later.
- Native PDF text has no table structure. If tables or multi-column layouts prove poor on real course PDFs, consider MarkItDown or Docling as an optional sidecar for flagged files only, keeping the default app small.

---

## 10. Roadmap

| Phase | Scope | Rough time (solo) |
|---|---|---|
| **0, prove it** | Python script: MarkItDown + OCR fallback on real courses. Minimal Python `bindr-mcp`. Connect to Claude Desktop and ChatGPT desktop and check that tutoring is better than with uploaded PDFs. | 1–2 weeks |
| **1, MVP** | Menu bar shell, popover, onboarding, courses and sections, drop → PDF, DOCX, PPTX and images, `~/Documents/Bindr` with Git outside iCloud, preferences → `AGENTS.md`, Swift `bindr-mcp` with read + progress tools, one-click Connect for Claude (`.mcpb`) and ChatGPT (Codex config) | 6–8 weeks |
| **2, study loop** | Event log → progress UI, spaced repetition, mistakes, study action buttons, Quick Look, notifications, launch at login | 3–4 weeks |
| **3, coding mode + video** | `.claude/` skills, `.mcp.json`, "Open in…", WhisperKit + slide detection | 4 weeks |
| **4, cloud + extras** | GitHub backup, Anki and PDF export, App Intents, OpenAI desktop plugin listing, remote MCP for ChatGPT on web/phone | 4–6 weeks |

### Status (2026-12-16)

Phase 0 was folded into Phase 1: the prototype was built directly in Swift with native converters.

**Done (first slice of Phases 1–2):**
- Swift package: `BindrCore` (layout, courses/sections, preferences → `AGENTS.md`, event log, Leitner progress, mistakes, FTS5 search, connections), `BindrConvert` (PDF, DOCX/DOC/RTF/ODT/HTML, PPTX, images with Vision OCR, text), `bindr-mcp` (all §6 tools, prompts, resources, heartbeat), and the `Bindr` menu bar app.
- App: status item with drop target, progress ring, done/attention states, right-click menu, ⌥⌘B hotkey; popover with home, course, add-to, settings ("How I learn", connections, launch at login), connect and onboarding screens; Study buttons copy a prompt and open the AI app; background job queue persisted in `jobs.json`; notifications.
- Connect: Claude via `claude_desktop_config.json` (with backup), ChatGPT/Codex via `~/.codex/config.toml`, Claude Code via the library's `.mcp.json`.
- `scripts/build-app.sh` assembles an ad-hoc-signed `build/Bindr.app`; `swift test` covers core logic and conversion.
- Version history (2026-12-17): `History` writes snapshot commits into `~/Library/Application Support/Bindr/git/<library-id>` (loose objects only, `gc.auto = 0`, plus a Git index so `git status` is clean); the library gets a `.git` file pointing there, unless the student already keeps their own `.git` folder. Snapshots after imports and edits, when the popover opens, and every 5 minutes (catches AI and Finder changes). "Version History…" on a note lists versions with a preview and restores one, saving the current version first. Debug builds can render every screen to PNG (`BINDR_SNAPSHOTS=<folder>`).
- Mac conventions (2026-12-17): settings moved to a standard Settings window (⌘,, toolbar tabs General / Learning / Connections); a hidden main menu so ⌘W, ⌘Q and Edit shortcuts work; in a course, the highlight follows the pointer and ↑↓, Return (open), Space (Quick Look), ⌫ (remove) work; ⌘Z undoes removing a note or restoring a version; right-click menus match the ⋯ menus; "Ready to study" notifications have a Study Now button.
- UI refresh (2026-12-17): course icons are SF Symbols on color tiles (`icon:` in `course.md`, emoji kept for Markdown); the course screen shows mastered / to review / days to exam, a Due today list and the last session; version history is a timeline with who, lines changed, Preview / Changes and Quick Look; on macOS 26 cards, action buttons and the toast use Liquid Glass (bordered and plain fills on 14–15). Settings › General › Liquid Glass (macOS 26 only, on by default) switches to a solid, classic look.
- Simpler flow (2026-12-17): one Study button (Bindr picks mistakes, then due topics, then new material; quiz, flashcards, weak spots, exam plan and explain are on right-click and remain MCP prompts). Its prompt is short enough to type ("Let's study CS 101") and the server's instructions define a session. Adding files asks only for the course; the section is this week's or a new "Week N" (Change… to pick). Home is a Today card plus the course list, search behind ⌘F; the footer appears only while converting or until an AI is connected. The course screen is one summary line, the review list and Study; section buttons appear on hover and New Section is in the ⋯ menu. Learning settings show teaching style and Hints, not answers, with the rest under Advanced. Onboarding is two steps: name a course, connect your AI.
- Real-file test (2026-12-17): six of the student's own lectures and a Word file converted in ~8 s; a Claude session over `bindr-mcp` started from "Let's study CPEN 212", quizzed from the slides, recorded a mistake and a summary. Fixes from it: readable titles from file names, Wingdings arrows and check marks (→, ✓), and topics: a few per note (6, up to 10 for long decks, 8 for documents) chosen by how much prose is under them, with related headings merged and code, questions, times, names, course codes and course housekeeping skipped.
- Release prep (2026-12-17): app icon drawn in code (`scripts/make-icon.swift`, built into `AppIcon.icns` by `build-app.sh`; no image files in the repo). "Restart Claude/ChatGPT" asks first when the app is open. FSEvents watches the library instead of the 5-minute timer: the popover reloads a second after the AI or another app changes something, and a version is saved after 30 quiet seconds. Measured on the release build: 5.1 MB app, ~65 MB memory and no CPU at idle (over 60 s). First run on an empty library works. Untested: real `.pptx` files and macOS 14–15 (the code compiles against macOS 14, so no newer API is used unguarded).

**Not yet:** restoring deleted files, `.mcpb` extension, auto-converting files dropped into the library in Finder, XLSX, Finder Quick Action / Share menu, App Intents, moving the library location, `.claude/skills`, "Open in…", audio/video, GitHub backup, exports, Sparkle, notarized DMG.

---

## 11. Open questions to check early

1. **Bundling Python:** no longer needed by default (native converters). Only revisit if item 7 shows a gap.
2. **`.mcpb` with a native binary:** confirm the desktop-extension format supports a binary server bundled with the app, or use the config-file fallback.
3. **ChatGPT local MCP:** confirm a server added through `~/.codex/config.toml` is available in regular ChatGPT chats, not only Codex. Apply for the desktop-only plugin program.
4. **Opening a folder in Claude's Code tab:** check whether a link exists. If not, keep the guided steps.
5. **Codex skills location:** check where Codex currently loads project skills from.
6. **iCloud:** test the `.git` file pointing outside Documents, and reading evicted files, on a Mac with "Optimize Mac Storage" turned on.
7. **Native conversion quality** on real course PDFs, especially tables, multi-column layouts and slide decks exported to PDF.
8. **Name:** check the "Bindr" trademark, domain, App Store name and social handles before committing.
