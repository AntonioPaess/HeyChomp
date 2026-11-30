# Grok Bot (xAI / SpaceXAI + Cursor) as a functional reference for HeyChomp

Research date: 2026-11-18. Sources are the official pages (x.ai/bot, x.ai/news/grok-bot-1-0, docs.x.ai/grok-bot/*) plus press coverage from August 2026. Naming note: the product is officially "Grok Bot". "GrokBot" is also the name of xAI's web crawler, a separate thing ([Promptwatch](https://promptwatch.com/bots/grokbot)). Corporate context: by this period xAI operates as "SpaceXAI". The 1.0 post footer reads "SpaceX Super Intelligence LLC". The product is built with Cursor and runs on Cursor accounts, SSO and backend. Its download and sales links point to cursor.com.

## 1. What is Grok Bot? Platforms, launch date, pricing

### Takeaway
Grok Bot is a cloud-hosted team of persistent, named AI agents ("Bots") that act as teammates. Each Bot works on a shared cloud computer with a browser, terminal and filesystem, and through connectors. It launched in beta on 11 Aug 2026 and reached 1.0 on 11 Nov 2026. It is included in paid X Subscription and legacy Cursor plans rather than sold separately. Official pricing is $30/$100/$200 per month, while early press quoted $120. The difference probably reflects a plan restructuring.

### Cited Findings
- Grok Bot is positioned as "AI teammates you can give real work to". Bots sign into your tools, work in shared channels and return finished work. — [x.ai/bot](https://x.ai/bot)
- Beta launch was 11 Aug 2026 ([DataCamp](https://www.datacamp.com/blog/grok-bot); [Reworked](https://www.reworked.co/collaboration-productivity/xai-launches-grok-bot-ai-agents-in-beta/)). Constellation dates it 12 Aug ([Constellation Research](https://www.constellationr.com/insights/news/spacexai-launches-grok-bot-work-assistant)).
- At launch, access was limited to SuperGrok Heavy, Cursor Ultra and Cursor Teams Premium subscribers. On 21 Aug it expanded to SuperGrok Plus, Cursor Pro+ and Cursor Teams, and a limited free trial was added. — [9to5Mac](https://9to5mac.com/2026/08/21/grok-bot-is-an-all-new-iphone-and-mac-app-from-spacexai-and-cursor/)
- Grok Bot 1.0 was announced on 11 Nov 2026. The announcement highlights three areas:
  - "Multiplayer" Bots, shareable to people and groups, in Slack, Microsoft Teams and video calls.
  - "Proactive" Bots that recognize work and offer to take it on.
  - Better browser use, document writing and presentation building, with fewer resources per task.
  - Source: [x.ai/news/grok-bot-1-0](https://x.ai/news/grok-bot-1-0)
- Platforms:
  - Desktop app on macOS, Windows (x64/Arm64) and Linux.
  - Companion app on iOS/iPadOS 18+ and Android 9+.
  - Also reachable through X Chat (tag @bot), Slack (Team Bots) and email.
  - Conversations sync across devices.
  - Sources: [docs FAQ](https://docs.x.ai/grok-bot/faq); [docs mobile](https://docs.x.ai/grok-bot/mobile)
- Platform conflicts in the sources:
  - The August press said iPhone only, with no Android or iPad ([DataCamp](https://www.datacamp.com/blog/grok-bot)). 9to5Mac called Android "coming soon".
  - The current docs list Android and iPad, so support was added after launch.
  - The 1.0 post says Microsoft Teams is supported, but the chat docs do not mention Teams ([docs chat](https://docs.x.ai/grok-bot/chat-and-collaboration)).
- The iPhone App Store listing is "Grok Bot", published by X Corp (app ID 6794501026). This comes from a search result and was not opened directly.
- Current pricing on x.ai/bot, billed monthly:
  - Premium, $30/mo: the Bot's own computer, sign-ins to your tools, scheduled routines and included weekly usage.
  - Super, $100/mo: 3.5x Premium usage and priority model access at peak times.
  - Ultra, $200/mo: 12x Premium usage and earliest access to products and models.
  - Enterprise/Teams: contact sales.
  - Usage beyond the weekly allowance is "billed based on token cost".
  - Source: [x.ai/bot](https://x.ai/bot)
- Usage pool and plan rules:
  - Grok Bot is included in X Subscription Premium, Super and Ultra, including team seats. It is not in Plus or Free.
  - It draws from the same weekly pool as Cursor and the Grok apps, with prepaid credit for overage.
  - On legacy Cursor plans, Pro, Pro+ and Ultra are included, with on-demand overage.
  - A linked SuperGrok or X Premium+ plan does not stack with a Cursor plan. Grok Bot uses whichever gives more usage.
  - With on-demand usage off, Grok Bot pauses when the weekly limit runs out and resumes at reset.
  - Source: [docs FAQ](https://docs.x.ai/grok-bot/faq)
- Pricing conflict: at the August beta, Constellation reported Grok Bot "starts at $120 a month" ([Constellation](https://www.constellationr.com/insights/news/spacexai-launches-grok-bot-work-assistant)). That does not match the current $30/$100/$200 tiers ([x.ai/bot](https://x.ai/bot)).
- In-app purchase rules:
  - The app sells monthly individual plans only, through the App Store or Google Play.
  - Yearly, Teams and Enterprise plans are bought on cursor.com.
  - There is a "usage limit reset" that restores weekly usage early.
  - Source: [docs mobile](https://docs.x.ai/grok-bot/mobile)
- Free trial: a 7-day usage credit measured in agent steps and tokens. It never converts to a paid plan, except that an App Store trial started on iOS does convert. — [docs FAQ](https://docs.x.ai/grok-bot/faq)

### Inferences
- Grok Bot is effectively Cursor's background-agent infrastructure repackaged for knowledge work under xAI branding. Account, billing, SSO and privacy all follow Cursor's settings.
- The pricing change from $120+ in the beta to $30/$100/$200 suggests a move to the unified "X Subscription" between August and November 2026. No source explicitly documents the change.

### Gaps
- I could not open the App Store listing directly, so ratings, size and "what's new" are unknown.
- No official changelog was read: x.ai/changelog/bot returned HTTP 403.
- No official source states the date of the $120 to $30 pricing change.

## 2. How does it create, run and orchestrate Bots? Sub-agents, scheduled tasks, automations

### Takeaway
Grok Bot is the closest functional match to HeyChomp's Chomp-plus-specialists model:
- A **primary Bot**, the main contact, checks in on its own and coordinates specialist Bots.
- Bots hand work to each other through asynchronous messages and can work together in group chats.
- **Skills** are reusable instructions, which can be learned by demonstration.
- **Routines** are runs owned by one Bot and started by a schedule or an event, such as Slack, GitHub, Linear, Sentry, PagerDuty, email or a webhook.
- Routines run 24/7 in the cloud.

### Cited Findings
**Bots and the primary Bot**
- The primary Bot is the "main point of contact. It checks in on its own and coordinates your other Bots." You can replace it, but a Team Bot cannot be primary. — [docs bots](https://docs.x.ai/grok-bot/bots)
- The primary Bot can pass work to a specialist, for example an expense task to the expenses Bot. You can ask it to create new single-purpose Bots, and it can set up several at once. — [docs how it works](https://docs.x.ai/grok-bot/how-grok-bot-works)
- Creating a Bot:
  - Enter a name, then pick a shape and color or a generated or uploaded picture.
  - Give the job, sources and approval limits in the first message and ask the Bot to remember them.
  - Personal Bots have no settings page. You change their behavior in chat.
  - Existing Bots can propose new focused Bots. The docs advise keeping the roster small.
  - Source: [docs bots](https://docs.x.ai/grok-bot/bots)
- A Bot is one persistent named agent, not a separate machine, container or model instance. — [docs bots](https://docs.x.ai/grok-bot/bots) (via search excerpt)
- Duplicating a Bot is iPhone only. The copy keeps the profile, settings, skills, routines and avatar, but not history or memory. — [docs bots](https://docs.x.ai/grok-bot/bots)
- Sharing a Bot as a template:
  - A public or team-only link exposes the Bot's identity, description, skills and routines.
  - Recipients get a separate copy with no logins or history.
  - A marketplace exists at x.ai/bot/marketplace. Examples include "Overheard" (a weekday mention digest), "Tradbot" (drafts replies to forms, bills and RSVPs from email and calendar) and "Pitch Deck Coach".
  - Sources: [docs bots](https://docs.x.ai/grok-bot/bots); [docs overview](https://docs.x.ai/grok-bot/overview)
- Team Bots are one shared Bot for a whole team. The owner or a Manager approves what it learns for the team. — [docs bots](https://docs.x.ai/grok-bot/bots)

**Multi-Bot coordination**
- Group chats hold 2 to 6 Bots:
  - Bots decide who responds, or you direct a message with @.
  - Bots reply in their own chats unless told to reply in the group.
  - Approval cards, login requests and drafts do not appear in groups.
  - Source: [docs chat](https://docs.x.ai/grok-bot/chat-and-collaboration)
- Handoffs between Bots:
  - A Bot can send an asynchronous message to another Bot, and the handoff is visible to you.
  - The docs recommend one owner per stage, because parallel handoffs create duplicate work.
  - There is no switch to stop handoffs. You have to tell the Bots not to message each other.
  - Source: [docs chat](https://docs.x.ai/grok-bot/chat-and-collaboration)
- Press coverage describes running several Bots in parallel "under a manager", using specialists, and grouping Bots to coordinate on their own. — [Constellation](https://www.constellationr.com/insights/news/spacexai-launches-grok-bot-work-assistant)
- SpaceXAI reportedly uses an internal "chief of staff" Bot that coordinates specialists. This is company-reported. — [DataCamp](https://www.datacamp.com/blog/grok-bot)
- Bots can hand coding work to Cursor Cloud Agents and attach the results. — [docs how it works](https://docs.x.ai/grok-bot/how-grok-bot-works)
- Proactivity: in 1.0, Bots "recognize work that needs to be done and offer to take it on" and follow up on unfinished tasks. — [x.ai/news/grok-bot-1-0](https://x.ai/news/grok-bot-1-0)

**Skills**
- A skill is a reusable instruction set with steps, decision rules, expected output and safety boundaries. — [docs skills/routines](https://docs.x.ai/grok-bot/skills-routines-and-automations)
- Skills are shared across all of a user's Bots as a private library. On teams, a skill can be Bot-specific, and skills can be published to the team.
- Skills are invoked by name or with @.
- Teach by demonstration:
  - The user records a browser workflow of up to 10 minutes, without microphone audio.
  - The Bot generates a draft skill that the user reviews and tests.
  - The feature was rolled out gradually.

**Routines**
- A routine is one workflow owned by one Bot and started by a schedule or an event. Deleting the Bot deletes its routines.
- Triggers:
  - Plain-language schedules, such as weekday mornings or every few hours.
  - Slack events: a Bot mention, a phrase, a reaction or any message, in one channel or all of Slack.
  - GitHub, Linear, Sentry and PagerDuty events.
  - Email sent to the Bot's own address.
  - Webhooks: POST with a Bearer key. A 200 response means the run started, not that it finished.
  - Only new activity triggers a run. Events before the trigger existed do not.
- Management:
  - Controls are Pause/Resume, Test, Edit and Delete.
  - The phone shows run history: Running, Succeeded, Failed or No runs yet.
  - Time zone is set per Bot.
  - After a long absence, Grok Bot may ask whether to keep routines running and pause them if there is no answer.
- Limits:
  - Up to 50 routines per Bot.
  - The 20 most recent runs are kept per routine.
  - Runs must be at least 5 minutes apart.
  - 300 runs per hour per user and 200 per routine. Over the cap, runs fail with "Automation run rate limit exceeded".
  - Some runs fail on a platform-wide limit and are not retried automatically.
- Every run consumes usage, including test runs.
- Source for skills and routines: [docs skills/routines](https://docs.x.ai/grok-bot/skills-routines-and-automations)

### Inferences
- The topology is a coordinator plus specialists plus a peer message bus, close to HeyChomp's Chomp plus Rita/Ada/Gantt/Elinor/Toni.
- Two design choices worth copying:
  - Routines belong to a single Bot.
  - Skills are shared across Bots, while memory is per Bot.
- Two weaknesses worth avoiding:
  - There is no hard control over Bot-to-Bot messaging.
  - Without strict stage ownership, work gets duplicated.

### Gaps
- There is no documentation of how the primary Bot decides when to delegate, or of how a handoff is represented internally.
- The 1.0 announcement does not detail the proactivity mechanism, such as which signals start a proactive offer.

## 3. Models: which ones, and can it switch or fall back while keeping context?

### Takeaway
Grok Bot hides the model completely. There is no model picker. The system routes each request to whichever model it judges best, which may be a SpaceXSI model or a third-party provider. The choice can change from request to request, the user cannot steer it, and the UI does not show which model was used. This is automatic model routing with continuous context from the user's point of view. How context survives a model switch is not documented.

### Cited Findings
- "No model picker": Grok Bot chooses the model most likely to give the best result per task, and the choice can change from one request to the next. — [docs FAQ](https://docs.x.ai/grok-bot/faq)
- Models may be first-party SpaceXSI models or third-party providers on the sub-processor list. — [docs FAQ](https://docs.x.ai/grok-bot/faq)
- Grok Bot does not show which model handled a request. Usage is reported as "Grok Bot usage" only. — [docs FAQ](https://docs.x.ai/grok-bot/faq)
- You cannot switch models or force routing to or away from a model. A team's Cursor model allowlist or blocklist does not apply to Grok Bot. — [docs FAQ](https://docs.x.ai/grok-bot/faq)
- The Super and Ultra tiers promise "priority model access at peak times" and "earliest access to all products & models". — [x.ai/bot](https://x.ai/bot)
- The press did not know which model powered the beta ([Constellation](https://www.constellationr.com/insights/news/spacexai-launches-grok-bot-work-assistant); [Reworked](https://www.reworked.co/collaboration-productivity/xai-launches-grok-bot-ai-agents-in-beta/)).
- Grok 4.6 was released around 12 Aug 2026, right after the Grok Bot debut. It has the same focus on long-running agent work and was co-developed with Cursor. — [DataCamp](https://www.datacamp.com/blog/grok-bot); [Reworked](https://www.reworked.co/collaboration-productivity/xai-launches-grok-bot-ai-agents-in-beta/)

### Inferences
- Context is probably held at the Bot level rather than the model level. Persistent per-Bot memory, the dated work log and the conversation transcript live outside any one model, so the router can switch models without the user noticing. This is a reasonable reading of the docs, not a documented mechanism.
- For HeyChomp, this suggests keeping each agent's state model-agnostic, so that fallback is invisible to the user.

### Gaps
- An unverified claim says Grok Bot "turns Grok 4.6 into named agents". It comes from a MindStudio summary seen only in search results, and the official docs do not confirm it.
- No documentation covers context window size, compaction or the fallback chain.

## 4. What can it control or connect to?

### Takeaway
Grok Bot reaches services in three layers:
1. Connectors and plugins: Google, Microsoft, Slack, Notion, GitHub, Stripe and more, plus custom MCP servers.
2. A shared cloud computer with a browser and terminal, for apps that have no API.
3. Optionally, approved commands on the user's own Mac or Windows machine, and on mobile, phone tools such as calendar, contacts, location, alarms, Reminders and HomeKit.

### Cited Findings
- **Cloud computer**
  - One persistent cloud computer per user, with a browser, command line and filesystem. Shared files live in /workspace.
  - Each Bot gets its own screen, so several can work in parallel, but each Bot runs one computer-use task at a time.
  - Some updates replace the whole computer and remove installed apps and packages.
  - Sources: [docs computer & apps](https://docs.x.ai/grok-bot/computer-and-apps); [docs how it works](https://docs.x.ai/grok-bot/how-grok-bot-works)
- **Watching and taking over**
  - You can watch any Bot's screen live.
  - You can take control for SSO, passkeys, CAPTCHAs, two-factor codes or bank card verification, then hand back with "I'm done".
  - Sources: [docs mobile](https://docs.x.ai/grok-bot/mobile); [docs approvals](https://docs.x.ai/grok-bot/approvals-security-and-privacy)
- **Named connectors**
  - Google: Gmail, Calendar, Drive, Docs, Sheets and BigQuery.
  - Microsoft: Outlook, Outlook Calendar, OneDrive, Teams, SharePoint and Power BI.
  - Others: Slack, Notion, Stripe, X, Asana, Vanta, Shop Pay, Databricks Genie, 1Password, Linear, Adapter, Robinhood, Intercom and Postiz.
  - The built-in Email app gives a Bot its own address.
  - Source: [docs computer & apps](https://docs.x.ai/grok-bot/computer-and-apps)
  - Reworked counted a 220-plugin catalog, none installed by default, and noted that HR and ITSM apps were missing in August. — [Reworked](https://www.reworked.co/collaboration-productivity/xai-launches-grok-bot-ai-agents-in-beta/)
  - The 1.0 release improved the Gmail, Google Calendar and GitHub connections. — [x.ai/news/grok-bot-1-0](https://x.ai/news/grok-bot-1-0)
- **Custom MCP**
  - A custom connector can be a remote HTTPS server (with headers and OAuth) or a local command.
  - Bots can add MCP servers themselves. Servers on private networks need approval.
  - A team policy can block MCP servers.
  - Source: [docs computer & apps](https://docs.x.ai/grok-bot/computer-and-apps)
  - If an app is missing, a helper ("tinkabot") can build an MCP server from an API. — [docs how it works](https://docs.x.ai/grok-bot/how-grok-bot-works)
- **Credentials**
  - App sign-ins stay on Cursor's servers. "Bots never receive them". — [docs how it works](https://docs.x.ai/grok-bot/how-grok-bot-works)
  - OAuth tokens are held by Cursor's connector backend. — [docs computer & apps](https://docs.x.ai/grok-bot/computer-and-apps)
- **Local computer**
  - Bots can run commands on your Mac or Windows machine only if you enable it.
  - The options are Ask every time (the default), Always allow and Never allow. Admins can cap the setting.
  - Mouse and keyboard desktop control of the Mac is not described.
  - Sources: [docs computer & apps](https://docs.x.ai/grok-bot/computer-and-apps); [docs approvals](https://docs.x.ai/grok-bot/approvals-security-and-privacy)
- **Phone tools**
  - While the app is open, a Bot can use the phone's calendar, contacts, location and alarms/timers.
  - On iPhone it can also use Reminders and Apple Home.
  - Each tool needs OS permission, and approvals can show "Allow once / Deny" cards.
  - Source: [docs mobile](https://docs.x.ai/grok-bot/mobile)
- **Payments**
  - Bots can pay with a card saved in Vault, a card entered in a Secure Form, or a wallet (Link, X Money or Shop Pay).
  - Vault cards fill in at checkout without per-payment approval.
  - Sources: [docs computer & apps](https://docs.x.ai/grok-bot/computer-and-apps); [docs approvals](https://docs.x.ai/grok-bot/approvals-security-and-privacy)
- **Meetings and phone calls**
  - Bots join Google Meet, Zoom and Teams calls and take part through chat.
  - Meetings are available on Team, Enterprise and Ultra plans.
  - Sources: [x.ai/bot](https://x.ai/bot); [x.ai/news/grok-bot-1-0](https://x.ai/news/grok-bot-1-0)
  - Bots can phone US businesses for you, and you can take over a live call. — [docs chat](https://docs.x.ai/grok-bot/chat-and-collaboration)
- **Email limits**
  - Up to 50 recipients and 10 attachments of 10 MB each, 25 MB total.
  - One address per account, which cannot be renamed. — [docs computer & apps](https://docs.x.ai/grok-bot/computer-and-apps)

### Inferences
- The "own cloud computer" is the main architectural difference from HeyChomp, which runs locally on the Mac. HeyChomp's equivalent is Chomp owning the Mac tools.
- The phone-tools model, where native capabilities are exposed only while the app is open and only with per-tool permission, is a direct pattern for HeyChomp's Apple integrations.

### Gaps
- The specs of the cloud computer are not documented: OS, browser and disk size.
- No public developer API for Grok Bot is documented.

## 5. Memory, context, voice, widgets, notifications and other headline features

### Takeaway
- **Memory** is per Bot and decided by the Bot itself: preferences, rules and a dated work log. A small set of personal facts (name, time zone) is shared across all Bots, and memory is managed through chat rather than a UI.
- **Voice** covers live voice chat with one Bot, voice-memo replies, dictation and Siri/Shortcuts actions.
- **Notifications** are per-Bot switches on mobile and desktop.
- **Widgets:** I found no evidence of home-screen widgets. Live Activities exist for dictation and voice chat.

### Cited Findings
- **Memory**
  - Each Bot keeps preferences, rules, facts about you and a dated work log.
  - The Bot decides what to save, sometimes without saying so.
  - What a Bot saves in one chat applies across all of that Bot's chats.
  - A few personal facts are shared across Bots.
  - Source: [docs bots](https://docs.x.ai/grok-bot/bots); [docs how it works](https://docs.x.ai/grok-bot/how-grok-bot-works)
- **Managing memory**
  - There is no memory screen for personal Bots. You ask the Bot what it remembers and tell it to correct or forget things.
  - Resetting a conversation keeps memory. Deleting a Bot deletes its memory.
  - You can import memory from another assistant through Settings → General → Import. It goes to the primary Bot.
  - Source: [docs bots](https://docs.x.ai/grok-bot/bots)
- **Memory caveats**
  - Memory is "not authoritative". For important decisions, the Bot should re-check current data.
  - Logins and cards belong in Vault, not memory.
  - Source: [docs bots](https://docs.x.ai/grok-bot/bots)
- A Cursor employee described three memory layers: user, Bot and shared project. The official docs do not confirm this. — [DataCamp](https://www.datacamp.com/blog/grok-bot)
- **Group chats**
  - Your Bot can draw on your private chat.
  - Anything it says in a group is visible to the group.
  - Source: [docs bots](https://docs.x.ai/grok-bot/bots)
- **Voice**
  - Live voice chat with a single Bot on desktop and phone, one call at a time and not in groups.
  - You can change the voice, speed and language. The call can show a transcript.
  - Bots can reply with voice memos. Dictation uses Cmd/Ctrl+D.
  - Source: [docs chat](https://docs.x.ai/grok-bot/chat-and-collaboration)
  - The Bot can use earlier calls and recent chat as context. — [docs bots](https://docs.x.ai/grok-bot/bots)
- **iOS integration**
  - Siri, Spotlight and Shortcuts actions: List Bots, Send Message, Start Dictation and Start Voice Chat.
  - Live Activities for dictation and voice chat. The Action Button can start voice chat.
  - A share sheet sends content to a Bot.
  - Each Bot has a Library of its pages, images, videos, files and links.
  - Source: [docs mobile](https://docs.x.ai/grok-bot/mobile)
- **Widgets:** not mentioned in the mobile docs. — [docs mobile](https://docs.x.ai/grok-bot/mobile)
- **Notifications**
  - Alerts for results, questions and approval requests, switchable per Bot or for all Bots.
  - While you use the desktop app, notifications go to desktop instead of the phone.
  - Group chats have no notifications switch.
  - Sources: [docs mobile](https://docs.x.ai/grok-bot/mobile); [docs chat](https://docs.x.ai/grok-bot/chat-and-collaboration)
- **Approvals as a feature**
  - Bots draft first and return only when a human decision is needed.
  - In 1.0, "Smarter approvals" reduce unnecessary prompts.
  - Sources: [docs overview](https://docs.x.ai/grok-bot/overview); [x.ai/news/grok-bot-1-0](https://x.ai/news/grok-bot-1-0)

### Inferences
- Per-agent memory plus a small shared profile maps naturally onto HeyChomp's split between Chomp and its specialists. The explicit warning that memory is "not authoritative" is a good UX pattern to copy.
- The single active voice call is a useful precedent: voice talks to one agent at a time, even inside a multi-agent system.

### Gaps
- No official source confirms home-screen widgets, a menu-bar presence or a "dynamic island" style always-on UI on macOS.
- The notification channels beyond push are not detailed.

## 6. Limits and privacy

### Takeaway
- All Bots share one cloud computer, along with its logins, files and Vault. The docs state plainly that separate Bots are not a security boundary.
- Safety relies on Auto Review, which is on by default and model-based, plus up to 20 Allow and 20 Ask-first custom rules, plus admin locks.
- Grok Bot requires cloud data storage, so Cursor's legacy Privacy Mode is not supported.
- There is no built-in audit log, and a Grok Bot-specific spend cap was missing at launch.

### Cited Findings
- **Isolation**
  - All Bots share one computer, its browser sign-ins and Vault access.
  - "Separate Bots are not a security boundary."
  - For clients whose data must stay separate, the advice is a separate account per client.
  - Sources: [docs approvals](https://docs.x.ai/grok-bot/approvals-security-and-privacy); [DataCamp](https://www.datacamp.com/blog/grok-bot)
- **Auto Review**
  - On by default. It checks commands, app use and computer actions.
  - Approval cards offer Allow once, Always allow (which saves a rule) or Deny.
  - Cards from background work, such as routines, expire after 30 minutes.
  - Custom rules: up to 20 Allow and 20 Ask-first rules of 1,000 characters each. Ask-first wins over Allow.
  - Admins can lock Auto Review on, and team rules override personal ones.
  - Source: [docs approvals](https://docs.x.ai/grok-bot/approvals-security-and-privacy)
- **Prompt injection:** only the user's own messages count as instructions. Auto Review reduces, but does not remove, the risk from harmful content. — [docs how it works](https://docs.x.ai/grok-bot/how-grok-bot-works)
- **Email:** messages from routines or unrequested work stay as drafts until you press Send. Forwards and attachments that Auto Review cannot fully read always need approval. — [docs approvals](https://docs.x.ai/grok-bot/approvals-security-and-privacy)
- **Secrets:** handled through a masked secret card that is excluded from the transcript and hidden from the model. Vault logins are filled in without the model seeing them. — [docs approvals](https://docs.x.ai/grok-bot/approvals-security-and-privacy)
- **Privacy and retention**
  - Grok Bot uses Cursor's authentication and data settings, and training opt-out follows those Cursor settings.
  - "Legacy Privacy Mode is not supported."
  - Retention follows Cursor's terms.
  - Deleting a Bot does not delete files or sessions on the shared computer.
  - Source: [docs approvals](https://docs.x.ai/grok-bot/approvals-security-and-privacy)
- Marketing claims cloud computers are "encrypted in transit and at rest", with training opt-out and enterprise controls (DLP, certificates, proxies and network policy). — [x.ai/bot](https://x.ai/bot)
- Cursor reports SOC 2 Type II, GDPR compliance and annual penetration tests. It does not yet hold ISO 27001 or ISO 42001. — [Reworked](https://www.reworked.co/collaboration-productivity/xai-launches-grok-bot-ai-agents-in-beta/)
- **Governance gaps:** the docs describe no built-in audit log and recommend keeping your own action log ([docs approvals](https://docs.x.ai/grok-bot/approvals-security-and-privacy)). At launch, a Grok Bot-specific spend cap was "not yet available" and an audit view was planned ([DataCamp](https://www.datacamp.com/blog/grok-bot)).
- **Usage limits**
  - A weekly usage pool, with token-billed overage or a pause until the reset.
  - A spending cap does not stop a task already running.
  - Every Bot reply counts toward usage, including Bot-to-Bot messages.
  - Sources: [docs FAQ](https://docs.x.ai/grok-bot/faq); [docs chat](https://docs.x.ai/grok-bot/chat-and-collaboration)
- **Critical views**
  - Long, messy workflows are unproven, and errors may compound across Bots.
  - One machine holds email, CRM and finance logins.
  - The docs are inconsistent: "a computer of its own" in one place, a shared machine in another.
  - Source: [DataCamp](https://www.datacamp.com/blog/grok-bot)
  - The consumer Grok app's content-safety controversies raise reputational questions for enterprise buyers. — [Reworked](https://www.reworked.co/collaboration-productivity/xai-launches-grok-bot-ai-agents-in-beta/)

### Inferences
- HeyChomp's local-first design, where data stays on the Mac, is a real privacy differentiator from Grok Bot's mandatory cloud storage.
- HeyChomp could give each agent a scoped credential and tool boundary, which Grok Bot explicitly lacks. For example, Elinor's finance access would not be visible to Toni.
- Bot-to-Bot messages cost usage in Grok Bot. HeyChomp's orchestration needs similar cost awareness, such as limiting chatter between agents.

### Gaps
- I found no documentation of encryption specifics or data-retention durations. These are deferred to Cursor's policies, which I did not review.
- I found no independent, hands-on review that tests reliability. The press pieces are launch coverage and company-reported examples.
