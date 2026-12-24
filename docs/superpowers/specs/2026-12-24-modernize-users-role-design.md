# Modernize the users role

**Status:** Implemented in the pull request of branch `feat/modernize`
**Sign-off:** Michael, 2026-12-24, in the line's pane: "I follow your recommendations", in answer to
"Do you sign this spec as written?"
**Size:** about 150 lines of non-test code (`tasks/main.yml`, `meta/main.yml`, one workflow),
plus about 100 lines of tests. The estimate rests on a throwaway prototype of the tasks and
metadata.

## Summary

The role moves to current Ansible syntax and gets CI. Its variables and what it does on a server
stay the same.

- **Done when:** the role manages users, groups and SSH keys correctly on Ubuntu 24.04 and
  Debian 13 and a second run changes nothing; syntax check and `ansible-lint` pass without Ansible
  deprecation warnings; GitHub Actions runs all of this on every PR.
- **Your choices, as answered on 2026-12-24:** CI also runs the role on both systems; the metadata
  lists only those two; the output shows usernames instead of password hashes; CI uses four pinned
  dependencies.

## Mandate

- **Goal.** Bring the role up to date with ansible 14.2 / ansible-core 2.21, keeping its variables
  and behaviour.
- **Done when.**
  1. `tests/run.sh` passes in `ubuntu:24.04` and `debian:13` containers. It runs the role twice,
     checks the resulting users, groups and keys, and requires the second run to change nothing.
  2. `ansible-playbook -i tests/inventory tests/test.yml --syntax-check` and
     `ansible-lint --strict` pass, and neither they nor the role run print an Ansible deprecation
     warning.
  3. A GitHub Actions workflow runs 1 and 2 on every PR, and it is green on this change's PR.
- **May touch.** Only the repository `michaelrigart/ansible-role-users`: `tasks/`, `meta/`,
  `tests/`, `README.md`, `.github/workflows/`, `docs/superpowers/` and, only for a false positive,
  `.gitleaksignore`. No other repository.
