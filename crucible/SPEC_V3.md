<!-- SPDX-License-Identifier: MIT -->
<!-- Copyright (c) 2026 Drake Stapleton <drake@aienos.com> -->
# AIEN Crucible v3 · How fast can AI get working code?

Start the clock when the full coding task is ready to send. Stop it when the
same compiled answer has passed the examples, withheld tests and a fresh
confirmation batch. Include model startup, generation, compilation, test runs,
feedback, repairs and the controller's overhead. A working answer here means a
tested Omega function on the specified input domain. It says nothing about
unseen repositories or all possible inputs.

V3 has its own results. [V2](SPEC_V2.md) measures finished programs and retains
its rules, scores and [history](HISTORY_V2.tsv).

## Host track

One serial run has four new functions and four repairs. The caller supplies
a read-only array of 32 unsigned integers, its used length n from 0 through
32 and k from 1 through 8. Each used element is between 0 and 63. Return one
unsigned integer. Ignore padding. Empty input returns zero.

| Task | Start | Required behavior |
|---|---|---|
| streak | Write | Longest contiguous run of readings strictly above k. |
| suppress | Write | Accept the first event for each ID, then accept that ID only when at least k index steps have passed since its last acceptance. Count accepted events. |
| cache | Write | Count misses of an initially empty, fully associative LRU cache of capacity k. Hits refresh recency. |
| split | Write | Minimize the maximum sum across at most k nonempty contiguous parts, preserving order. |
| meter | Repair | Sum successive forward differences of a counter modulo 64. Ignore k. |
| buffer | Repair | An empty buffer holds k units. Drain one if possible before each arrival, accept what fits, count all dropped units. |
| peak | Repair | Greatest sum of exactly k consecutive readings. Return zero when n is less than k. |
| window | Repair | Longest contiguous segment with at most k distinct IDs. |

Each repair starts from a compiling defective implementation. The exact prompts,
examples, starter programs and cases come from the [task source](v3/tasks.om).
The runner supplies the same syntax guide, function signature and I/O wrapper
to every contestant. It handles build and test commands. This is a source-only
track. Tool-assisted agents would need a separately labeled track.

## One trial per task

1. Allow up to three submissions and 120 seconds **total** for that task.
   Each call gets the task and examples. Retries also get the last answer and
   either a compiler diagnostic, a public failure or a failure category.
   No reference code, unseen input or expected private output goes to the AI.
2. Compile in an isolated environment. Execute each batch under Omega's
   strict AArch64 Linux stdio sandbox. The judge compares the entire output
   outside the candidate process. A crash, missing or extra result, wrong
   answer or stage timeout fails that submission. No weaker fallback.
3. Run four public cases. Then use 128 withheld cases shared across retries.
   On success, generate 128 more cases from independent entropy and run the
   identical executable again. Include boundary, repeated and random data.
   Feedback on either unseen batch gives only a category. Retain exact inputs
   after the trial for independent replay.
4. Stop on the first full pass inside the deadline. Record a terminal failure
   after the last unsuccessful attempt or deadline. A model transport or
   judge failure invalidates the run for comparison. Keep the partial record.

## What to report

Lead with tasks solved out of all eight, first-submission passes and recoveries
after failure. Separate the four starter repairs from recoveries. A successful
starter repair on its first submission counts as a first pass. For solved tasks
report the median elapsed time and individual times. For even counts use the
midpoint of the two central values. With no solves the median is undefined.

Also report the all-task mean charging every unsolved task the full 120 seconds.
Show each failed attempt and the measured time spent on it. Report generation,
compile and test durations separately. The time between a first failed verdict
and eventual success measures recovery. A complete model response is not a
first-token measurement. Do not mix offline controls, replays, incomplete runs,
hardware, adapter settings, model versions or budget changes in one ranking.

Preserve the revision, compiler and runner hashes, execution target, command,
model selection, UTC bounds, monotonic times, per-attempt source, diagnostics,
test bytes, outputs, verdicts and controls. Raw provider events stay private.
Rerunning a recorded answer checks its behavior. It cannot reproduce elapsed
time or certify that a specific provider generated it. A fresh speed claim
requires a new job and new measurements.
