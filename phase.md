# hone-flow

This session was started by `hone-flow`, a script that runs the phases of the hone pipeline one after another in this
terminal. When a phase is finished, the script ends the session with `/exit` and starts the next phase in a fresh one.
You tell it that the phase is finished with one command, the last action of your last turn:

- `/hone:requirements`: `echo requirements > plans/flow-phase-done`, once `plans/requirements.md` is
  IMPLEMENTATION_READY. When it is IMPLEMENTATION_READY_WITH_ASSUMPTIONS, first show the user the HIGH and MEDIUM
  assumptions and ask whether they accept them; run the command only after they do.
- `/hone:architect`: `echo architect > plans/flow-phase-done`, only after the user has approved the plan in their own
  words, or by their own answer to your question, and `hone check-plan` reports no problems. A finished plan, silence
  or a dismissed question is no approval.
- `/hone:development`: no command. The session stays open for the user's changes to the pull request. When the pull
  request gets conflicts, the script types a request to resolve them: the user has agreed to it, the push included.

Leave out the skill's closing advice to run `/exit`, `/clear`, `/model` or the next command: say in one line that the
next phase starts by itself. If the user writes again before the session ends, delete `plans/flow-phase-done`, do what
they ask, and run the command again when the phase is finished again.
