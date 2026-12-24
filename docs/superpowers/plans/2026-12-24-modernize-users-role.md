# Modernize the users role: implementation plan

**Status:** Implemented. Do not run this plan again.

**Goal:** Current Ansible syntax for the role, a container test that proves it still works, and CI
that runs both on every PR.

**Architecture:** `tests/run.sh` runs `tests/test.yml` twice inside a throwaway container. The
workflow calls the same `docker run` command as a developer, plus a lint job.

**Tech stack:** ansible 14.2.0 (ansible-core 2.21, `ansible.posix` 2.2.2), ansible-lint 26.11.1,
Docker, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-24-modernize-users-role-design.md`

**Execution:** the tasks are small and each builds on the one before, so the line's own session does
all three. Steps use checkboxes for tracking.

## Global constraints

- Variables and server behaviour stay the same, apart from the five changes the spec's README
  section lists.
- Touch only `tasks/`, `meta/`, `tests/`, `README.md`, `.github/workflows/`, `docs/superpowers/` and,
  only for a false positive, `.gitleaksignore`.
- Dependencies are exactly the ones in the spec's mandate, at those versions.
- `with_items` stays. The key path stays `../files/<username>.pub`.
- No comments in code, except the version after a pinned action's commit id.
- Every sample account and group that the test creates starts with `test-`.

## Review focus

Inputs the spec implies but does not list as test cases. Each has its check in Task 1.

1. No variables set at all: the role does nothing and does not fail.
2. An existing account with `groups: []`: it leaves its other groups, as today.
3. An existing account with `update_password: on_create`: its password stays as it was.

## Task 1: Container test and current task syntax

**Depends on:** none

**Files:** create `tests/run.sh`, `tests/requirements.txt`, `tests/files/test-full.pub`; rewrite
`tests/test.yml`; modify `tasks/main.yml`. `tests/inventory` stays.

**Produces:** `docker run --rm -v "$PWD":/role:ro <image> bash /role/tests/run.sh`, which exits 0
only when every check passes; `tests/requirements.txt` with both Python pins.

- [x] **Step 1: Write `tests/requirements.txt`** with `ansible==14.2.0` and `ansible-lint==26.11.1`.

- [x] **Step 2: Create `tests/files/test-full.pub`.** Run
  `ssh-keygen -q -t ed25519 -N '' -C test-full -f "$TMPDIR/test-full"`, copy
  `$TMPDIR/test-full.pub` and delete both files in `$TMPDIR`.

- [x] **Step 3: Write `tests/test.yml`** with two plays on `hosts: all`, `become: true`, both loading
  `role: "{{ playbook_dir | dirname }}"`.

  Play 1, `Run the role without variables`, sets none. Play 2, `Manage sample users and groups`:

  | Variable | Value |
  |---|---|
  | `users_groups_available` | `test-team`, gid 4000 |
  | `users_available` | a nested list that holds `test-full`, then `test-nokey` and `test-nohome` |
  | `users_deleted` | `[test-gone, test-orphan]` |
  | `users_groups_deleted` | `test-oldteam`, a plain string |

  | User | uid | groups | createhomedir | upload_key | update_password |
  |---|---|---|---|---|---|
  | `test-full` | 4001 | `[test-team]` | `"yes"` | `"yes"` | `always` |
  | `test-nokey` | 4002 | `[]` | `true` | `false` | `on_create` |
  | `test-nohome` | 4003 | `[]` | `"no"` | `"yes"` | `always` |

  All three have shell `/bin/bash`, a `name` such as `Test Full`, and a SHA-512 hash of a throwaway
  word as `password`.

  The guard is a `pre_tasks` pair in play 1, which runs first: `stat` on `/.dockerenv`, registered as
  `docker_marker`, then `assert` that it exists, with `fail_msg: This playbook creates and deletes
  accounts and only runs in a container.` In both plays the role also has
  `when: docker_marker.stat.exists`, so skipping the guard with `--start-at-task` leaves the variable
  undefined and the first task with something to do fails.

  `post_tasks` of play 2 read `passwd`, `group` and `shadow` with `getent`, `stat` the paths and
  `slurp` the key file, then assert:

  ```yaml
  - ansible_facts.getent_passwd['test-full'] == ['x', '4001', '4001', 'Test Full', '/home/test-full', '/bin/bash']
  - ansible_facts.getent_group['test-full'][1] == '4001'
  - ansible_facts.getent_group['test-team'] == ['x', '4000', 'test-full']
  - ansible_facts.getent_shadow['test-full'][0] == users_available[0][0].password
  - authorized_keys.content | b64decode | trim == lookup('ansible.builtin.file', 'test-full.pub')
  - "'test-nokey' in ansible_facts.getent_passwd"
  - "'test-nokey' not in ansible_facts.getent_group['users'][2].split(',')"
  - ansible_facts.getent_shadow['test-nokey'][0] == '!'
  - ansible_facts.getent_shadow['test-nohome'][0] == users_available[2].password
  - "'test-gone' not in ansible_facts.getent_passwd"
  - "'test-gone' not in ansible_facts.getent_group"
  - "'test-orphan' not in ansible_facts.getent_group"
  - "'test-oldteam' not in ansible_facts.getent_group"
  ```

  and, from `stat`: `/home/test-full` and `/home/test-nokey` exist;
  `/home/test-nokey/.ssh/authorized_keys`, `/home/test-nohome` and `/home/test-gone` do not.

- [x] **Step 4: Write `tests/run.sh`** (`bash`, `set -euo pipefail`). In this order:
  1. Exit 1 with a message on stderr when `/.dockerenv` is missing, then change to the directory
     above the script's own, because a container starts in `/`.
  2. Install `python3-venv` with apt, create a virtual environment and
     `pip install -c tests/requirements.txt ansible`.
  3. Create the group `test-oldteam`, the user `test-gone` with a home directory, the group
     `test-orphan` without a user, the user `test-nokey` with uid 4002, no home directory and the
     extra group `users`, and the user `test-nohome` with uid 4003 and no home directory, whose
     password the role must replace. `test-orphan` proves the task that removes the groups of deleted users:
     deleting `test-gone` also deletes its own group.
  4. Move `/.dockerenv` away and run the playbook three times: as it is; with
     `--start-at-task '*[Cc]reate groups for users'`, which reaches play 2; and with that option plus
     an extra variable `users_available` holding one user `test-probe`, which makes play 1 act. All
     three must fail, the first with the guard's message, and the groups `test-full` and `test-probe`
     must not exist. Move the file back.
  5. Run the playbook twice with `-i tests/inventory -c local`, showing and logging stdout and stderr
     together. Both runs must succeed and the second must report `changed=0`. In the first log, the
     play `Run the role without variables` must show the role's first task and no `changed:` line.
  6. Fail when either log contains `DEPRECATION WARNING` or `$6$`.
  7. Added during the run: create `test-single`, run the playbook with `-e users_deleted=test-single`
     and require that the account is gone. Run it with a user whose uid is blank and require that it
     stops without creating the user.

- [x] **Step 5: See it fail on the old tasks.** Run it in both images, at the same time:
  `docker run --rm -v "$PWD":/role:ro debian:13 bash /role/tests/run.sh`, and `ubuntu:24.04`.
  Expected: exit 1 at `set authorized_keys for users` with `Conditionals must have a boolean result`.

- [x] **Step 6: Update `tasks/main.yml`** as the spec's Tasks table says. Task names start with a
  capital. The three tasks that loop over `users_available` get
  `loop_control: label: '{{ item.username }}'`. The key task's `when` becomes a list of
  `item.createhomedir | bool` and `item.upload_key | bool`. The lookup becomes
  `lookup("ansible.builtin.file", "../files/" + item.username + ".pub")`.

- [x] **Step 7: Run both images again.** Expected: exit 0 in both.

- [x] **Step 8: Check that each test can fail.** One at a time, undo and restore: the
  `item.upload_key` condition (`test-nokey` asks for a missing key file), the `item.createhomedir`
  condition (`test-nohome` does), a `label` (the hash check fails), the task `Remove groups for
  users` (`test-orphan` stays), the guard's `assert` and the role's `when` in each play (step 4.4
  fails). Also add a task that uses the old fact variable `ansible_hostname`: the deprecation check
  must fail. One image is enough.

- [x] **Step 9: Commit** as `Use current Ansible syntax and test the role in containers`.

## Task 2: Metadata and a clean lint

**Depends on:** Task 1 (`tests/requirements.txt`)

**Files:** modify `meta/main.yml`; fix what lint reports in the files of Task 1.

- [x] **Step 1: See lint fail.** With the pins from `tests/requirements.txt`, run
  `ansible-lint --strict`. Expected: `role-name` and `yaml[empty-lines]` on the metadata.
- [x] **Step 2: Update `meta/main.yml`:** `role_name: users`, `min_ansible_version: "2.21"`, platforms
  Ubuntu `noble` and Debian `trixie`, `galaxy_tags: [system]` in place of `categories`, no blank line
  at the end. Author, description, company, license and dependencies stay.
- [x] **Step 3: Run** `ansible-lint --strict` and
  `ansible-playbook -i tests/inventory tests/test.yml --syntax-check`. Expected: both exit 0 and
  neither prints `DEPRECATION WARNING`.
- [x] **Step 4: Commit** as `Update the role metadata`.

## Task 3: Workflow and README

**Depends on:** Task 1 (`tests/run.sh`, `tests/requirements.txt`), Task 2 (lint passes)

**Files:** create `.github/workflows/ci.yml`; modify `README.md`.

- [x] **Step 1: Write `.github/workflows/ci.yml`:** `on: pull_request`, `permissions: contents: read`,
  `defaults.run.shell: bash` (so a failing command in a pipe fails the step), both jobs on
  `ubuntu-24.04`.
  - Job `lint`: `actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1`,
    `actions/setup-python@6d4fd22b20465ccc0f7354476588e8df7c9ca0e0 # v7.1.0` with Python `3.13`,
    `pip install -r tests/requirements.txt`, the syntax check and `ansible-lint --strict`, both with
    `2>&1 | tee` into a log in `$RUNNER_TEMP`, because Ansible warns on stderr, then a step that fails
    when either log has `DEPRECATION WARNING`.
  - Job `role`: matrix over `ubuntu:24.04` and `debian:13` with `fail-fast: false`, the same checkout,
    then `docker run --rm -v "$PWD":/role:ro "${{ matrix.image }}" bash /role/tests/run.sh`.
- [x] **Step 2: Update `README.md`:** a requirements section (Ubuntu 24.04, Debian 13, ansible-core
  2.21, `ansible.posix` and how to install it), `true` / `false` in the variable list and the text,
  the five changes from the spec, and the test command.
- [x] **Step 3: Run lint again** (it also checks the workflow), then run the workflow's shell commands
  locally as written, with `RUNNER_TEMP` set. Expected: all exit 0.
- [x] **Step 4: Commit** as `Run lint and the role test on every PR`.

## Finish

- [ ] Run both images, the syntax check and lint on the final commit.
- [ ] Final branch review, then the pre-merge review; set both records to `Implemented` in the final
  pre-merge commit.
- [ ] Push `feat/modernize` by name, open the PR against `master` and wait for its CI.
