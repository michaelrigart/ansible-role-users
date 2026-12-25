# Standard CI for the users role

> **For agentic workers:** the line's own session does these tasks in order (superpowers:executing-plans);
> they are small and build on each other. Steps use checkboxes for tracking.

**Goal:** the users role runs the CI that all 26 roles share and is ready to publish from a version tag.

**Architecture:** `ci.yml` calls only `tests/lint.sh` and `tests/run.sh <image>`. Today's test script runs
inside the container; it becomes `tests/cases.sh`, and a new `tests/run.sh` starts the container.

**Tech stack:** GitHub Actions, bash, Docker, ansible 14.7.0, ansible-core 2.21.7, ansible-lint 26.11.1.

**Spec:** [One standard CI and Galaxy release for the 26 roles](https://github.com/michaelrigart/ansible-role-aliases/blob/609a894b6ab9e0be755699931f11b58093425dab/docs/superpowers/specs/2026-12-25-standard-ci-design.md)
in `michaelrigart/ansible-role-aliases`, step 5, signed in commit `609a894`

**Status:** Implemented by the pull request from `feat/standard-ci`; Task 4 runs on that pull request

## Global constraints

- `.github/workflows/ci.yml`, `tests/lint.sh` and `.ansible-lint` are byte for byte those of aliases, from
  `origin/feat/standard-ci`, or from its `main` once merged.
- Pins, exactly: `ansible==14.7.0`, `ansible-core==2.21.7`, `ansible-lint==26.11.1`,
  `cryptography==50.0.2`. No other dependency.
- `tasks` does not change. A fault in the role itself is parked for Michael.
- Every YAML file directly in `tests/` is a playbook. `tests/test.yml` is the only one, so nothing moves.
- The role tests run on GitHub only, on the pull request. Locally run only the checks that need no
  container. No tag is pushed.

## What is special here

- **`ansible` is needed.** The role uses `ansible.posix.authorized_key`, so the lint and the test need the
  collection. It is the only role dependency outside ansible-core.
- **`namespace` is already right.** `meta/main.yml` has `namespace: michaelrigart` and does not change.
- **The container guard stays.** `cases.sh` creates and deletes accounts, so it keeps refusing to run
  without `/.dockerenv`, and so does the playbook.
- **Today's lint stays too.** This role has no `.ansible-lint` today, so its lint applies every default
  rule. The shared profile `production` leaves out five of them: `args` (a wrong argument to a module),
  `complexity`, `event-query`, `loop-var-prefix` and `run-once`. `tests/run.sh` therefore first does
  today's lint step for each image: `ansible-lint --strict`, offline and with `--config-file /dev/null`, so
  that it ignores the shared settings, and the search for deprecation warnings in its output. This is
  [decision 2 of the spec](https://github.com/michaelrigart/ansible-role-aliases/blob/feat/standard-ci-2/docs/superpowers/specs/2026-12-25-standard-ci-design.md#decisions-made-without-you),
  which covers the twelve roles that were linted without a profile.

## Review focus

1. A check that fails inside the container: the `role` jobs and `ci` turn red (Task 4).
2. A mistake that only a rule outside the shared profile reports: `run.sh` fails before it starts a
   container (Task 2).
3. `run.sh` without an image: usage and non-zero, no container (Task 2).
4. `cases.sh` started on a real machine: it refuses before it changes anything (Task 2).

## Task 1: The shared files

**Depends on:** nothing

**Files:** create `.ansible-lint`, `tests/lint.sh` (mode 755); replace `.github/workflows/ci.yml`; modify
`tests/requirements.txt`

- [x] **Step 1:** Copy the three files from aliases and put the four pins in `tests/requirements.txt`, one
  per line, in alphabetical order.
- [x] **Step 2:** `git hash-object` of each copied file equals its blob id in aliases.
- [x] **Step 3:** With the pins installed, `tests/lint.sh` exits 0 and prints
  `Profile 'production' was required, and it passed`. With a task without a name in `tasks/main.yml` it
  exits non-zero. Restore it.

The commit waits for Task 2, because the new workflow calls `tests/run.sh` with an image.

## Task 2: One entry point for the tests

**Depends on:** Task 1 (`tests/requirements.txt`)

**Files:** rename `tests/run.sh` to `tests/cases.sh` with `git mv`; create `tests/run.sh` (mode 755)

**Interfaces:** produces `tests/run.sh <image>`, run on the host with the pins installed, exit 0 only when
today's lint and every check in a fresh container of that image pass. Without an image it prints
`usage: tests/run.sh <image>` and fails.

- [x] **Step 1:** Rename. `cases.sh` keeps its content byte for byte.
- [x] **Step 2:** Write `tests/run.sh` like the one in aliases: `docker run --rm`, the role mounted
  read-only at `/role`, running `/role/tests/cases.sh`. Before that line it runs
  `ANSIBLE_DEPRECATION_WARNINGS=true ansible-lint --strict --offline --config-file /dev/null`, writes the
  output to the terminal and to a temporary log that is removed on exit, and exits 1 with
  `FAILED: a deprecation warning` on stderr when the log matches the pattern of `tests/lint.sh`.
- [x] **Step 3:** With a stand-in `docker` first on the `PATH` that prints its arguments,
  `tests/run.sh debian:13` lints and then calls
  `docker run --rm -v <checkout>:/role:ro debian:13 /role/tests/cases.sh`, exit 0. With a stand-in that
  exits 1, it exits non-zero.
- [x] **Step 4:** Add `bogus: 1` to the task `Remove groups` in `tasks/main.yml`: `tests/lint.sh` passes,
  and `run.sh debian:13` exits non-zero with `args[module]` without calling the stand-in. Restore it.
  With a stand-in `ansible-lint` that prints `[DEPRECATION WARNING]: x` and exits 0, `run.sh` exits 1 with
  the `FAILED` line, also without calling `docker`.
- [x] **Step 5:** `tests/run.sh` without an argument prints the usage and exits non-zero.
  `tests/cases.sh` on the Mac prints `only runs in a container` and exits non-zero.
- [x] **Step 6:** Commit both tasks: `Run the standard CI and publish from a version tag`

## Task 3: README and metadata

**Depends on:** Tasks 1 and 2 (it names their commands)

**Files:** modify `README.md`

- [x] **Step 1:** Use `michaelrigart.users` in the example playbook. Under Tests, replace the commands with
  `pip install -r tests/requirements.txt`, `tests/lint.sh`, `tests/run.sh ubuntu:24.04` and
  `tests/run.sh debian:13`, and say that `run.sh` needs Docker, that it also lints with the rules
  the shared profile leaves out, and that all of it runs on every pull request, on pushes to `main` and on
  version tags.
- [x] **Step 2:** `MichaelRigart.` appears nowhere in `README.md`, `meta` or `tests`.
- [x] **Step 3:** Galaxy's importer 0.4.45, in scratch, loads the role without an error: name `users`,
  namespace `michaelrigart`.
- [x] **Step 4:** Commit: `Use the new role name and test commands in the README`

## Task 4: On GitHub

**Depends on:** Tasks 1 to 3, the final review and Codex's approval

- [ ] **Step 1:** Right before the pre-merge review, compare the three files with aliases again, and copy
  them again if they changed.
- [ ] **Step 2:** Push the branch and open the PR, with the table below and a link to the spec. `lint`, both
  `role` jobs and `ci` are green; `publish` is skipped. The PR says that the role tests ran on GitHub only.
- [ ] **Step 3:** Push one commit that expects uid `4999` instead of `4001` for the group `test-full` in
  `tests/test.yml`. Both `role` jobs fail at the task `Check the accounts, groups, homes and keys`, and
  `ci` is red, not skipped. Then put the branch back on the reviewed head with `--force-with-lease`, and
  wait for green.
- [ ] **Step 4:** The PR stays on hold until aliases `v1.0.0` is published and the three files still match.

## Old and new

| Today | Where it runs now |
|---|---|
| Syntax check of `tests/test.yml` | `tests/lint.sh`, every playbook in `tests/` |
| `ansible-lint --strict` without a profile, so all default rules | the same in `tests/run.sh`, offline, and the shared settings in `tests/lint.sh` |
| No deprecation warning in either | `tests/lint.sh`, and `tests/run.sh` for the lint it runs |
| `tests/run.sh` in `ubuntu:24.04` and `debian:13` | `tests/cases.sh`, unchanged, started by `tests/run.sh` |
| On pull requests | the same, and on pushes to `main` and version tags |
| ansible 14.2.0 | ansible 14.7.0 with ansible-core 2.21.7 |
