# Perssua (perssua.com, by Lucas Montano) as a functional reference for HeyChomp

Research date: 2026-11-18. Sources are the official site (PT/EN pages, FAQ, downloads, blog, terms, privacy), Lucas Montano's posts on X and LinkedIn, one Substack interview, and Apple Developer Forums. I found no mainstream press coverage, only blogs and directories. The site does not publish a pricing table, so current prices are a gap.

## 1. What Perssua is, the problem it solves, platforms, pricing, launch

### Takeaway
Perssua is a desktop "real-time copilot" for live conversations. It listens to your mic and the call audio, transcribes and translates them, reads the screen on demand, and suggests answers in its own window. It started as an interview-helper clone and pivoted toward sales, meetings and general use. Today it runs on Windows, macOS and Linux, uses a bring-your-own-model approach (with local models supported), and is moving into MCP/agent integrations. It is made by Montano Productions B.V. (Amsterdam), was built from July to November 2024, and is at v0.28.3 canary (2026-11-11). Pricing is not public on the site. The last sourced price was $12/month (Dec 2025).

### Cited Findings
- Positioning (PT home page): "Enquanto você fala, Perssua ouve e sugere fatos, argumentos e respostas a perguntas difíceis". Listed features are Guia em Tempo Real, Gestão de Objeções, live translation ("Qualquer idioma, traduzido em tempo real"), "Analisar Transcrição", and "Nenhum bot entra na chamada". The use-case tabs are Technical interview, Cold call, CEO presenting, and English call. — [perssua.com/pt](https://perssua.com/pt)
- EN home page adds Session and Summary views, hideable audio meters, and insights "powered by your custom prompts". It names Zoom, Google Meet, Microsoft Teams, Hangouts and "other platforms". — [perssua.com/en](https://perssua.com/en)
- Sibling apps "with Perssua technology": **Cody** (System Design and LeetCode, cody.perssua.com) and **Notetaker** (private AI notetaker, notetaker.perssua.com). A white-label offer is available via comercial@lucasmontano.com. — [perssua.com/en](https://perssua.com/en)
- Platforms: Windows (.exe), macOS Apple Silicon (arm64 .dmg) and Intel (.dmg), and Linux (AppImage x86_64/ARM64 and .deb AMD64, all marked "unstable"). — [perssua.com/en/downloads](https://perssua.com/en/downloads); [FAQ](https://perssua.com/pt/faq)
- Release cadence: v0.24.11 (2026-07-29), v0.25.0 (08-02), v0.25.2 (08-13), v0.26.0 (08-24), v0.27.1 (08-31), v0.27.5 "Latest" (09-15), and v0.28.3 "Canary" (11-11). The page lists no minimum OS versions and shows an empty changelog. — [perssua.com/en/downloads](https://perssua.com/en/downloads)
- Legal entity: Montano Productions B.V., John M. Keynesplein 1, Amsterdam (KvK 93885067), under Dutch law. — [Terms](https://perssua.com/en/terms); [Privacy](https://perssua.com/en/privacy)
- Origin: Montano (Android lead engineer on Disney+, YouTuber) built it on nights and weekends from Jul to Nov 2024. The first version was "a near copy of interviewer.ai", with features to hide from screen sharing and send screen content to OpenAI. He then pivoted to a general real-time assistant. Early access went to the paid "stupidbutton.club" community. He says the app was mostly vibe-coded, with security code hand-written (about 5%). — [Substack interview, Bruno Okamoto, 2025-12-10](https://microsaas.substack.com/p/lucas-montano-revela-como-criou-o) (sponsored, favorable tone); video version on [YouTube](https://www.youtube.com/watch?v=f8DQLbUutQQ)
- Pricing and metrics as of Dec 2025: **$12/month**, a free tier of 100 questions/day, 211 paying subscribers, about €2,200 MRR, 4,400 MAU, 40% monthly churn, and $0 token cost because users bring their own keys. A 15-day no-card trial was planned. — [Substack](https://microsaas.substack.com/p/lucas-montano-revela-como-criou-o)
- Earlier metrics, from a LinkedIn post about v0.4.0 (about 1 year ago): 759 active users, 1,926 accounts, 29 subscribers, €3,600 ARR. — [LinkedIn post](https://pt.linkedin.com/posts/lucasmontano_deixa-eu-te-mostrar-o-que-o-perssua-%C3%A9-capaz-activity-7342980508462592000-xipB)
- Current pricing state: the site shows no prices, only "Grátis para testar / Sem cartão de crédito". The FAQ says a free trial (sessions and a 7-day period) "may be offered depending on account and current offer". The Terms describe a free limited version plus auto-renewing paid subscriptions with no prorated refunds. Refunds are possible within 24h of first purchase, with a video proving the app doesn't work. There is also a "Reels" promo: reach 2,000 views and get 50% of your last invoice back. — [/pt/get](https://perssua.com/pt/get); [/pt/pricing](https://perssua.com/pt/pricing); [FAQ](https://perssua.com/pt/faq); [Terms](https://perssua.com/en/terms); [/pt](https://perssua.com/pt)
- Montano's own framing on X: usable "in Sales Call, Customer Success, Interviews, Meetings or anything you want". — [X post](https://x.com/lucas_montano/status/1946226037244727384)

### Inferences
- Launch is roughly late 2024 (end of the dev period in the Substack piece). The site footer reads "© 2025 Perssua". I found no exact public launch date.
- The early 2025 to late 2025 numbers (29 subscribers, then 211) show fast but small growth. The 40% churn suggests episodic use cases, such as interviews.
- The product has drifted from "meeting copilot" toward a general on-screen AI layer: TODO tracker, language learning, Google Workspace, Obsidian, MCP. That is the part most relevant to HeyChomp.

### Gaps
- Current (Nov 2026) prices and plan tiers are not published on any page I could fetch. The Substack's $12/month may be outdated.
- No mainstream press coverage was found. A directory page (toolmage.com) returned HTTP 500.

## 2. Invisibility during screen sharing: claims, likely mechanism on macOS, limitations

### Takeaway
The current official copy avoids claiming invisibility. It says Perssua runs "in its own window", separate from what you share, and the Terms explicitly disclaim guaranteed invisibility. The original v1 did advertise hiding from screen share. On macOS the standard technique is `NSWindow.sharingType = .none`. Since macOS 15 (with a regression reported on 15.4+), Apple's position is that there is no public API to prevent capture, and ScreenCaptureKit-based apps (Zoom, new Teams, QuickTime) reportedly capture such windows. Browser-based Meet in Chrome reportedly does not. The fact that Perssua uses this technique is inference; it is not confirmed.

### Cited Findings
- Official copy: it works "sem aparecer no seu compartilhamento de tela" and runs in a separate window so "seus slides e sua tela continuem limpos". — [perssua.com/pt](https://perssua.com/pt)
- The EN copy is softer: it "runs in its own window rather than inside the call"; "No bot joins the call". — [perssua.com/en](https://perssua.com/en)
- The FAQ warns that video platforms, security software, org policies and OSes may capture or display desktop apps differently. It does not claim invisibility. — [FAQ](https://perssua.com/pt/faq)
- Terms: the app is designed to run discreetly, but the company "cannot guarantee that the application will remain completely invisible in all contexts". Users accept detection risk, and the company is not liable. — [Terms (updated 2026-08-31)](https://perssua.com/en/terms)
- The v1 feature set included hiding from screen sharing. — [Substack](https://microsaas.substack.com/p/lucas-montano-revela-como-criou-o)
- v0.4.0: the app "não tira o foco do aplicativo original" (it does not steal focus), Command+B hides the window, window opacity is adjustable, and the window can be pinned. — [LinkedIn v0.4.0 post/video](https://pt.linkedin.com/posts/lucasmontano_deixa-eu-te-mostrar-o-que-o-perssua-%C3%A9-capaz-activity-7342980508462592000-xipB) (summary from a garbled transcript)
- Apple DTS (July 2025), answering a report that windows with `NSWindowSharingNone` were still captured by ScreenCaptureKit on macOS 15.4+: "At this time there are no public APIs for preventing screen capture." — [Apple Developer Forums 792152](https://developer.apple.com/forums/thread/792152)
- Inconsistent behavior (Nov 2025): the ScreenCaptureKit sample omitted a `.none` window on first capture but showed it after a filter refresh, while QuickTime (also SCK) captured it immediately. Apple asked for a bug report, filed as FB21115847. — [Apple Developer Forums 808016](https://developer.apple.com/forums/thread/808016)
- Third-party write-up by a competitor developer (JobPath, about 7 months ago):
  - Before macOS 15, `.none` excluded windows from both CoreGraphics capture and SCK. On macOS 15, WindowServer composition changed so SCK streams include them, while legacy CG capture still respects the flag.
  - Per-app behavior reported: Zoom, new Teams, QuickTime and system screenshots capture the window. Google Meet in Chrome does not. Safari capture would include it. Older OBS does not; SCK-based OBS does.
  - Suggested fallback: hide the window when a capture indicator appears.
  - Windows: `SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)` works on Win10 2004 and later. Electron `setContentProtection(true)` and Tauri `with_content_protection(true)` wrap it.
  - Source: [Product Hunt / JobPath forum, Nikita Orlov](https://www.producthunt.com/p/jobpath/how-apps-hide-windows-from-screen-capture-and-what-broke-in-macos-15). This is single-author and unverified, and one repo found in search claims the opposite (that SCK excludes `.none` windows), which is a direct conflict.
- Zoom community thread on window flicker when `NSWindowSharingNone` is set (title only seen in search). — [Zoom Community](https://community.zoom.com/meetings-2/flickering-window-in-the-screen-capture-of-zoom-mac-desktop-client-when-nswindowsharingnone-is-set-35876)

### Inferences
- Perssua ships one codebase for Win, Mac and Linux, a llama-server.exe CUDA build, and AppImages. That points to a cross-platform shell such as Electron or Tauri. If so, invisibility would come from `setContentProtection` / `with_content_protection`, which maps to `NSWindow.sharingType = .none` on macOS and `WDA_EXCLUDEFROMCAPTURE` on Windows. This is not confirmed by any Perssua source.
- The marketing retreat from "invisible" to "own window" plus the Terms disclaimer is consistent with the macOS 15 SCK regression. On current macOS, Zoom/Teams native sharing probably captures the window; Meet in Chrome may not. Treat this as hypothesis-level and verify by testing.
- Practical takeaways for HeyChomp: (a) `sharingType = .none` is best-effort only on macOS 15+; (b) non-focus-stealing panels (`NSPanel` nonactivating), opacity control and a hide hotkey are complementary "discretion" features Perssua uses; (c) any such feature carries ethical and policy risk (see section 4).

### Gaps
- No Perssua source states the actual API used, or which macOS versions and apps it is known to fail on.
- I could not load the Apple doc page for `NSWindow.sharingType` (only its title returned), so no official quote is available beyond the DTS forum reply.
- Exact macOS 15.x / 26.x behavior per meeting app is unverified beyond the single JobPath write-up.

## 3. Other main features: transcription, live answers, screen reading, hotkeys, models, local vs cloud

### Takeaway
Perssua is a BYO-model, prompt-driven assistant. It captures mic and "received" audio (through its own virtual audio driver on macOS), screen captures on demand, and selected text (via Accessibility). Analysis, transcription and translation models are chosen independently: ChatGPT login, OpenAI/Gemini keys, OpenRouter, or local llama-server/Whisper/Apple Speech. On top of that it has added a "Notch" bubble, a voice agent (GPT Realtime), MCP connectors (Google Workspace, Obsidian), and a local MCP server so Codex, Cursor and Claude can start sessions.

### Cited Findings
- **Audio capture:** mic plus "Received Audio" (other participants) under Settings → Audio. On macOS a **Perssua Audio Driver** is selected only inside Perssua ("Não o escolha como saída do macOS... Meet... Teams... Zoom"), and the meeting app speaker stays on System Default. Leave received audio off to transcribe only yourself. Permissions: Microphone, Accessibility (selected-text detection), and Apple Speech. — [FAQ](https://perssua.com/pt/faq); setup guide [blog, 2026-07-29](https://perssua.com/en/blog)
- **Transcription:** Apple Speech on compatible Macs, OpenAI or Gemini key, or local Whisper. — [FAQ](https://perssua.com/pt/faq)
- **Live translation:** "Qualquer idioma, traduzido em tempo real", with the translation model configurable. No language list is published. — [/pt](https://perssua.com/pt); [FAQ](https://perssua.com/pt/faq)
- **Live answers:** real-time guidance, objection handling, "Analyze Transcription" (mockup shows ⌘+D), session summary, and custom assistant prompts (e.g., seniority/role for interviews). — [/en](https://perssua.com/en); [technical interview use case](https://perssua.com/en/use-cases/technical-interview-ai-assistant)
- **Screen reading / Notch:** the Notch bubble (macOS and Windows) captures the selected monitor at session start, after a new text selection (if selection insights are on), or when you ask, send a prompt, or press Update. It "não grava sua tela continuamente nem tira capturas em um temporizador". Hovering over the start button may trigger a short pre-capture. It may extract text (OCR) for faster replies. An Ask-only mode and a toggle to disable Capture Screen Selection are available. Protected apps, remote desktop, admin-elevated apps, DRM and secure windows are not captured. Linux/Wayland support is limited. — [FAQ](https://perssua.com/pt/faq)
- **Earlier screen flow (v0.4.0):** accumulate multiple screenshots before analysis, clear history, and a panel showing model, prompt and final prompt per request. — [LinkedIn v0.4.0](https://pt.linkedin.com/posts/lucasmontano_deixa-eu-te-mostrar-o-que-o-perssua-%C3%A9-capaz-activity-7342980508462592000-xipB)
- **Hotkeys:** ⌘+D (Analyze Transcription, shown in mockup) and Command+B (hide window, v0.4.0). The FAQ mentions a default capture shortcut for the main Ask/Analyze flow, separate from Notch captures, but does not name the keys. — [/en](https://perssua.com/en); [LinkedIn](https://pt.linkedin.com/posts/lucasmontano_deixa-eu-te-mostrar-o-que-o-perssua-%C3%A9-capaz-activity-7342980508462592000-xipB); [FAQ](https://perssua.com/pt/faq)
- **Models and providers:** ChatGPT login (Plus/Pro), OpenAI or Gemini API keys, OpenRouter, local models (Settings → AI Sources → Local Models), and others. Analysis, transcription and translation models are chosen separately. A ChatGPT subscription alone doesn't enable live transcription. — [FAQ](https://perssua.com/pt/faq)
- Montano (X, mid-2025): "admitimos que somos apenas um AI Wrapper", with 400+ models via OpenRouter and Ollama planned next. — [X post](https://x.com/lucas_montano/status/1949169366144106628)
- Local inference: v0.20.0 (2026-05-08) ships a CUDA llama-server.exe build for Windows with GPU auto-detection and CPU fallback. — [Blog](https://perssua.com/en/blog)
- **Voice agent:** v0.21.0 (2026-05-13) adds "Voice-Native Workflow Control with GPT Realtime 2". It speaks, listens, and calls tools on session data. — [Blog](https://perssua.com/en/blog)
- **Connectors (MCP):** v0.22.0 (2026-05-22) adds Google Calendar, Drive, Gmail, Docs and Sheets. v0.22.1 (2026-05-28) adds an Obsidian Vault connector with no external bridge. Assistants and connected tools (MCP servers, knowledge files) may depend on plan. — [Blog](https://perssua.com/en/blog); [FAQ](https://perssua.com/pt/faq)
- **Agent handoff:** 2026-08-30, an official local MCP server lets Codex, Cursor or Claude create assistants, pass context, and start Perssua sessions. Privacy policy: each handoff is "consumed once and removed", with no content log. — [Blog](https://perssua.com/en/blog); [Privacy](https://perssua.com/en/privacy)
- **Use-case content:** TODO tracker from screen, chats and speech with a daily summary (2026-06-15); learning Dutch with the Notch while music plays (2026-06-08). — [Blog](https://perssua.com/en/blog)
- **Local vs cloud:** session and conversation history is stored locally. With cloud providers, "text, audio, or relevant screen context may be processed by the configured provider". Google Workspace content passes through Perssua's backend to OpenAI/Gemini and is not retained afterward. — [FAQ](https://perssua.com/pt/faq); [Privacy](https://perssua.com/en/privacy)

### Inferences
- Relevant patterns for HeyChomp: a split model routing per task (analysis, STT, translation); a dedicated virtual audio driver to capture "received" audio without hijacking system output; event-driven, not continuous, screen capture with an explicit privacy statement; a notch bubble UI; and MCP both as client (connectors) and as server (agents hand off to the app). HeyChomp already has a Dynamic Island/notch widget and agent roles, so the Notch and MCP-handoff are the closest analogues.

### Gaps
- Exact default hotkey combos in the current version are not documented publicly.
- Supported languages for transcription and translation are not listed.
- Which features are gated by plan is not public.

## 4. Privacy, ethics, terms, and controversy

### Takeaway
The official documents put consent and non-deception duties on the user and disclaim invisibility. The product's history (an interview-cheating clone, "stealth" positioning) and a current "technical interview assistant" landing page that has no rules disclaimer put it in the same contested category as Cluely, Interview Coder and similar tools. Montano says publicly that he is against cheating in interviews.

### Cited Findings
- Terms: users must not "Record conversations in jurisdictions requiring consent without obtaining it". Use "must remain ethical and non-deceptive in all contexts", explicitly including interviews, meetings and educational assessments. Users must review AI agent requests before approving them. Liability is capped at 6 months of fees. — [Terms, updated 2026-08-31](https://perssua.com/en/terms)
- FAQ: users must inform participants and obtain required consent before enabling audio processing, and should strip keys, transcripts and captures from logs sent to support. — [FAQ](https://perssua.com/pt/faq)
- Privacy policy:
  - Data collected includes contact details, credentials, audio and screen data (when permitted), Google Workspace data, local agent connection data, and billing.
  - Google refresh tokens are stored in the OS keychain.
  - Hosting, analytics and payment vendors are not named.
  - The OpenAI Measurement Pixel loads on marketing pages after ad consent.
  - Retention is "only as long as necessary".
  - Source: [Privacy, updated 2026-09-08](https://perssua.com/en/privacy)
- The technical-interview landing page pitches "concise talking points" while the interviewer speaks and has no disclaimer about interview rules or consent. — [Use case page](https://perssua.com/en/use-cases/technical-interview-ai-assistant)
- Origin as an interviewer.ai copy built to help on technical interviews. Montano reportedly had a moral conflict and pivoted. The article links the original "stealth mode" concept to Roy Lee's Cluely and notes the team criticized Cluely's token-subsidy model. — [Substack](https://microsaas.substack.com/p/lucas-montano-revela-como-criou-o)
- Montano states he is against using it to cheat in interviews and positions it for meetings and classes. — [LinkedIn v0.4.0 video](https://pt.linkedin.com/posts/lucasmontano_deixa-eu-te-mostrar-o-que-o-perssua-%C3%A9-capaz-activity-7342980508462592000-xipB)

### Inferences
- There is a tension between the marketing ("sem aparecer no seu compartilhamento de tela", interview use case) and the Terms (non-deceptive use in interviews and assessments). For HeyChomp, copying the invisibility feature would import this reputational and policy risk. A transparent "presenter-safe overlay" framing, consent prompts, and visible indicators are the safer analogues.

### Gaps
- I found no press reports, platform bans, or specific incidents involving Perssua (unlike Cluely). Absence of evidence is not evidence of absence, given limited search reach.
- Hosting, analytics and payment processors are unnamed in the privacy policy.
