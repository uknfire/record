# record

A tiny macOS audio recorder with a simple CLI and a background hotkey daemon.

## Features
- One-shot recording with a lightweight overlay
- Daemon mode with a hotkey trigger (currently `rightOption`)
- Headless mode for CLI-only recording
- Optional post-recording hook via `--exec` (use `{}` as the file path placeholder)
- WAV output (16-bit PCM, 24kHz, mono)

## Requirements
- macOS 13+
- Swift 6.2+
- Microphone permission (System Settings → Privacy & Security → Microphone)

## Install
```bash
swift build -c release
```
The executable will be at `./.build/release/record`.

## Usage
```bash
record [daemon] [--headless] [--stdout] [--exec <cmd>] [--hotkey <type>] [<output-path>]
```

### Examples
One-shot recording (press Enter to stop):
```bash
record
```

Save to a specific file:
```bash
record ~/Desktop/clip.wav
```

Run a command after recording:
```bash
record --exec "open {}"
```

Headless CLI recording:
```bash
record --headless
```

Stream raw PCM to stdout (auto-enables headless):
```bash
record --stdout > audio.pcm
```

Daemon mode with hotkey:
```bash
record daemon
```

## Notes
- `--stdout` cannot be used with an output path.
- Daemon mode does not accept `--headless`, `--stdout`, or output paths.
- If you see permission errors, re-enable microphone access for your terminal app.
- In CLI modes, the hotkey also stops the current recording.
- Press Esc to cancel a recording (CLI and daemon modes).
- When `--stdout` is used with `--exec`, audio is piped to the exec process via stdin.
