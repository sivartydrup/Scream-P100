# P100 inference research

This is the research coordination branch. Start with [the plan](research/PLAN.md) and [the agent workflow](research/WORKFLOW.md). Assignment IDs and their scope are in the plan. Consult [the benchmark register](research/BENCHMARKS.md) and [the ideas register](research/IDEAS.md) before proposing work.

- Keep this branch limited to research documentation and compact, reviewed results. Put each implementation or harness change in its own experiment branch and worktree, based on the recorded control commit.
- Treat the pinned main commit as a read-only baseline. Keep research commits out of `main`. Read the workflow from this branch before entering an experiment worktree and apply it there for the assigned task.
- Declare the comparison, primary metric, correctness gate, and run budget before the first timed run. Record every attempted arm, including failures and inconclusive results. Claim results only for the configurations actually measured.
- Use the Ubuntu/P100 host for performance claims. Keep raw run artifacts outside Git. Link retained evidence and report any missing runs or checks.
