# OpenBot (openbot.run) as a functional reference for HeyChomp

Research date: 2026-11-18. Primary sources: openbot.run, the GitHub repo `nightly-labs/openbot` (README, SECURITY.md, docs/*), and the changelog at openbot.run/changelog (latest release 0.73.0, 18 Nov 2026). Third-party listings were used only to resolve the project's identity.

Context from this repository: HeyChomp has already studied OpenBot. `CURRENT_WORK.md` (entries from 05/11/2026) records a dossier pinned to v0.61.0, an install with sign-in, a test of queue persistence across restart, a product map "OpenBot → Chomp", and an implementation plan. It also records a license review: noncommercial license, so OpenBot is a product reference only and no code reuse is planned. The files it cites (`Sieghart/Sieghart-Research/applications/openbot.md`, `Sieghart/Sieghart-Research/comparisons/openbot-para-chomp.md`, `Sieghart/Design/Workflow/openbot-implementation-plan-2026-11-05.md`) are **not present in this worktree**, so they likely live in another checkout or branch. HeyChomp has no runtime integration with OpenBot in this worktree. A grep for "openbot" finds only docs, no Swift code.

## 1. What OpenBot is, whether it is open source, platforms and pricing

### Takeaway
OpenBot is a source-available desktop app (Electron, TypeScript) from `nightly-labs`. It is "local-first" and runs a team of persistent AI agents on top of the CLIs and subscriptions the user already has (Codex, Claude Code, Gemini and others). There are mobile and web clients, and an optional hosted or self-hosted server. Personal use is free. Commercial use needs a paid license (PolyForm Noncommercial).

### Cited Findings
- Described as "a local-first desktop workspace for persistent AI teammates". Each agent has its own workspace and conversation, with local queues, file transfers, an embedded browser and messages between agents. — [GitHub README](https://github.com/nightly-labs/openbot)
- Homepage: a desktop app for running a team of AI agents on your own computer. Agents message each other, hand off tasks, share files and review results. — [openbot.run](https://openbot.run)
- Repo: `github.com/nightly-labs/openbot`, about 9.0k stars, 869 forks, about 4,644 commits (as shown at research time). — [GitHub README](https://github.com/nightly-labs/openbot)
- License: PolyForm Noncommercial 1.0.0. Commercial use needs a separate license. Versions up to 0.1.11 were Apache-2.0. Outside contributors sign a CLA. — [GitHub README](https://github.com/nightly-labs/openbot); [openbot.run](https://openbot.run)
- Desktop platforms: macOS 13+ (Apple silicon and Intel), Windows 10+ x64, Linux AppImage (x64 and arm64). Server platforms: Docker (amd64 and arm64), Ubuntu 24.04/26.04 with systemd, Umbrel, Amazon ECS, and a Nix flake. — [GitHub README](https://github.com/nightly-labs/openbot)
- Mobile: an iOS app (TestFlight) and an Android build. Phones pair by QR code ("Mobile Connect"), and iOS has Live Activities via APNs. There is also a web client at `openbot.run/app`. — [GitHub README](https://github.com/nightly-labs/openbot); [self-hosted-server.md](https://github.com/nightly-labs/openbot/blob/main/docs/self-hosted-server.md)
- Pricing for personal and noncommercial use: €0, with no locked features. You pay only your AI provider. — [openbot.run/pricing](https://openbot.run/pricing)
- Hosted servers, billed monthly in EUR (yearly saves 20%):

  | Plan | Price | Storage | Speed |
  |---|---|---|---|
  | Starter | €30/month | 25 GB | 1× |
  | Standard | €50/month | 50 GB | 2× |
  | Pro | €100/month | 100 GB | 4× |

  — [openbot.run/pricing](https://openbot.run/pricing)
- Licenses for work use: Starter €10/month (1 member) and Team €25/month (2 members, plus €10.80 per extra member). The page says work licenses are free until 1 Dec 2026. Enterprise pricing is through sales. — [openbot.run/pricing](https://openbot.run/pricing)
- Release pace: 127 releases between 13 Aug 2026 (0.1.0) and 18 Nov 2026 (0.73.0). The README says "a new release ships almost every day". Only releases from the last two months are supported, and older apps show "Update required". — [Changelog](https://openbot.run/changelog); [README](https://github.com/nightly-labs/openbot)
- Several unrelated projects share the name "OpenBot", for example CopilotKit's self-hosted "AI coworkers", `meetopenbot/openbot` and the PyPI package `openbot-ai`. — [web search results incl. copilotkit.ai/openbot](https://copilotkit.ai/openbot)

### Inferences
- Because releases ship almost daily, any feature list goes stale within weeks. HeyChomp should pin comparisons to a version, as the earlier v0.61.0 dossier did.
- The noncommercial license confirms the repo's earlier decision: use OpenBot as a functional reference, not as a code source.

### Gaps
- I did not verify the App Store or Play Store listings. Whether iOS has left TestFlight is unconfirmed.
- I did not read the "For Teams" page.

## 2. Creating agents per task, and how several agents are organized (skills, tools, channels, scheduling, memory)

### Takeaway
Each agent is a persistent "teammate" with its own provider and model, instructions, workspace folder, main thread, side threads and FIFO queue. Agents can create new agents, list teammates and delegate under explicit rules. Shared channels add a task owner, and messaging platforms add an orchestrator agent. Routines handle scheduled or webhook runs. Workflows are a visual graph with multiple agents and approvals. Skills follow the `SKILL.md` format and live in a shared local library. Memories are short (500 characters at most) and scoped to a workspace or channel.

### Cited Findings
**Creating agents**
- Agents are created and edited from a prompt. The user can edit instructions and avatar and review each section before saving. — [README](https://github.com/nightly-labs/openbot)
- `openbot.create_agent` creates a persistent teammate with instructions and a first task. Provider, model and effort are optional and default to the creator's. A new agent inherits the creator's access and Computer Use limits, so it cannot escape its sandbox through a teammate. — [docs/architecture/agents.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/agents.md)
- Settings are kept per agent: model, reasoning, profile, notifications, browser and panels. Context monitoring compacts long threads automatically. — [README](https://github.com/nightly-labs/openbot)
- Agent templates are public, link-only copies of an agent's instructions, skills and routines, without workspace files or memories. Agents can also be imported from a Grok Bot `.zip` export. — [docs/glossary.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/glossary.md); [README](https://github.com/nightly-labs/openbot)
- Workspaces live at `~/OpenBot/Agents/<agent-id>`, and shared files at `~/OpenBot/Shared`. — [README](https://github.com/nightly-labs/openbot)

**Orchestration and delegation**
- For work outside its profile, an agent calls `openbot.list_agents` and delegates to a teammate whose name, title or description fits. In a channel, it delegates only to channel members. — [agents.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/agents.md)
- Rules that prevent loops:
  - An agent never returns a task to the teammate that gave it.
  - Delegated work still needs an explicit reply to the requester.
  - Acknowledgements should not loop.
  - If a request went to several teammates, the requester waits until the last one finishes and then gets all answers together.
  - `openbot.interrupt_agent` can only stop work the caller started.

  — [agents.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/agents.md)
- Shared channel chats have one task owner, explicit delegation and shared history, with Stop, Resume, Reassign, Archive and Restore controls. — [README](https://github.com/nightly-labs/openbot)
- Since 0.73.0, channel messages can steer work in progress, lead agents get fewer duplicate requests, and backup-model fallback works for channel routing. — [Changelog](https://openbot.run/changelog)
- On messaging platforms, OpenBot adds an orchestrator agent for each platform. It answers short requests itself and routes other work to the best-fitting agent. — [docs/messaging.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/messaging.md)
- Side threads (tasks) have their own provider thread, queue, progress and result, and share the agent's identity, workspace and provider settings. Limits:
  - At most 8 open through `start_task`, and at most 50 open tasks per agent.
  - The host's default concurrency limit is 4, and an admin can change it.
  - "Branch from here" copies the transcript into a new thread.
  - There is no file locking between threads that share a workspace.

  — [agents.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/agents.md)
- Queues are FIFO, with pause, resume, cancellation and "crash-safe persistence". — [README](https://github.com/nightly-labs/openbot)

**Scheduling and automation**
- A routine is a saved instruction for an agent or channel, with one schedule or webhook trigger. A workflow is a graph of steps on the Workflows page that can include several agents, models, conditions, approvals and outputs. — [glossary.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/glossary.md)
- How routines run:
  - Each run starts a new provider session with a handoff of up to 8,000 characters from earlier runs and the chat, and adds a digest of its answer to the chat's next turn.
  - Routine flows pass one agent's answer to other agents. An agent with several inputs waits for all of them, and an agent whose inputs all failed is skipped.
  - A run can end quietly with `routine_no_update` or report a failure with `routine_report_failure`.
  - The scheduler rereads a routine before each occurrence, so a paused or deleted routine does not start.

  — [agents.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/agents.md)
- Local script API:
  - Endpoint: `POST /v1/agents/:agentId/routines/:routineId/run`, with an optional payload of up to 4,000 characters that the agent treats as data. The response is `202` (queued).
  - Waits: `openbot.await_event`, up to 20 open per agent.
  - Usage limits: a run waits for the quota reset, or is dropped when the routine is set to skip.
  - Restarts: a run interrupted by a restart is sent again.
  - Rate limit: shared with messages, 30 per hour per agent by default, configurable up to 1,000.
  - Retries: there is no idempotency key, so a retry can run twice.

  — [docs/automation.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/automation.md)
- Webhooks can trigger routines, and the host must be online. — [README](https://github.com/nightly-labs/openbot)
- The homepage example is a workflow with a Monday 9:00 trigger and a final approval step before posting. As of 0.73.0, several people can edit a workflow at once, and image-generation steps (Sunra and Higgsfield models) show credit prices. — [openbot.run](https://openbot.run); [Changelog](https://openbot.run/changelog)

**Skills and tools**
- An agent can turn a workflow into a reusable skill (`SKILL.md` plus scripts, references and assets). Skills go into a shared local library that other agents install from. The tools are:
  - `list_local_skills`
  - `read_local_skill`
  - `revise_skill`, which keeps versions and requires the version that was read
  - `install_local_skill`
  - `create_skill`

  — [README](https://github.com/nightly-labs/openbot)
- There is a marketplace of Agents, Skills and Apps. Plugins listed include Aave, Canva, Notion, Figma, Linear and Obsidian. — [README](https://github.com/nightly-labs/openbot); [openbot.run](https://openbot.run)
- Attachments are limited to 100 MB per file, 250 MB per message and 10 files per message. Agents return files to the user with `openbot.attach_files_to_response`. — [README](https://github.com/nightly-labs/openbot)
- Shared table: a table an agent creates in the file all agents share. Only the owning agent can drop or alter it. — [glossary.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/glossary.md)

**Memory**
- Memory types: channel memories, memories imported from Grok Bot, and context compaction. — [README](https://github.com/nightly-labs/openbot)
- A memory holds at most 500 characters, and agents get a clear error when one is too long (0.73.0). — [Changelog](https://openbot.run/changelog)
- Memory keeps facts, not a work log. History tools answer questions like "what did we do today?". — [agents.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/agents.md)
- Facts saved from a Slack channel are visible across the whole Slack workspace, and anyone who can reach OpenBot there can ask the agent to forget them. — [messaging.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/messaging.md)

### Inferences
- OpenBot's model is flat and peer-to-peer: any agent delegates to any agent whose profile fits. Lead or orchestrator roles appear only at the edges (a channel task owner, a messaging orchestrator). HeyChomp's model is hierarchical (Chomp as coordinator over 5 specialists). The loop-prevention rules carry over directly: no returning a task to its sender, a mandatory reply, fan-in that waits for every teammate, and interrupting only work you started.
- Splitting "routine" (one agent, one trigger) from "workflow" (a graph with several agents and approvals) is a clear model HeyChomp could copy, for example a Gantt morning routine compared with a Chomp workflow that touches Elinor and Gantt.
- The pattern of a handoff of at most 8,000 characters plus a digest per routine run, with `no_update` or `report_failure` endings, is a concrete design for quiet background runs.

### Gaps
- I found no explicit "lead agent" definition in the docs I read, only the changelog wording.
- The agents.md page was truncated after 100k characters, so the memory scope rules (per agent or per channel) and the template details may be incomplete.
- Schedule syntax (cron or natural language) is not documented in the pages I read.

## 3. Model providers and fallback with context preserved

### Takeaway
OpenBot wraps existing agent CLIs and SDKs rather than calling model APIs directly. It supports about 12 runtimes, plus OpenAI-compatible endpoints and local models. Switching provider keeps the agent, workspace and local thread, and injects a transcript handoff of at most 32,000 characters. Backup models (an ordered list of provider, model and account) take over on errors, empty answers and usage limits, and the agent returns to its primary model later.

### Cited Findings
- Runtimes in the README: Codex (local Codex App Server), Claude Code (Claude Agent SDK), Grok CLI, OpenCode, Gemini (via the Antigravity CLI with Google AI Pro/Ultra), Cursor CLI, Cline CLI, Kimi Code CLI, Devin CLI, GitHub Copilot CLI, Mistral Vibe and Hermes Agent. It also supports custom ACP agents, OpenAI-compatible endpoints, and auto-detects Ollama and LM Studio. — [README](https://github.com/nightly-labs/openbot)
- The homepage list differs slightly: Codex, Claude Code, Gemini, Grok, OpenCode, Cursor, Cline, Muse Code, Pi and Mercury. It says you can use plans you already pay for (ChatGPT or Claude plans). — [openbot.run](https://openbot.run)
- OpenBot can download and pin provider CLIs and checks for updates at startup and hourly. `OPENBOT_*_PATH` overrides are available. OpenBot reuses existing CLI logins and does not copy credentials. — [README](https://github.com/nightly-labs/openbot)
- Adapters: each provider has a driver in `provider-drivers.ts`. Most connect through ACP (`acp-connection.ts`, `acp-client.ts`). Claude, Codex and the Pi-based providers have their own clients. — [docs/architecture/providers.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/providers.md)
- Context on a provider switch:
  - The same agent, workspace and local thread are kept.
  - The new session gets a handoff of at most 32,000 characters: 24k for recent messages, 4k for older excerpts, 2k for captured work steps and 2k for instructions and references.
  - Excerpts are not semantic summaries.
  - The agent can call `history_search` and `history_read` to recover omitted text.

  — [providers.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/providers.md)
- Backup models:
  - A backup model reruns the turn after an empty answer or a provider error.
  - `update_profile` takes `backupModels` (automatic mode plus an ordered list of provider, model and account).
  - `usageLimitReturn` records the model the agent left.
  - A provider or model change made during work is stored as `pendingRuntime` and applies at the next message, with a transcript handoff.

  — [agents.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/agents.md)
- Homepage claim: when a plan hits its limit, or a provider is overloaded or down, the agent moves to a backup model on another provider, and a note in the chat shows the switch. — [openbot.run](https://openbot.run)
- Changelog 0.73.0: Gemini agents move to the next backup on rate-limit or quota errors. Pool accounts keep an agent on the provider's own sign-in until that account hits a limit. Claude limit and overload errors are reported more accurately. — [Changelog](https://openbot.run/changelog)
- Usage is read per provider (Antigravity quota, Cursor billing period, OpenCode Go endpoint) and shown in a popover, dock and composer notice. Usage limits are kept separate from context limits, for example Codex compacts at 80% of its context window. — [providers.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/providers.md)
- When a provider's catalog drops a model, the agent moves to the closest model on the same provider: same effort, then the same family's newest, then the default. — [providers.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/providers.md)

### Inferences
- The handoff budget (32k characters split into recent, old, steps and instructions, plus on-demand history tools) is a concrete, model-agnostic way to keep context across providers. It maps directly onto HeyChomp's existing Codex usage tracking (`CodexUsage.swift`, `AIUsageView`).
- Applying a provider change at the next message (`pendingRuntime`) avoids switching mid-turn. That is a useful rule for HeyChomp when the user changes a specialist's model during a run.

### Gaps
- providers.md was truncated, so the full fallback-chain algorithm and the rotation rules for pool accounts were not read.
- Whether fallback works for every provider or only some (the changelog names Gemini and Claude) is unconfirmed.

## 4. Integrations: messaging, Google, browser, computer control, MCP

### Takeaway
OpenBot has Slack, Discord, Telegram and WhatsApp connections, an embedded browser with a profile per agent, optional Computer Use through a bundled `cua-driver`, and MCP over http or stdio with a token proxy. On the Mac, Apple apps are reached through AppleScript. Google Workspace (Gmail, Calendar, Drive) does not appear as a native connector in the docs I read. Google appears only as Gemini sign-in.

### Cited Findings
**Messaging**
- Supported platforms: Slack, Discord, Telegram and WhatsApp. — [docs/messaging.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/messaging.md)
- How each platform starts and continues a conversation:

  | Platform | Conversation model |
  |---|---|
  | Slack | A mention or DM starts it. Each conversation is a thread, and replies continue without a mention. |
  | Discord | A mention starts it. A reply continues it but must keep the mention. |
  | Telegram | A mention or reply. In a forum, each topic is one conversation. |
  | WhatsApp | A DM is one conversation. In a group, a mention starts one and a reply continues it. |

  — [messaging.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/messaging.md)
- Connector sign-in: Slack and Discord use hosted OAuth that ends in an `openbot://` deep link. Telegram uses a one-use `t.me` link code. GitHub uses a GitHub App device flow. — [docs/architecture/integrations.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/integrations.md)

**Mac and Apple apps**
- Apple apps (Mac only): AppleScript access to Calendar, Contacts, Mail, Notes, Reminders, Messages and Safari. — [integrations.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/integrations.md)

**Password managers**
- Supported connectors: 1Password (service account), Bitwarden (`bw` session key) and Proton Pass (agent access key). — [integrations.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/integrations.md)

**Browser and computer control**
- Embedded browser: persistent and sandboxed (`WebContentsView`). Agents can open, inspect and control it. Each agent has its own browser profile with separate cookies and storage. — [README](https://github.com/nightly-labs/openbot)
- Computer Use is optional on macOS, Windows and Linux through the bundled `cua-driver` child process. On macOS it needs Screen Recording and Accessibility permissions. On servers, agents get an Xvfb virtual display separate from the OpenBot window. — [README](https://github.com/nightly-labs/openbot); [self-hosted-server.md](https://github.com/nightly-labs/openbot/blob/main/docs/self-hosted-server.md)
- 0.73.0 note: agents can finish checkouts that ask for a 3-D Secure code by reading the code from a matching email or SMS. — [Changelog](https://openbot.run/changelog)

**MCP**
- Servers are `http` (url) or `stdio` (command and args).
- Auth is `link` (OAuth with OpenBot as the client), `key` or `local`.
- Agents never receive OAuth tokens. They get a local proxy address instead.
- A computer can keep up to 100 MCP servers.
- Access is set per server for agents, and by level for members.

  — [integrations.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/integrations.md)
- MCP tool consent offers "Ask first" and "Full access" modes plus "Always allow". MCP bearer tokens are not persisted. — [README](https://github.com/nightly-labs/openbot)

**Google**
- Google appears as Gemini sign-in via the Antigravity CLI with a Google AI Pro or Ultra plan. No Workspace connector is described. — [README](https://github.com/nightly-labs/openbot); [integrations.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/integrations.md)

### Inferences
- The AppleScript connector to Calendar, Mail, Notes, Reminders and Messages overlaps the domains of Gantt and Toni in HeyChomp. HeyChomp's native Swift access (EventKit and similar) can go deeper than AppleScript on macOS.
- The MCP token proxy (agents see a local address, never the token) is a good pattern if HeyChomp specialists call MCP servers.

### Gaps
- I found no evidence of a native Gmail, Google Calendar or Drive connector. Some may exist as marketplace MCP plugins, but I did not verify the catalog.
- iMessage support beyond "Messages via AppleScript" and email-as-channel are not documented.

## 5. Architecture and how the mobile app connects

### Takeaway
There is no "gateway or daemon" in OpenBot's own terms. The desktop Electron main process is the host. It keeps a Team API on loopback, an SQLite event log, and drivers for each provider CLI. Remote clients (mobile, web, other desktops) connect over WebRTC DataChannels, with a self-hosted Signal service for connection setup and a coturn TURN fallback. Phones pair by QR code. A headless Linux build can be the host.

### Cited Findings
- Desktop main process (Electron):
  - Codex App Server over stdio JSONL.
  - Claude Agent SDK over stream JSON.
  - SQLite for the event log and projections.
  - Typed IPC.
  - A sandboxed `WebContentsView` browser host.

  The renderer uses SolidJS through a preload bridge that exposes only `window.openbot`. The account API runs on TanStack Start on Cloudflare Workers with D1 and R2. — [README](https://github.com/nightly-labs/openbot)
- Remote access: the host keeps its Team API on loopback. A hidden, sandboxed Electron page connects invited clients over WebRTC. The self-hosted Signal service carries only connection setup. Data uses direct DataChannels and falls back to coturn TURN when direct ICE fails. — [README](https://github.com/nightly-labs/openbot)
- Docs describe a Bun monorepo with desktop, browser and mobile apps, two Cloudflare Workers, a Signal service and shared packages. Topics include a mobile chat queue, iPhone Live Activity, Android notifications and a remote callback relay. — [docs/ARCHITECTURE.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/ARCHITECTURE.md)
- Self-hosted server:
  - Runs headless Linux under systemd (`openbot.service`) as a dedicated service user, with data encrypted by a keyring.
  - "Publishes no port". Clients reach it through the account server and Signal.
  - Local control: the `openbot` CLI talks over HTTP on the Unix socket `/run/openbot/control.sock` (mode 0600, directory 0700).
  - Memory guards queue new turns when memory is low.

  — [self-hosted-server.md](https://github.com/nightly-labs/openbot/blob/main/docs/self-hosted-server.md)
- Mobile pairing: `openbot mobile-connect` shows a single-use QR code that expires in 2 minutes and signs the phone into the host's account. Phones have no email sign-in. The desktop, the iPhone app and `openbot.run/app` all treat the server as a Remote host. — [self-hosted-server.md](https://github.com/nightly-labs/openbot/blob/main/docs/self-hosted-server.md)
- Server claims are single-use, expire in 15 minutes and are stored only as hashes. — [self-hosted-server.md](https://github.com/nightly-labs/openbot/blob/main/docs/self-hosted-server.md)
- Workspaces, conversations, files and browser data stay on the machine that runs OpenBot. — [openbot.run](https://openbot.run)

### Inferences
- The mobile pattern (a Mac host plus a P2P WebRTC channel, rendezvous through a cloud signaling service, QR pairing and no open port) applies directly if HeyChomp adds an iPhone companion that controls the Mac's agents. It avoids running a cloud backend that holds user data.

### Gaps
- The docs I read do not cover the signaling protocol, end-to-end encryption on the DataChannel (beyond WebRTC's DTLS default), or the mobile chat-queue semantics.

## 6. Security model

### Takeaway
OpenBot is not a sandbox against the host. Agents run with full access and no approval prompt per action after a consent at first launch, and the project calls this "an explicit current product decision, not a security boundary". The real boundaries are web content against privileged IPC, credential ownership, per-agent browser isolation, and secret redaction. Messaging access control varies by platform and is weak on Slack and Telegram.

### Cited Findings
- Agents run with `danger-full-access` and `approvalPolicy: never`, so they can read and write files, run commands, use the network and drive the browser. The README calls this "an explicit current product decision, not a security boundary". — [SECURITY.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/SECURITY.md); [README](https://github.com/nightly-labs/openbot)
- Boundaries that should hold:
  - Remote pages cannot reach Node, the preload bridge, attachments or privileged IPC.
  - IPC is accepted only from the trusted renderer.
  - Attachment IDs stay within their storage roots.
  - Codex and Claude credentials stay owned by their CLIs.
  - Diagnostics do not expose tokens.
  - Browser tabs are scoped to their agent or thread.

  Only `main` and the latest release get security fixes. — [SECURITY.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/SECURITY.md)
- The homepage advises giving agents only tasks you trust and keeping backups, and notes that prompts go to the chosen provider. — [openbot.run](https://openbot.run)
- New agents inherit the creator's access and Computer Use limits ("workspace-only" agents exist). — [agents.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/agents.md)
- Secrets:
  - OAuth tokens and connector secrets are encrypted on the host.
  - Secrets are registered for redaction before any log line is written.
  - Agents get an MCP proxy address instead of tokens.
  - Vault approval stays on the host.

  — [integrations.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/architecture/integrations.md)
- 0.73.0: on a Mac where the Keychain refuses access, secrets are encrypted with a key that OpenBot keeps. — [Changelog](https://openbot.run/changelog)
- Messaging access control:
  - Discord: role-based "Who can use OpenBot".
  - WhatsApp: a "Who can write" allowlist, plus approval codes for unknown senders.
  - Slack and Telegram: no allowlist, so anyone in the Slack workspace, guests included, can give agents work.
  - Only the person who made a request can approve or stop it.
  - There is no allowlist of channels for agent posts.

  — [messaging.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/messaging.md)
- Linux needs an AppArmor profile, and the README says not to use `--no-sandbox`. Docker uses a seccomp profile so the Electron sandbox stays on. — [README](https://github.com/nightly-labs/openbot)
- External script API limits: 32 KiB bodies, a payload treated as data, and an hourly rate limit per agent. — [automation.md](https://raw.githubusercontent.com/nightly-labs/openbot/main/docs/automation.md)

### Inferences
- OpenBot's full-access default conflicts with the HeyChomp rules recorded in `CLAUDE.md`, such as explicit authorization for microphone and voice. HeyChomp should take OpenBot's isolation mechanisms (browser profile per agent, token proxy, inherited limits, secret redaction) and not its full-access default.
- Letting agents complete 3-D Secure checkouts by reading codes from email or SMS is a high-risk capability. For Elinor (finances) in HeyChomp, keep it as a counter-example or require human confirmation.

### Gaps
- There is no formal threat model, and I found no third-party security audit.
- I did not review community discussions (Discord, GitHub issues) for incidents.
