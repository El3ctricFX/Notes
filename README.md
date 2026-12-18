# Notes (Tauri app)

Your single-file HTML app, wrapped as a desktop app with Tauri v2.

## Prerequisites
- Rust (https://rustup.rs)
- Node.js
- Platform deps for Tauri: https://v2.tauri.app/start/prerequisites/

## Run / build
```bash
npm install
npm run dev      # launch in dev mode
npm run build    # produce installers in src-tauri/target/release/bundle/
```

## Layout
- `src/index.html` – your app (unchanged apart from the native-dialog changes below)
- `src/fonts/` – Inter + JetBrains Mono bundled locally (works offline)
- `src-tauri/` – Rust shell, config, permissions, icons

## What changed from the HTML file
- Google Fonts link replaced with bundled local fonts.
- "Download" in the console now opens a native Save As dialog and writes the file (browser-style download links don't work in a webview).
- `alert()` / `confirm()` replaced with native dialogs (still fall back to the browser versions if you open the HTML in a browser).
- Data is still stored in `localStorage` (kept per app identifier `com.notes.app`).
