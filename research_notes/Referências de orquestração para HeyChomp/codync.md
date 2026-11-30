# Codync (codync.dev): functional reference for Ada's Codex-to-Claude fallback in HeyChomp

Researched 2026-11-18. All sources are fetched pages from the official site, the GitHub README and Product Hunt. Where the site and its docs disagree with third-party summaries, the official docs take precedence. One search-engine summary wrongly said "Codync doesn't do fallback". The official `/docs/agent-fallbacks` page documents the feature in detail.

## 1. What is Codync? Platforms, pricing, open source

### Takeaway
Codync is a free, open-source (Apache 2.0) app. A Rust host process (`codync-host`) runs your local coding agents (Claude Code, Codex, Cursor, Gemini CLI and about 40 more, over ACP) as persistent named "bots". You message the bots from a phone, a desktop app or a terminal UI. It is a multi-agent orchestrator with remote control, not a pure context-sync tool.

### Cited Findings
- It describes itself as "The open-source Grok Bot alternative, 100% free". It turns the coding agents on your computer into bots you message from iPhone, desktop or terminal. — [codync.dev](https://www.codync.dev); [docs](https://www.codync.dev/docs)
- Hosts run on Mac, Windows x64 and Linux (x86_64 and arm64 AppImage), plus headless Linux over SSH. Phone apps exist for iPhone (App Store id6760984418) and Android (Google Play). There is also a terminal UI. — [codync.dev](https://www.codync.dev)
- Pricing is "$0 for Codync, with every feature included". You pay only your agent providers (your Claude or ChatGPT plan). Codync Cloud (beta) runs on your own Boat (EU) or InstaBox (US) account, which bills you directly. — [codync.dev](https://www.codync.dev)
- License: the code is Apache 2.0, and versions "up to 2.11.0 were MIT". The name, logo and Codync Cloud relay are excluded (see TRADEMARK.md). — [GitHub README](https://github.com/leepokai/Codync)
  - Conflict: the Product Hunt page still says "MIT-licensed". This is probably stale, since it predates the license change. — [Product Hunt](https://www.producthunt.com/products/codync?launch=codync-2)
- Stack: `codync-host` is "one small, fast Rust binary" that drives agents, keeps transcripts and serves clients. The other components are SwiftUI (iPhone), Electron/React/TypeScript (desktop), Next.js (website) and Cloudflare Workers/Node (relays). — [GitHub README](https://github.com/leepokai/Codync)
- Repo activity when fetched: about 2.3k stars, 232 forks, 2,116 commits on main, 78 open issues and 42 open PRs. The README did not show a current release number. — [GitHub](https://github.com/leepokai/Codync)
- Product Hunt lists two launches, on 2026-03-31 and 2026-10-02. The tagline is "The open-source alternative to Grok Bot, Muse and Dots". The page shows 134 followers and no reviews. — [Product Hunt](https://www.producthunt.com/products/codync?launch=codync-2)
- Feature list: named bots with instructions and projects; group chats where bots take turns; bot-to-bot requests; approval cards (allow once, always allow, deny); per-bot memory; routines on a schedule or webhook; a remote screen; voice calls; notifications; iPhone widgets and Live Activities. — [codync.dev](https://www.codync.dev)

### Inferences
- Codync's model ("bot = persona + one primary agent + up to three fallbacks + memory + folder") lines up closely with HeyChomp's model (Ada = code agent backed by Codex, with Claude as a fallback). It is the closest open-source reference found for this exact behavior.
- Codync is Apache 2.0, so its design, and possibly its code, can be studied and reused with attribution. The trademark and the relay are excluded.

### Gaps
- I found no Hacker News or X launch thread.
- I could not confirm the current version number or release date from the README.

## 2. How does it hand off context between agents (Codex, Claude Code, Cursor, Gemini CLI)?

### Takeaway
There is no peer-to-peer sync between tools. Codync owns the chat (the permanent record) and runs each agent as an ACP session underneath it. When the agent changes, Codync builds a capped recap and injects it into the next agent. Each agent keeps its own native session, which is resumed when the bot returns to that agent.

### Cited Findings
- Agents connect through the Agent Client Protocol (ACP): "Any ACP agent can run", including the official ACP registry and custom commands (e.g. `my-agent --acp`). — [docs/agents](https://www.codync.dev/docs/agents)
- Claude Code, Codex and Pi run through ACP adapters fetched with `npx`, so Node.js is required. Codync can install its own Node copy at `~/.codync/node`. — [GitHub README](https://github.com/leepokai/Codync); [docs/agents](https://www.codync.dev/docs/agents)
- Codync uses the logins already on the machine (e.g. Claude Code with your Claude plan): "Codync never calls a provider's API with your login." — [docs/agents](https://www.codync.dev/docs/agents); [README](https://github.com/leepokai/Codync)
- The chat and the agent session are separate. The chat is the permanent record. The session is "what the model currently remembers of the conversation". Changing agent, model or folder starts a new agent session, but the chat history stays. — [docs/bots](https://www.codync.dev/docs/bots)
- "Each agent keeps its own session, so returning to an agent resumes that session." — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- Moving a bot to another account of the same agent keeps the conversation for Claude Code, Codex, Pi, Antigravity and Gemini CLI. OpenCode and Devin start a new one. — [docs/agents](https://www.codync.dev/docs/agents)
- Over 30 agents are known by name, including Claude Code, Codex, Cursor, Gemini CLI, GitHub Copilot, OpenCode, Qwen Code, goose, Amp, Cline, Kiro CLI, Devin, Junie and DeepSeek Harness. About 40 registry agents are downloaded on first use to `~/.codync/agents`. — [docs/agents](https://www.codync.dev/docs/agents)

### Inferences
- The architecture is a hub that owns the conversation, with agents as replaceable workers. That is the right pattern for HeyChomp. Ada's chat would belong to HeyChomp, not to the Codex CLI session, so a handoff never depends on exporting Codex's internal state.

### Gaps
- The docs do not explain how a manual agent switch (outside fallback) passes context. The agents page says only that switching "starts it on that agent's default model".
- I found no feature for importing existing Claude Code or Codex sessions.

## 3. What exactly is transferred: conversation, files, diffs, plans?

### Takeaway
The handoff passes a lossy recap, not a full transcript or file contents. It contains the latest summary, recent messages, any open plan, and a list of files changed, commands run and dev servers still running. It is capped at about a tenth of the context window, roughly 20k tokens at most. Memory, folder, approvals, connectors, skills and computer use carry over in full.

### Cited Findings
- Fallback carries over the bot's folder, approvals, connectors, skills, computer use and memory ("given in full to every agent"), plus Fast mode where supported. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- An agent entering the chat for the first time gets a recap of the latest summary, recent messages and any open plan, plus a list of files changed, commands run and dev servers still running by earlier agents. Once that agent has worked in the bot, earlier user messages are included too. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- A returning agent gets a catch-up of what was said since it last answered, plus the activity list for that period. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- After failures within the same turn, the next agent is told which agent stopped and why, what each agent did (tool calls, messages, last note), and to verify completed steps before redoing them. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- The recap is capped at a tenth of the context window (about 20,000 tokens maximum). It lists file paths and command lines, not contents, so agents must re-read a file before editing it. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- "New session" clears all agent sessions, and no agent is told what was previously said. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- The chat shows a switch line when an agent takes over. It expands to show "what the new agent was told". — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- Permission mode: if a fallback lacks the bot's mode (e.g. Plan), it uses its closest "no-less-careful" mode and the chat says so. If no such mode exists, the next fallback takes the turn. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- A related mechanism, "Fresh conversations" (compaction for Claude Code and Codex bots), carries the latest summary, the user's last four messages verbatim, the bot's last reply and its open plan. The user can edit the handoff before the next message, and the bot can still search the earlier chat. — [docs/conversations](https://www.codync.dev/docs/conversations)
- Diffs and versions: in a bot's own folder with Git, "Codync saves a version before and after each turn", so the bot can show or undo changes. Parallel threads in Git project folders get a worktree on a `codync/` branch. Codync "never merges, rebases or deletes a branch that has work on it". — [docs/bots](https://www.codync.dev/docs/bots); [docs/conversations](https://www.codync.dev/docs/conversations)

### Inferences
- For Ada, the recap structure is a concrete, testable spec: summary, recent turns, open plan, files touched, commands run, live processes, and failure notes if the switch happened mid-turn. Combine it with a token cap and an explicit "re-read before editing" instruction.
- Diffs are not passed in the recap. The receiving agent sees the real working tree, because it uses the same folder. Git snapshots per turn make undo possible.

### Gaps
- The docs do not say how the "latest summary" is produced, which model writes it, or when.

## 4. Does it detect usage limits and switch tools automatically?

### Takeaway
Yes. Detection works per agent from error signals, after the agent's own retries. Each bot has an ordered list of up to three fallback agents, which the user configures (none by default). A failed agent "rests" for a time that depends on the cause, and the bot returns to its primary agent at the start of the next turn after the reset. Detection is incomplete for Codex: only usage limits are detected.

### Cited Findings
- If the agent can't answer, "the next one in its list takes the same turn". It keeps the same chat, memory, folder and tools, and returns to the original agent after a reset. — [codync.dev](https://www.codync.dev); [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- "A bot has no fallbacks until you add them." There are up to three fallbacks, and "Each agent is tried at most once per turn". — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- Fallbacks are other agents, not other models of the same agent. Model-level fallback belongs to the agent's own settings (e.g. Claude Code's `fallbackModel`). — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- Codync switches only when the agent returns an error saying it can't answer, after the agent's own retries. Triggers are usage limit, out of credits, rate limit, overload, sign-in expiry and failure to start. Non-triggers are user stop, refusals, output or step limits, a routine's time limit and context compaction. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- Codex: "only usage limits are detected", because Codex reports rate limits and overloads as ordinary reply text. Pi: only HTTP 5xx and 429 trigger a switch. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- Rest periods, during which the agent is skipped by all bots on the computer, depend on the cause:
  - Usage limit: until the reported reset, or one hour if none is given.
  - Out of credits: 6 hours.
  - Rate limit or overload: 1, 5, 25, then 60 minutes.
  - Signed out: until sign-in, with a recheck after an hour.
  - Failed to start: 5 minutes.
  - Missing model or mode: until the bot's settings change.

  A rest ends early when any turn on that agent finishes normally, and rests are tracked per login profile. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- Return: each turn starts on the first non-resting agent, so the bot never switches back mid-turn. "Switch back" in the Agent card ends the rest immediately. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- UX: the chat shows a switch line, a "back on" line, a sign-in card, a failure notice when all agents fail, and an "Add a fallback" prompt when a bot without fallbacks stops on limits. The Agent card shows which fallback is in use and when the primary agent resets. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- Configuration: in the bot's Agent card, press "+" next to Fallbacks and choose agent and model. The same agent can appear more than once with different login profiles. With "Let the bot change its fallbacks" (on by default), the bot can edit its own fallback list. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- Proactive usage readings: "Usage limits are read on your computer, without a model call." The host refreshes usage every 5 minutes (GitHub Copilot every 30) and shows bars such as "62% used". Codex needs its CLI installed and signed in for readings. — [README](https://github.com/leepokai/Codync); [docs/agents](https://www.codync.dev/docs/agents)
- Memory "dreaming" pauses while plan usage is above 75%. — [docs/memory](https://www.codync.dev/docs/memory)

### Inferences
- Switching is reactive, triggered by an error, not proactive at a usage threshold. The usage readings feed the UI and the dreaming throttle, not the fallback switch. HeyChomp could do better by also switching preemptively near the limit, since it already reads Codex usage in `CodexUsage.swift`. This is a hypothesis to check against the code.
- The Codex caveat matters directly for Ada: only Codex's usage-limit error is reliably detectable. Rate limits and overloads arrive as plain text and would not trigger a switch.

### Gaps
- The docs do not give the exact error strings or codes parsed for Codex and Claude Code. The Rust source under `host/` would show them; I did not inspect it.

## 5. How does it store context: local files, cloud, MCP?

### Takeaway
Storage is local-first. Data lives in `~/.codync` (transcripts in SQLite), memory is plain Markdown files, and the optional Cloud is your own VM. MCP is used for bot-to-bot "team" tools, not for storing context.

### Cited Findings
- Data lives in `~/.codync` (override with `CODYNC_HOME`). Transcripts are kept in SQLite. — [README](https://github.com/leepokai/Codync)
- Bots, transcripts and memory stay on your computer. Phone-to-computer messages are end-to-end encrypted, and the relay forwards only ciphertext. Codync says it holds no copy of your files or conversations. — [codync.dev](https://www.codync.dev)
- Memory is plain Markdown. Each layer has a MEMORY.md (one fact per line, size-capped) plus topic notes (e.g. `health/allergies.md`). Shared memory ("About you") is in `~/.codync/shared-memory/`, and per-bot memory is in `~/.codync/bots/<bot id>/bot-memory/`. — [docs/memory](https://www.codync.dev/docs/memory)
- At the start of each session the agent gets the full MEMORY.md and the list of notes. Memory is reapplied after compaction, and mid-session changes arrive with the next message. — [docs/memory](https://www.codync.dev/docs/memory)
- Codync turns off Claude Code's auto memory by default. Gemini CLI and Hermes keep a global memory that Codync can't disable per bot. — [docs/memory](https://www.codync.dev/docs/memory)
- "Dreaming" updates memory between chats, but only from the user's own words. It makes at most 10 changes per run and never edits lines the user wrote. Earlier versions are kept for 30 days. — [docs/memory](https://www.codync.dev/docs/memory)
- `codync-mem` is a standalone Rust crate (version 0.x) holding the memory layer. It tracks the provenance of each fact and keeps versioning in SQLite. Token caps are 150 per line, 400 for user-written memory and 1,200 per bot. It checks for hidden characters, planted instructions, secrets and ID or card numbers. It "starts no processes, opens no network connections, calls no models". — [codync.dev/codync-mem](https://www.codync.dev/codync-mem)
- MCP: a built-in `team` MCP server lets a bot discover and message other bots. A built-in `computer` tool provides screen use. — [README](https://github.com/leepokai/Codync)
- Codync Cloud (beta) runs a cloud computer on the user's Boat or InstaBox account. It sleeps when idle and wakes on message. — [codync.dev](https://www.codync.dev)

### Inferences
- The memory design is the reusable part for HeyChomp: Markdown files, injected in full into whichever agent is active, and agent-native memory disabled. Context then belongs to the orchestrator and survives agent switches.

### Gaps
- I did not verify the SQLite schema for transcripts or whether transcripts are exportable. The conversations doc does not describe a whole-chat export.

## 6. Integrations, CLI and commands, limitations

### Takeaway
Codync has a single host CLI (`codync-host`) with service install, TUI, scripted `send` and pairing. Its integrations are ACP agents, Tailscale or a relay for remote access, Boat and InstaBox for the cloud, and webhooks for routines. Its main limitations are a lossy handoff, incomplete error detection for Codex and Pi, at most three fallbacks, and workspaces that are not sandboxes.

### Cited Findings
- Install commands:
  - `brew install --cask leepokai/codync/codync`
  - `curl -fsSL https://raw.githubusercontent.com/leepokai/Codync/main/packaging/install.sh | sh`
  - `codync-host install` and `codync-host pair`

  — [codync.dev](https://www.codync.dev)
- `codync-host` subcommands:
  - `install` and `uninstall` (launchd, systemd `--user` or the Windows Run key)
  - `tui`
  - `send` (with `--wait`; exit codes are 0 ok, 1 failed, 2 bad arguments, 3 host unavailable, 4 timeout)
  - `import`, `pair`, `status`, `serve`, `statusline`, `reset-token`, `cloud`, `network`, `devices`, `access`

  Flags are `--port` (default 19222) and `--timeout` (default 1800 active seconds). — [README](https://github.com/leepokai/Codync)
- TUI fallback keys: `e` opens the editor, then the Fallbacks field. Arrow keys select; space adds or changes model; `a` changes agent; `c` changes login profile; `[` and `]` reorder; `x` removes. Press `U` to see usage limits. — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks); [docs/agents](https://www.codync.dev/docs/agents)
- Connectivity: same Wi-Fi or Tailscale gives a direct connection; otherwise an encrypted relay is used, which needs a free Apple, Google or GitHub account. Pairing uses a QR code or a 6-digit code. — [codync.dev](https://www.codync.dev)
- Threads: 1 to 6 parallel threads per bot (default 3), resumed after a host restart. Group chats run up to 3 rounds and can't be waited on with `send --wait`. — [docs/conversations](https://www.codync.dev/docs/conversations); [README](https://github.com/leepokai/Codync)
- Limitations:
  - Fallbacks that use API keys cost money.
  - At most three fallbacks.
  - Codex detection covers usage limits only; Pi detection covers HTTP 5xx and 429 only.
  - The recap omits file contents.
  - Messages older than 24 hours aren't resent after a sign-in wait.

  — [docs/agent-fallbacks](https://www.codync.dev/docs/agent-fallbacks)
- "A workspace isn't a sandbox." Several bots sharing a project folder can interfere, because Codync doesn't create worktrees per bot. Longer chats cost more usage per turn. — [docs/bots](https://www.codync.dev/docs/bots)
- Windows has no remote screen, no on-device speech and no Claude Code status line hook, and its installer is unsigned. Cloud and cross-computer bot messaging are in beta. Phones need iOS 26+ or Android 10+. — [README](https://github.com/leepokai/Codync); [codync.dev](https://www.codync.dev)
- The bots doc does not mention AGENTS.md or CLAUDE.md. Rules come from the bot's "standing instructions", and Codync "does not add rules or plugins of its own". — [docs/bots](https://www.codync.dev/docs/bots)
- Comparable conventions and tools (brief context):
  - AGENTS.md is an open Markdown format for agent instructions, supported by Codex, Cursor, Gemini CLI, Copilot's coding agent, Devin, goose and others. Its page does not list Claude Code. — [agents.md](https://agents.md)
  - Other tools advertise automatic Claude/Codex fallback: LegCLI, Hydra ("automatic fallback and context transfer") and omc-codex. — [emergent.sh](https://emergent.sh/news/legcli-switches-claude-code-codex-when-limits); [awesome.ecosyste.ms Hydra](https://awesome.ecosyste.ms/projects/github.com%2Fsaadnvd1%2Fhydra); [omc-codex](https://github.com/jhcdev/omc-codex)

  None of these was examined in depth (unverified beyond search snippets).

### Inferences
- A practical blueprint for Ada, adapted from Codync:
  1. HeyChomp owns the transcript and memory.
  2. Each provider keeps its own native session ID, resumed on return.
  3. Fallback order is per agent and set by the user.
  4. Rests depend on the cause and use the reset time the provider reports.
  5. A capped handoff recap is sent: summary, recent turns, open plan, files changed, commands run, live processes, and failure notes for mid-turn switches.
  6. A visible "switch line" shows exactly what was passed on.
  7. The switch back to the primary happens only at a turn boundary.
- Codync's Codex caveat suggests HeyChomp should not rely only on parsing Codex errors. It could also use its own usage readings for a proactive switch. This is not a Codync feature.

### Gaps
- I found no Hacker News discussion and no maker posts on X.
- I did not fetch or verify the Claude Code and Codex native handoff/resume features (e.g. `claude --resume`, `codex resume`) for this note.
- I did not inspect the ACP adapter internals (how Codync reads Codex rate-limit errors).
