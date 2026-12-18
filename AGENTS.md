# AGENTS.md

Guidance for AI coding agents working in this repository.

## Project

Bindr is a macOS menu bar app that turns course material (PDFs, slides, docs, images, lectures) into a Markdown library that a student's own AI (Claude or ChatGPT) can tutor them from through a local MCP server.

Read `PLAN.md` before starting work. It is the source of truth for features, design, tech stack, folder layout and roadmap. If a change contradicts the plan, update `PLAN.md` in the same change.

## Principles

- Menu bar only: no Dock icon, no main window. UI lives in the popover.
- Apple-native look and feel: SwiftUI, SF Symbols, system materials and controls.
- Beginner-first: never expose Git, Markdown, terminals or API keys in the UI.
- Local first: no AI API keys and no network calls in the conversion pipeline.
- Files are the source of truth: the app and `bindr-mcp` share the same library folder.

## Stack

- Swift 6, SwiftUI, AppKit (`NSStatusItem` + `NSPopover`), macOS 14+.
- Shared Swift package `BindrCore`, used by the app and the `bindr-mcp` helper.
- Conversion: native only (PDFKit, AppKit text importers, PPTX XML, Vision OCR; WhisperKit later). No third-party dependencies.
- Targets: `BindrCore` (no UI), `BindrConvert` (app only), `bindr-mcp`, `Bindr`. Build with `swift build`, test with `swift test`, bundle with `scripts/build-app.sh`.

## Git

- Never commit or push on the user's behalf. Prepare and stage changes, suggest a commit message, and let the user commit.
- Commit messages are short: one line, imperative, under about 50 characters (e.g. `Add PDF converter`).
- Never add a Claude co-author, `Co-Authored-By` trailer, or any AI attribution to commits or pull requests.
- Never commit secrets, tokens, user course material, or large binaries (models, videos, PDFs).
