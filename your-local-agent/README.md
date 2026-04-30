<div align="center">

```
██╗   ██╗ ██████╗ ██╗   ██╗██████╗
╚██╗ ██╔╝██╔═══██╗██║   ██║██╔══██╗
 ╚████╔╝ ██║   ██║██║   ██║██████╔╝
  ╚██╔╝  ██║   ██║██║   ██║██╔══██╗
   ██║   ╚██████╔╝╚██████╔╝██║  ██║
   ╚═╝    ╚═════╝  ╚═════╝ ╚═╝  ╚═╝
    L O C A L   A G E N T
```

**An AI that lives on your machine. Not in someone's data center.**

*No cloud. No API keys. No monthly bill. No one watching.*

[![macOS](https://img.shields.io/badge/macOS-12%2B-black?style=flat-square&logo=apple)](https://www.apple.com/macos/)
[![Apple Silicon](https://img.shields.io/badge/Apple_Silicon-M1_→_M4-black?style=flat-square)](https://www.apple.com/mac/)
[![License](https://img.shields.io/badge/license-MIT-black?style=flat-square)](LICENSE)
[![Free](https://img.shields.io/badge/cost-₹0_forever-black?style=flat-square)]()

</div>

---

## The pitch

Every AI assistant you've used lives somewhere else. Your prompts travel over the internet, get logged, filtered, and processed on hardware you'll never see. That's fine for most things.

But when you're writing exploit scripts. Analysing malware samples. Asking the same dumb question for the fifteenth time. Working a CTF at 2am. Reverse engineering something you probably shouldn't be touching.

You want it local.

**your-local-agent** puts a full AI assistant — model, inference engine, coding agent — entirely on your Mac. One command to set up. One command to start. Nothing leaves your machine. Ever.

---

## One command

```bash
curl -fsSL https://raw.githubusercontent.com/you/your-local-agent/main/setup.sh | bash
```

Grabs everything. Detects your system. Picks the right model. Wires it all up. Done.

---

## What just happened

```
Your Mac
│
├── llama-server          ← runs the AI model on your M-series GPU
│     └── Qwen3 (4B–32B)  ← automatically picked for your RAM
│
└── Aider                 ← talks to the model, reads your files,
      └── your terminal     answers your questions
```

No Docker. No Python environment hell. No API key in a `.env` file you'll accidentally push to GitHub. Just a model running on metal that you own.

---

## Starting it

```bash
local-ai-start
```

That's it. The server fires up, Pi loads, and you're talking to your local AI inside whatever project folder you're in.

```bash
local-ai-stop      # shut it down
local-ai-status    # is it running?
local-ai-info      # which model, which port
local-ai-update    # pull latest + check for better models
```

---

## Which model do you get?

The setup reads your RAM and picks automatically. No config files. No manual downloads.

| RAM | Model | Size | Speed |
|-----|-------|------|-------|
| 8 GB | Qwen3 4B | 3.2 GB | ~35 tok/s |
| 16 GB | Qwen3 8B | 5.2 GB | ~25 tok/s |
| 24 GB | Qwen3 14B | 9.0 GB | ~20 tok/s |
| 32 GB+ | Qwen3 32B | 19.5 GB | ~12 tok/s |

You can override if you know what you're doing. It'll warn you, then let you do it anyway.

---

## What it's good at

**Coding**
- Reads your actual project files — not just what you paste
- Writes, explains, fixes, and refactors
- No context window anxiety. No per-message cost

**Security research**
- No content filters on exploit scripts, shellcode, payload analysis
- Nothing logged anywhere — your CTF notes stay yours
- Perfect for TryHackMe, HackTheBox, offline lab environments
- Ask it to decode Burp output, explain Nmap scans, write custom fuzzers

**Learning**
- Ask the same question ten different ways at zero cost
- "Explain this Metasploit module. Now simpler. Now with an example."
- No judgment. No throttling. No "I can't help with that."

---

## Why this isn't ChatGPT

| | Cloud AI | your-local-agent |
|---|---|---|
| Your prompts stored | ✓ | ✗ |
| Content filtered | ✓ | ✗ |
| Works offline | ✗ | ✓ |
| Monthly cost | ✓ | ✗ |
| Reads your local files | ✗ | ✓ |
| Someone else's hardware | ✓ | ✗ |

---

## What the setup actually does

Five steps. Fully automated. Safe to re-run.

```
Step 1  →  detect.sh     reads your RAM, chip, disk, shell, existing installs
Step 2  →  install.sh    Homebrew + Llama.cpp + Node.js + Pi (skips what exists)
Step 3  →  download.sh   picks model, checks disk, downloads with resume support
Step 4  →  configure.sh  wires Pi to local server, writes your aliases
Step 5  →  verify.sh     starts server, sends test prompt, confirms it all works
```

Every step is logged to `~/.local-ai/setup.log`. If something breaks, that file tells you exactly where.

---

## Files it creates

```
~/models/
  └── Qwen3-*.gguf           the model (3–20GB depending on your RAM)

~/.local-ai/
  ├── setup.log              full timestamped log of every setup step
  ├── server.log             llama-server runtime output
  └── state.json             what's installed (used by local-ai-update)

~/.aider/
  └── config.json            Pi pointed at localhost:8080
```

---

## Security

The setup script was audited for:

- ✅ Command injection via user input — sanitised to `[a-zA-Z0-9-]` only
- ✅ Unsafe `rm` — path-guarded to `~/models/*` only, never outside
- ✅ `eval` of Homebrew path — validated against two known trusted paths
- ✅ Temp file race conditions — `chmod 600` immediately on creation
- ✅ Downloaded script permissions — `750` for scripts, `640` for config
- ✅ `set -euo pipefail` — in every script, fails fast and loud
- ✅ No hardcoded secrets — anywhere
- ⚠️ `curl | bash` — inherent to one-liner installers (Homebrew does this too). Mitigated: HTTPS only, GitHub raw source.

---

## Updating

```bash
local-ai-update
```

Pulls latest scripts. Updates Llama.cpp and Pi. Checks if a better model exists for your RAM. If one does, asks before downloading. Deletes the old one after to free space.

---

## Roadmap

- [ ] Linux + NVIDIA CUDA support
- [ ] Intel Mac support
- [ ] Fish shell alias setup
- [ ] Open WebUI browser interface (chat UI on `localhost:3000`)
- [ ] Aider as an alternative agent
- [ ] Community benchmark table (model × chip × speed)

---

## Repo structure

```
your-local-agent/
├── setup.sh          entrypoint — run this once
├── update.sh         updater — run via local-ai-update
├── models.json       model registry — add new models here
└── lib/
    ├── detect.sh     system detection
    ├── install.sh    dependency installation
    ├── download.sh   model selection + download
    ├── configure.sh  Aider config + shell aliases
    └── verify.sh     post-setup verification
```

---

## Contributing

The most useful PRs:

- New models in `models.json` — just add an entry with the right fields
- Bug fixes for specific macOS versions or RAM configs
- Roadmap items — Linux, Intel, Fish shell

Test on your machine before submitting.

---

## Requirements

- macOS 12 (Monterey) or later
- Apple Silicon (M1, M2, M3, M4)
- 8 GB RAM minimum
- 8 GB free disk space minimum
- Internet for initial setup only

---

<div align="center">

MIT License · Built for people who want their tools on their own hardware.

*Your prompts. Your model. Your machine.*

</div>