- **Increments.** One.
- **Dependencies.** CI and tests only, each looked up at its registry and the intended one:
  - `actions/checkout` 7.0.1 (<https://github.com/actions/checkout>), pinned by commit id
  - `actions/setup-python` 7.1.0 (<https://github.com/actions/setup-python>), pinned by commit id
  - `ansible` 14.2.0 (<https://pypi.org/project/ansible/14.2.0/>)
  - `ansible-lint` 26.11.1 (<https://pypi.org/project/ansible-lint/26.11.1/>)
  - the official images `ubuntu:24.04` and `debian:13`, with their own `python3-venv` package
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. `ansible-lint` reports something unforeseen: I fix the code. Only a false positive gets a
     `noqa` on that line, with the reason in the PR.
  2. A test shows a difference between the two systems: I make the smallest change that works on
     both and name it in the README.
  3. The secret scan flags the sample password hash or public key in `tests/`: I add its
     fingerprint to `.gitleaksignore`.
  4. GitHub Actions does not start on the PR because it is disabled: I park enabling it for you and
     report the local results.

## Current state

Checked on 2026-12-24 with ansible-core 2.21.3:

- The role runs without failures on both systems, and a second run changes nothing.
- `ansible-lint` fails on short module names, task names, `yes` as a boolean and a role path in the
  test. In a checkout whose directory is not `ansible-role-users`, such as this one, it also fails
  on the missing `role_name`.
- `createhomedir: "yes"` with `upload_key: "yes"`, quoted, stops the run: ansible-core 2.19 and
  later accept only real booleans in `when`.
- Each task prints the whole user entry, password hash included.
- `tests/test.yml` sets no variables, so it checks nothing. Its role path,
  `../../ansible-role-users`, is the main checkout when run from any other checkout.
- There is no CI.

## Design

### Tasks

`tasks/main.yml` keeps its seven tasks, their order and their variables.

| Now | Becomes | Why |
|---|---|---|
| `group`, `user` | `ansible.builtin.group`, `ansible.builtin.user` | full module names |
| `authorized_key` | `ansible.posix.authorized_key` | the module moved to that collection |
| `when: item.createhomedir and item.upload_key` | both conditions with `\| bool` | accepts quoted `"yes"` and `"no"` |
| the loop prints the user entry | `loop_control.label` with the username | keeps the password hash out of normal output |
| `createhome`, `remove: yes` | `create_home`, `remove: true` | current names and booleans |

`with_items` stays. It is not deprecated and `ansible-lint` accepts it. It also accepts a single
name and lists of lists, and `loop` does neither. The usual replacement, `loop` with `flatten`,
is dangerous here: it splits `users_deleted: alice` into letters, so the role would delete accounts
named `a`, `l`, `i`, `c` and `e` with their home directories.

`uid: '{{ item.uid if item.uid }}'` stays. With a blank `uid:` it stops the run, where a plain
`item.uid` would let the system pick a uid, a different one on each server.

The key lookup keeps its path, `../files/<username>.pub`. Besides the role's `files/` directory it
finds keys in a few places next to the playbook, and a tidier path would drop some of them.

A failed task and `-v` still print the hash. `no_log` would hide it there too, but it also hides
the error message.

### Metadata

`meta/main.yml`: `role_name: users`, so the name no longer depends on the checkout's directory;
`namespace: michaelrigart`, which `ansible-lint` requires; `min_ansible_version: "2.21"`; platforms
Ubuntu `noble` and Debian `trixie`; `categories` becomes `galaxy_tags`.

### Tests

- **`tests/test.yml`** loads the role from its own checkout with
  `role: "{{ playbook_dir | dirname }}"`, sets the sample data and asserts the results. Before the
  role starts, it stops unless the target has `/.dockerenv`, the file Docker puts in each container.
- **`tests/run.sh`** runs as root inside a container and makes the same check first. It installs
  Ansible in a virtual environment, creates the user and group that the role must remove, runs the
  playbook twice and checks the output. The checkout is mounted read-only, and CI and a developer
  use the same command:
  `docker run --rm -v "$PWD":/role:ro debian:13 bash /role/tests/run.sh`.
- **`tests/requirements.txt`** holds the two Python pins, for both the lint job and `run.sh`.
- **`tests/files/`** holds a sample public key. Its private key is thrown away.

| Case | Expected |
|---|---|
| User with `createhomedir: "yes"` and `upload_key: "yes"`, quoted | right uid, group, extra group, shell, name and password hash; home directory; key in `authorized_keys` |
| User with `createhomedir: true` and `upload_key: false`, no key file | user and home directory exist; no key looked up or installed |
| User with `createhomedir: "no"` and `upload_key: "yes"`, quoted, no key file | user exists; no home directory; no key looked up or installed |
| One of the users sits in a nested list | created like the others |
| User with a blank `uid:` | the run stops and the user is not created |
| Existing user in `users_deleted` | user, home directory and group are gone |
| A single name in `users_deleted`, given as a plain string | user is gone |
| Existing group in `users_groups_deleted`, given as a plain string | group is gone |
| Second run | `changed=0` |
| Playbook started where `/.dockerenv` is missing | stops before the role changes anything |
| Output of both runs | no password hash and no `DEPRECATION WARNING` |

### CI

`.github/workflows/ci.yml` runs on `pull_request` with read-only permissions and has two jobs:

- **Lint:** installs the pins, runs the syntax check and `ansible-lint --strict`, and fails when
  either prints `DEPRECATION WARNING`.
- **Role:** runs the `docker run` command above once for each image.

A Python warning from the `cryptography` package (DSA) can appear in the output. It comes from
ansible-core itself, not from this role, and does not fail the check.

### README

It names the tested systems and versions, the need for `ansible.posix` when only `ansible-core` is
installed, `true`/`false` in the examples, the test command and these changes:

1. Only Ubuntu 24.04 and Debian 13 are listed as supported. The tasks do not refuse other systems.
2. ansible-core 2.21 is the declared minimum.
3. `ansible.posix` must be installed. The `ansible` package includes it.
4. A quoted `"no"` now means no. Older Ansible versions read it as yes in `when`.
5. The output names users instead of printing their full entry.

## Rejected alternatives

- **Molecule:** another dependency for what one short script does.
- **A symlink to the role under `tests/roles/`:** `ansible-lint` follows it in circles and crashes
  when it is given the directory.
- **`loop` instead of `with_items`:** see Tasks. An exact equivalent exists,
  `[X] | flatten(levels=2, skip_nulls=false)`, but it is harder to read and gains nothing.
- **`defaults/main.yml`, an argument spec, optional fields, publishing to Galaxy:** outside the
  goal.

## Risks

- **A server configuration relies on something this change drops.** The variables stay the same,
  the tests cover nested lists, a single name and quoted booleans, and the README names each change.
- **The test creates or deletes accounts on a real machine.** The playbook and `tests/run.sh` each
  refuse to run outside a container, and every sample name starts with `test-`.

## Decisions made without you

1. **The uid expression stays as it was** (Tasks). The signed spec replaced `item.uid if item.uid`
   with `item.uid`, because creating the user's group already fails without a uid. That is true for
   a missing or empty-string uid, but not for a blank `uid:`: the final review found, and a
   container run confirmed, that the new form then creates the account with uid 1000. Options: keep
   the old expression, or name the new behaviour in the README. Kept, because it preserves behaviour
   and uids stay the same on every server. To reverse: write `uid: '{{ item.uid }}'` and drop its
   test.
