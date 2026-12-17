# pstack in tstack

pstack is Lauren Tan's set of agent skills (she is "poteto" on GitHub and X). tstack installs her
own build of it and changes one line in six of its skills: `disable-model-invocation` (see "Finding
it"). This file says where it comes from, how that was checked, what her
workflow is in her own words, and where each part of it lives in tstack.

## Where it comes from

- The original is `github.com/cursor/plugins`, folder `pstack/`. Its manifest names Lauren Tan as
  the author, and 173 of the 179 commits that touch the folder come from her account `poteto`
  (counted 2026-12-07).
- The same repository publishes a Claude Code build in `harness/pstack/claude-code`. Its script
  `scripts/generate-pstack-harness-trees.mjs` generates the build from her skills, and the
  repository's own Claude Code marketplace (`cursor-plugins`) lists it. Of the 628 files the two
  share, 603 are the same byte for byte. Of the 25 that differ, 23 are skills that gain one line
  sending Claude Code to the adapter `docs/harness/claude-code.md`, which maps Cursor's tool, model
  and path names; the other two are the README and one guide page. The build leaves out only
  Cursor's manifest, the `assets/` folder and the `automations/` pack.
- tstack installs that build in every Claude Code profile as `pstack@cursor-plugins`, held at the
  commit in `module.json` (version 0.15.51).
- Codex has no build from her. Codex profiles keep the community port
  `michael-denyer/pstack-claude`. It is a port and not a copy. Against the version it was made from
  (0.15.48), 407 of the 516 shared files are identical, `poteto-mode/SKILL.md` differs in 48 of 110
  lines, the bug-fix playbook in about half, and it adds ten skills taken from other Cursor plugins
  and a routing hook. Take that entry out of `module.json` to run Codex without it.

To check again, and before moving to a newer commit:

```bash
git clone --depth 1 --filter=blob:none --sparse https://github.com/cursor/plugins /tmp/cp
git -C /tmp/cp sparse-checkout set pstack harness
diff -rq /tmp/cp/pstack/skills /tmp/cp/harness/pstack/claude-code/skills        # original against her Claude Code build
diff -rq /tmp/cp/harness/pstack/claude-code <profile>/plugins/cache/cursor-plugins/pstack/<version>   # her build against what is installed: only SKILL.md files differ, in their disable-model-invocation line
gh api --paginate "repos/cursor/plugins/commits?path=pstack&per_page=100" --jq '.[].author.login' | sort | uniq -c
```

## How tstack runs it

- **Finding it.** Her build marks every skill but `setup-pstack` with
  `disable-model-invocation: true`, so only a slash command (`/pstack:poteto-mode`) could start
  one. tstack sets that line to false for the six names in `model-started.txt`, so the agent can
  start those through the Skill tool when a task fits, and leaves the other 53 to the user. All 59
  together cost every session about 12,000 characters of descriptions, and the big ones start panels
  of agents. `skill-flags` writes the flags into each Claude Code profile's installed copy; `setup
  apply` and every session start run it, so a plugin update is put right by itself.
  The session-start note (`session-note.sh`) prints the installed folder. She types `/poteto-mode`
  at the start of a task. In tstack the user decides that too: the agreement's own seven steps are
  the everyday way, and her full workflow is for a task the user wants run that way.
- **Models.** pstack reads `rules/pstack-models.md` in the profile. tstack links that name to
  `models.pinned.md` (or `models.inherit.md` for an account with one model). The sheet keeps the
  agreement's tiers. Her own defaults are `opus xhigh` for code, prose and judgment, `opus high`
  for mechanical edits, and a panel of Fable, Opus and Gemini; raise the lines in the sheet to get
  closer to them. Do not run `/pstack:setup-pstack`: from any account it writes
  `~/.claude/rules/pstack-models.md`, which here is a link to the sheet three accounts share.
- **Other accounts.** `~/.claude` is also the project `.claude` folder of every session started
  under the home folder, so a file in its `rules/` folder can load in another account's session.
  Every profile but the default one therefore excludes `~/.claude/rules/pstack-models.md`
  (`claudeMdExcludes`) and reads only its own link.
- **Workers.** Inside a playbook the delegate is her `pstack:poteto-agent`, on the model its role
  has in the sheet. Outside a playbook the lead uses tstack's roles. The independent review of an
  ordinary diff is always tstack's `reviewer`.
- **Steps that need Cursor.** Her skills name `/deslop`, `control-ui` and `control-cli` from the
  `cursor-team-kit` plugin, Bugbot and Cursor Automations. None is published for Claude Code. Her
  adapter says to skip such a step with one line in the reply, and tstack leaves it at that.

## Her workflow, in her words

The quotes from talks and interviews come from transcripts made by a machine from the audio, so a
word may be off. "Where" names the part of tstack that carries the practice.

| Practice | Her words | Where |
|---|---|---|
| Verification comes first | "the most important skill you should have in your toolbox when you work with agents is verification" [S3]. "most of my token usage goes to verification" [S2] | `verify`, the stop gate, step 4, the `verifier` role |
| Review the evidence, not the prose | "our code review process has now really shrunk into looking at verification artifacts instead. So things like videos, screenshots, diagrams, formal verification." [S2] | step 4, the lead's sheet |
| A correction becomes a check | "whenever you're correcting your agent, think about how you can make that a deterministic check instead of adding another line to your rules or your [agents.md]" [S2] | "Getting better", `agent-retro`, guard rules, `.agents/checks` |
| Keep the code clean, agents copy it | workarounds and deprecated code are "likely to be just copied by the next agent since it looks like the established pattern in your codebase" [S2] | the builder and reviewer roles |
| Ban what agents do badly | on one React hook: "our solution has been to just ban it in product code" [S2] | a project's lint rules and `.agents/guard.json` |
| Almost no comments | "we decided to just ban 99% of comments uh because they go stale easily" [S2] | the builder roles; her `no-comments` skill |
| Trust one agent before many | "Trying to parallelize agents you don't trust yet is a huge waste of tokens and introduces more slop into your codebase." [S1] | the lead's sheet |
| Scripts for the mechanical part | "I try to extract out the deterministic parts and turn that into code and just leave only the parts that actually require judgment to the agent." [S4] | the lead's sheet, the builder role |
| Models check each other | "Opus for the frontend, Codex for systems", and "multi-model adversarial review" [S1] | her `interrogate` and `arena` panels, the lead's sheet |
| Small changes | "I do encourage my agents to split up their work into multiple PRs." [S3] | the lead's sheet |
| A coordinator that only delegates | "coordinator agents are really good at sort of delegating and not doing work of their own" [S4] | the advisor and its gate, the `coordinator` role |
| Code before plans | "personally, i don't believe in planning. the best spec is code." [R] | step 2, her prototype playbook |
| No useless tests | "one of my pet peeves of agents is like all of the useless tests that they write." [S4] | the builder roles |
| How to brief | "Give the agent a goal and a way to check it, in your own words" [R, guide] | step 3, the lead's sheet |

On "everyone's code is slop except mine": that is the title of her talk [S2]. In it she does not
claim her own code is free of slop. Her answer is "not blind trust, but investing in your agents
environment so you can trust that your agents are going to do the right thing." Her README says
"there's a growing sense that ai writes too much slop code. i agree." She also tells people not to
copy her blindly and to make their own version [S3].

## Where tstack differs, on purpose

- **Review.** Her playbooks hand each fix round to a fresh agent and loop until the reviewer is
  satisfied. Measured here in December 2026, the fixes cost about twice what the reviews did, and
  second reviews still said "fix first" 20 times in 33. So tstack reviews once, on risk, and a
  finding comes back as a failing test.
- **Cost.** She runs Opus at `xhigh` for code, prose and judgment. tstack gives each slice to the
  cheapest worker that can do it well, and sets the effort by how hard the slice is, from `low` up.
- **The top level.** Her rule stops every role at `xhigh`. tstack allows `max` after `xhigh` failed
  its check, or when a wrong answer is costly and no cheap check would catch it.
- **A tree of workers.** Her coordinator delegates and does no work of its own [S4]. tstack's
  `coordinator` role does the same for one large part, but the flat shape stays the default,
  because every agent pays for its whole starting context again and each layer loses detail.
- **Reading diffs.** She samples agents' work and reads verification artifacts ("sampling instead
  of blocking" [S4]). In tstack the lead reads every diff.
- **Evals for skills.** She tests a skill like a unit test for an agent [S3]. tstack's own two
  skills have no evals.

## Sources

Read on 2026-12-07.

- [S1] "How I Use Cursor", her article on X, 2026-05-25. https://x.com/poteto/status/2058975157503570132
- [S2] "All Code Is Slop (Except Mine)", her talk, AI Engineer, 2026-11-14. https://www.youtube.com/watch?v=O_zcc6Xl12g
- [S3] "SpaceX AI Engineer Lauren Tan: Part 1", interview, 2026-10-30. https://www.youtube.com/watch?v=PaPpyQocMww
- [S4] "Lauren Tan Reveals How 30+ AI Agents Ship PRs While You Sleep", interview, 2026-11-23. https://www.youtube.com/watch?v=6hxp0SpGxz8
- [R] The pstack README and guide. https://github.com/cursor/plugins/tree/main/pstack
