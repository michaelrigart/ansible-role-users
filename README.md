Ansible users Role
==================

An ansible role for managing users and groups.

Requirements
------------

- Ubuntu 24.04 or Debian 13. These are the systems the role is tested on.
- ansible-core 2.21 or later.
- The `ansible.posix` collection. The `ansible` package includes it. With only `ansible-core`, install it with
  `ansible-galaxy collection install ansible.posix`.

Role Variables
--------------

```yaml
users_available: list of dictionaries containing data for user creation
  - username: username
    uid: user id
    groups: list of groups the user is member of
    shell: shell for the user
    name: full name of user
    createhomedir: create a homedir ( true / false ). An ssh key is only uploaded if this is true
    password: user password
    update_password: update password ( on_create / always )
    upload_key: define if ssh key needs to be uploaded ( true / false )
users_deleted: list of users that may be deleted. Provide the username
users_groups_available: list of dictionaries containing data for group creation
  - groupname: group name
    gid: group id
users_groups_deleted: list of groups to be deleted
```

When you set upload_key to `true`, make sure the users key is present in the roles file directory. The filename
needs to be the same as the username with .pub extension.

Example Playbook
-------------------------

```yaml
- hosts: servers
  roles:
     - { role: michaelrigart.users, become: true }
```

Upgrading
---------

What changed when the role moved to ansible-core 2.21:

- Only Ubuntu 24.04 and Debian 13 are listed as supported. The tasks do not refuse other systems.
- ansible-core 2.21 is the declared minimum version.
- The `ansible.posix` collection must be installed, because the module for SSH keys moved there.
- A quoted `"no"` for `createhomedir` or `upload_key` now means no. Older Ansible versions read it as yes when
  deciding whether to upload the SSH key.
- The output shows the username instead of the full user entry with its password hash. A failed task and `-v` still
  show the full entry.

Tests
-----

```sh
pip install -r tests/requirements.txt
tests/lint.sh
tests/run.sh ubuntu:24.04
tests/run.sh debian:13
```

`tests/lint.sh` checks the syntax and runs `ansible-lint`. `tests/run.sh` needs Docker. It lints once more
with all default rules, because the `production` profile leaves some out, then runs the role twice in a throwaway
container and checks the result.
All of this also runs on every pull request, on pushes to `main` and on version tags.

License
-------

GPLv3

Author Information
------------------

Michaël Rigart <michael@netronix.be>
