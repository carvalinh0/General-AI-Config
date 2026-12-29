# Recommended tools (optional)

Both are by [Fabio Akita](https://github.com/akitaonrails). The template neither installs nor requires them: without them, decisions and lessons live in `AGENTS.md`, `docs/` and `git log`. They are installed per machine, not per repository.

## [ai-memory](https://github.com/akitaonrails/ai-memory): memory across sessions and agents

Linux, macOS and WSL2 (native Windows is experimental). MIT license.

```bash
curl -fsSL https://github.com/akitaonrails/ai-memory/releases/latest/download/install.sh | sh
ai-memory setup    # shows the plan and asks first
```

- A `.ai-memory.toml` at the root is optional. If you create one, commit it; the template ships none because the names are per project.
- The memory is local: a lesson the team needs goes in `AGENTS.md`.

## [ai-jail](https://github.com/akitaonrails/ai-jail): sandbox for the agent

Linux and macOS; on Windows, inside WSL2. GPL-3.0 license. Linux needs `bubblewrap`.

```bash
sudo apt install bubblewrap        # Debian/Ubuntu
cargo install --locked ai-jail     # or the .deb from the release
ai-jail claude                     # the first run reviews the access
```

- The network is off by default. Open it with `--network`, or only some hosts with `--allow-host`.
- Per-project policy lives in `~/.config/ai-jail/`, outside the repository: there is nothing to commit.
- It is not a barrier against hostile code. By default the agent can read and write `~/.claude`, and `--github` and `--docker` grant broad access.
- Inside the jail, `review.sh` may have no network or Docker. The check then fails: run it outside or open the access, without weakening the check.
- To reach ai-memory from a jail with a filtered network there is `--forward-port <server port>` (combination not tested).

## Recommended skills (optional)

These are third-party agent skills that pair well with `dotgate`. `install.sh` intentionally does not install or bundle them: they are personal or domain-specific workflow skills, better installed **per machine** (globally) rather than committed into every repository.

- **[grill-me](https://github.com/mattpocock/skills)** (planning): interviews you through edge cases, scope and failure modes before writing code.
- **[ponytail](https://github.com/DietrichGebert/ponytail)** (anti-bloat): pushes the agent to reuse existing code, standard libraries and minimal implementations instead of over-engineering.
- **[impeccable](https://github.com/pbakaus/impeccable)** (frontend/UI only): design vocabulary and anti-slop review commands for apps with a UI (skip for pure backend, CLI or library repos).

If you decide to commit any third-party skill under `.agents/skills/`, audit it first — `test-guard.sh` treats skill files as sensitive agent instructions and will ask for explicit approval (`ALLOW_TEST_CHANGES=1`).
