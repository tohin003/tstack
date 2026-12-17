# The guide: one row per skill

Read by `skill-guide`. A table row is: name, what it does, when to use it, price (1 to 3). The pstack
rows are in `~/.agents/modules/pstack/SKILLS.md`, in the same form.

## Moments

Printed at session start, only for skills that wait for the user in that account.

- The wish is vague, or a big build is about to start → `sharpen`, `in-your-own-words`
- You are about to change code you do not know → `how`
- Something looks strange and is about to be removed → `why`
- A new feature whose shape is expensive to change later → `architect`
- One important design with no clear answer → `arena`
- A question that needs a very wide search → `swarm`
- Two fixes for the same problem failed → `principle-attack-the-premise`
- The project has no script that uses the app like a user → `create-verification-skill`
- That script fails although the app works → `maintain-verification-skill`
- A change to money, data or access is about to ship → `interrogate`
- Payments, retries or concurrency that tests cannot settle → `create-formal-verification-skill`
- A speed number is about to be reported → `benchmark-checklist`
- A text that other people will read → `unslop`, `technical-writing`
- The diff is full of comments before a pull request → `no-comments`
- An instruction file is over its limit → `no-prose`
- The user corrected the same thing twice in a project → `correct`
- A project is worked on often and has no AGENTS.md → `agent-project-setup`
- A long run starts and the user will be away → `figure-it-out`, `show-me-your-work`
- The user comes back to a long chat, or finds an answer too technical → `ketchup`, `bro`
- A link to a social site that normal web tools cannot read → `agent-reach`

## tstack's own

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `skill-guide` | Knows every skill here and says when one would help | You wonder if there is a skill for this | 1 |
| `handoff` | Keeps one note per branch that says where the work stands | Before switching account, or when usage is low | 1 |
| `agent-retro` | Turns waiting lessons into lasting rules | Five or more lessons wait | 2 |
| `agent-project-setup` | Gives a project its own rules, guides and checks | Once, in a project you work on often | 2 |

## Installed on this machine

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `agent-desktop` | Uses desktop apps: clicks, types, reads the screen | A task needs a real app window | 2 |
| `agent-desktop-macos` | The Mac part of `agent-desktop`: permissions and fixes | `agent-desktop` fails on a Mac | 1 |
| `agent-reach` | Reads posts, comments and subtitles from social sites. Never posts | Normal web tools cannot read the link | 2 |
| `instagram-reel` | Watches a reel: pictures, speech as text, caption | You paste an Instagram link | 2 |
| `code-review-graph` | Answers who calls what in a codebase | Before a change that many files use | 1 |
| `next-browser` | Looks inside a running Next.js app | Debugging a Next.js page | 2 |
| `taste-skill` | Rules for interfaces that do not look generated | Building a user interface | 1 |
| `ponytail` | The smallest change that fully solves the task | Every coding task | 1 |
| `ponytail-review` | Reviews one change for logic, safety and size | Before you keep a change | 2 |
| `ponytail-audit` | Reviews a whole repository | Once in a while for each project | 2 |
| `ponytail-debt` | Lists the shortcuts left in the code | Planning a cleanup | 1 |
| `ponytail-gain` | Shows what ponytail saved in its benchmark | You are curious | 1 |
| `ponytail-help` | A short help page for ponytail | You forgot its commands | 1 |

## From claude.ai

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `docs` | Writes a shared document on claude.ai | A document others will read or edit | 2 |
| `docx` | Reads and writes Word files | A `.docx` is named | 2 |
| `pdf` | Reads, joins, splits and fills PDF files | A `.pdf` is named | 2 |
| `pptx` | Reads and writes PowerPoint files | A `.pptx` is named | 2 |
| `xlsx` | Reads and writes spreadsheets | A spreadsheet file is the input or the result | 2 |
| `google-workspace` | Changes Google Docs, Sheets and Slides | The file lives in Google Drive | 2 |
| `deep-research` | Researches a topic with several agents and writes a report | A question that needs many sources | 3 |
| `skill-creator` | Makes, improves and tests a skill | You want a new skill | 2 |
| `built-in-browser` | How to use the browser inside the Claude app | Browser work in the Claude app | 1 |
| `chrome-browser` | How to use Claude in your own Chrome | Browser work with your own sign-ins | 1 |
| `computer-use` | How to control the screen from the Claude app | A desktop app, inside the Claude app | 1 |
| `iphone-widget-builder` | Makes a Claude widget for an iPhone | You want an iPhone widget | 2 |
| `android-widget-builder` | Makes a Claude widget for Android | You want an Android widget | 2 |
| `morning` | Makes your morning brief | You ask for your morning brief | 2 |
| `import-memory` | Brings memories over from another AI assistant | Once, when you move over | 1 |

## Only in Codex

| Skill | What it does | Use it when | Price |
|---|---|---|---|
| `babysit` | Watches a pull request and fixes failing checks and simple comments | After you open a pull request | 2 |
| `fix-ci` | Finds why a pull request's checks fail and fixes it | A check is red | 2 |
| `fix-merge-conflicts` | Solves merge conflicts, then runs build and tests | Git reports conflicts | 2 |
| `get-pr-comments` | Collects and sums up the review comments | Many comments wait on a pull request | 1 |
| `make-pr-easy-to-review` | Cleans commits and the description, not the code | Before you ask a person to review | 2 |
| `ponytail-task-to-pr` | Takes a task to a pull request with up to 10 review rounds | Rarely: it goes against the one-review rule | 3 |
| `deslop` | Removes the marks of generated code | Before a pull request | 1 |
| `thermo-nuclear-review` | A very strict check for bugs and security holes | A risky branch, instead of the one review | 2 |
| `thermo-nuclear-code-quality-review` | A very strict check of structure and file size | Code that became hard to change | 2 |
| `thermos` | Runs both strict reviews with several agents | Rarely: before a very risky release | 3 |
| `what-did-i-get-done` | Sums up your commits over a time you choose | A weekly update | 1 |
| `presentations` | Reads and makes slide decks | A slide file is named | 2 |
| `spreadsheets` | Reads and makes spreadsheets | A spreadsheet file is named | 2 |
| `excel-live-control` | Works in an Excel window that is open | You are in Excel | 2 |
