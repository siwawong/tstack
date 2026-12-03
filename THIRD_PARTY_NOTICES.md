# Third-Party Notices

This project (`t-stack`) is licensed under the MIT License (see [`LICENSE`](./LICENSE)).
Portions of the hook wrapper and shell helper utilities in this repository are adapted from third-party open-source software as listed below.

---

## Superpowers (`obra/superpowers`)

- **Repository:** https://github.com/obra/superpowers
- **License:** MIT License
- **Affected files in `t-stack`:**
  - `hooks/run-hook.cmd` — Cross-platform Windows batch / POSIX shell polyglot wrapper (`: << 'CMDBLOCK'`, Git Bash discovery with WSL/WindowsApps exclusions, and POSIX shell fallback) adapted from `hooks/run-hook.cmd`.
  - `hooks/post-compact` and `hooks/agy-session-resume` — `emit_json` (SIGPIPE-safe `printf`) and `escape_json` (bash parameter substitution) helpers adapted from `hooks/session-start`.

```text
MIT License

Copyright (c) 2025 Jesse Vincent

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

## Conceptual Inspirations & Integrated External Tools

`t-stack` is an independent project. Its workflow disciplines were inspired by the following open-source projects (no source files were copied verbatim from EGM or p-stack):

- **Elephant-Goldfish Model (EGM)** — https://github.com/google/elephant-goldfish-model (Apache License 2.0, Copyright 2026 Google LLC)
- **Superpowers** — https://github.com/obra/superpowers (MIT License, Copyright (c) 2025 Jesse Vincent)
- **p-stack (`pstack`)** — https://github.com/cursor/plugins/tree/main/pstack (MIT License, Copyright (c) 2026 Lauren Tan)

Optional external CLI/MCP tools invoked by `t-stack` scripts (installed separately by the user under their respective licenses):

- **Graphify**, **Headroom**, **Worktrunk (`wt`)**, **GitHub CLI (`gh`)**, **GitLab CLI (`glab`)**, **Azure CLI (`az`)**, and **Bitbucket CLI (`bkt`)**.
