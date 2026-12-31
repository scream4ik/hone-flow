# hone-flow

Runs the phases of [hone](https://github.com/scream4ik/claude-hone) one after another in one terminal, each in a fresh
Claude Code session. You describe the task, answer the questions and approve the plan. The script does the rest: it
ends each finished session and starts the next one.

```
requirements → architect → you approve the plan → development
```

hone asks for a new session per phase, so that no phase inherits the context of the one before. By hand that is
`/exit` and the next command, twice per task and for every task you run side by side. hone-flow is one bash script that
does it, with no agent on top and no tokens of its own.

## Requirements

- Claude Code with the hone plugin installed in your project
- git, `jq` and `uuidgen`
- `gh`, optional: for [conflicts of the pull request](#after-the-pull-request) and for
  [development in the cloud](#development-in-the-cloud)
- [Pane](https://runpane.com), optional: there the script types `/exit` for you. In any other terminal you type
  `/exit` when a phase is finished, and the next one starts by itself.

It was written and tested on macOS.

## Install

```sh
git clone https://github.com/scream4ik/hone-flow.git ~/hone-flow
```

Then put it on your `PATH`, for example with an alias in `~/.zshrc`:

```sh
alias hone-flow="$HOME/hone-flow/hone-flow"
```

In Pane, add custom commands with the full path, and pick one when you open a Pane:

| Name | Command |
|------|---------|
| `flow` | `~/hone-flow/hone-flow` |
| `flow arch` | `~/hone-flow/hone-flow architect` |
| `flow cloud` | `~/hone-flow/hone-flow --cloud` |

## Use

Run it in the worktree of the task. Every worktree has its own state, so tasks run side by side.

| Command | What it does |
|---------|--------------|
| `hone-flow` | continues the task of this worktree, or starts a new one with requirements |
| `hone-flow requirements [task]` | starts with requirements |
| `hone-flow architect [task]` | starts with the architect, without requirements (hone's Fast Track) |
| `hone-flow development` | runs a plan that you have approved |
| `hone-flow --new <phase> [task]` | starts the phase in a new session, even when an unfinished one could be resumed |
| `hone-flow --cloud [phase] [task]` | runs development [in the cloud](#development-in-the-cloud) |
| `hone-flow --help` | prints the usage |
| `hone-flow ... -- <flags>` | gives [flags of `claude`](#flags-of-claude) to every session |

`req`, `arch` and `dev` work too. Without a task, the agent asks for it. Quote a task that you give:
`hone-flow arch "fix the sorting of the report"`.

- **Stopped halfway?** Leave a session with `/exit` before its phase is finished, and the flow stops. `hone-flow`
  resumes that session.
- **After development** the session stays open, for changes to the pull request. End it with `/exit` yourself, before
  you remove the worktree: hone's last hook needs it.
- **Another task in the same worktree** starts with `hone-flow requirements` or `hone-flow architect`. Plain
  `hone-flow` would reopen the last development session.

## When a phase counts as finished

The agent writes `plans/flow-phase-done`, as [phase.md](phase.md) tells it to, and then the script checks the result
itself:

| Phase | The agent may finish it when | The script checks |
|-------|------------------------------|-------------------|
| requirements | they are ready, and you accepted the HIGH and MEDIUM assumptions, if there are any | the status in `plans/requirements.md` |
| architect | you approved the plan | `hone check-plan` finds no problems |

That you approved the plan is the agent's reading of your words: the script cannot check it.

In Pane, the script then waits until the agent is idle and types `/exit`, so that hone's `SessionEnd` hook records the
session. It types nothing while the input box holds text. Prompt suggestions are off in these sessions, because on the
screen they look like typed text. When a check fails, or the session is still open after about a minute, the script
leaves the session alone and sends you a Pane notification.

## After the pull request

While the development session is open in Pane, the script looks at the pull request of the branch once a minute, with
`gh`:

- **It has conflicts with its base branch**, say because you merged another one: the script types a request to resolve
  them into the session, once the agent is idle and the input box is empty. You get a notification when GitHub sees no
  conflicts any more, and also when the agent has been idle for about three minutes and they are still there: it may
  wait for your decision. `HONE_FLOW_CONFLICT_PROMPT` is the text it types, such as a skill of your project; set it to an
  empty text to turn this off.
- **It is merged or closed:** the script deletes the branches that a cloud session left on origin.

## Development in the cloud

With `--cloud`, requirements and the architect run here, and once you have approved the plan, development runs in a
[Claude cloud session](https://code.claude.com/docs/en/claude-code-on-the-web). You can close the computer meanwhile.

```sh
hone-flow --cloud architect "fix the sorting of the report"
```

1. The script pushes the branch and a checkpoint with `plans/`, and starts `/hone:development` in the cloud.
2. The same tab then watches the session. Its questions come as cards in Pane, and your answers go back to it. You also
   get a card when it stops, fails or waits for a permission, which only the browser or the phone can give.
   Outside Pane, the terminal asks.
3. When its pull request is open, the script brings the conversation here with `claude --teleport`. It goes on in this
   tab, for changes to the pull request.

`hone-flow` goes on with the same cloud session after you closed the tab; messages that came meanwhile are shown then.
Flags after `--` go to the sessions on this computer only.

The messages are commits without files on `cloud-messages/<branch>` of origin: whoever can read the repository can read
the questions. Your answers go to the session with `claude -p --cloud`.

### What the project needs

A cloud machine is new for each session and has only the repository. So the project brings, in its own scripts and hooks:

| What | Does |
|------|------|
| `SessionStart` hook | installs the tools, the hone plugin and the dependencies; when the last commit is `chore: checkpoint of <branch>`, checks out that branch and restores its checkpoint |
| `scripts/cloud-checkpoint.sh save` | pushes the work tree with `plans/` as a commit `chore: checkpoint of <branch>` on `cloud-checkpoint/<branch>`, and points `refs/worktree/cloud-checkpoint` at it; also a `Stop` hook in the cloud |
| `scripts/cloud-message.sh` | pushes a commit on `cloud-messages/<branch>`: the subject is the kind, the body is the JSON below. Called by the orchestrator for a question, and by the `Stop`, `StopFailure` and `Notification` hooks |
| `.claude/hone/development.md` | tells the orchestrator to ask with that script in a cloud session |

```json
{"kind": "question", "session": "session_...", "title": "...", "context": "...", "details": "...", "choices": [{"label": "...", "detail": "..."}]}
{"kind": "stopped", "session": "session_...", "text": "the last message of the turn", "heard": ["1a2b3c"]}
```

`context` fits on the card with up to 240 characters; the optional `details` stand in the linked text. Each answer ends with
a mark such as `[answer 1a2b3c]`. `heard` lists the marks that the session has read: without it, a turn that ended just
before the answer would look like the answer's result, and you would get a second card.

`failed` and `permission` look like `stopped`. A turn that ends while sub-agents still work sends no message.

## Which phase is running

Each session is named after its phase and worktree, such as `architect · fix-login`: Claude Code shows the name at the
input box and in `/resume`. In Pane, the tab is renamed too: `flow: requirements`, `flow: architect`,
`flow: development`.

`runpane` has no command to rename a tab, so the script sends Pane's own rename request to its local socket, with `nc`.
That request is not documented. If a Pane update changes it, the tab keeps its old name and the flow goes on as before.

## Settings

Sessions run in Claude Code's `auto` permission mode. These variables change the models and the effort:

| Variable | Default | Phases |
|----------|---------|--------|
| `HONE_FLOW_PLAN_MODEL` | `opus` | requirements, architect |
| `HONE_FLOW_PLAN_EFFORT` | `xhigh` | requirements, architect |
| `HONE_FLOW_DEV_MODEL` | `haiku` | development |
| `HONE_FLOW_DEV_EFFORT` | `high` | development |
| `HONE_FLOW_CONFLICT_PROMPT` | a request to merge the base branch and resolve the conflicts | development |

`HONE_FLOW_HONE` is the path of the `hone` command, when you load the plugin with `--plugin-dir` instead of installing
it.

### Flags of `claude`

Everything after `--` goes to `claude`, in every phase of this run:

```sh
hone-flow arch "fix the sorting of the report" -- --remote-control --add-dir ../docs
```

With [`--remote-control`](https://code.claude.com/docs/en/remote-control) the sessions run on your computer and you can
answer them from claude.ai or the Claude app.

The flags are saved for the task: `hone-flow` continues it with the same ones and prints them. Give others after `--` to
replace them, or nothing after it (`hone-flow --`) to drop them. A new task, started with `hone-flow requirements` or
`hone-flow architect`, starts without them. They are stored as plain text, so give no secrets.

`--model` and `--effort` would hold for all phases: use the variables above to set them apart.
Claude Code may ask in every phase whether it can trust a directory from `--add-dir`.

Flags that would break the flow are refused, `--cloud` among them: give it before the phase instead, and only
development runs in the cloud.

## Files

- `hone-flow`: the script.
- `phase.md`: the rules each session gets through `--append-system-prompt-file`. hone itself is not changed.
- `<git dir>/hone-flow`: the current phase, session and flags of a worktree. It goes away with the worktree, and so do
  the `hone-flow.*` files beside it, which belong to a cloud session.

## Tests

```sh
tests/run.sh
```

They run the script against stubs of `claude`, `gh`, `hone`, `runpane` and `nc`, so they cost nothing. How the agents follow
`phase.md` they cannot show: after a change to it, run a small task with cheap models.

## License

[Apache License 2.0](LICENSE)
