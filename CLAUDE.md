@AGENTS.md

# Session routine

1. If `dev/handoff.md` exists, read it first and check it against `git log` and `git status`.
2. Read `dev/plan.md`: the **Next** line says which step to do. Do steps in order.
3. Do one step. Run `./scripts/check.sh`. For anything visible, build, launch and drive the app in the iOS Simulator and confirm it yourself.
4. Update the matching doc in the same change. Commit with a Conventional Commits message.
5. Tick the step in `dev/plan.md`, move the **Next** line, and carry on with the next step.

Do not stop to ask unless a step is blocked on something only the person can provide (an account, a paid service, a licence decision). Put open questions in the plan's Inbox and continue with other unblocked work. Manual checks go in the plan's last section and are never the next step while other work is open.
