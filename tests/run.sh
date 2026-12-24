#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

play() {
  local log=$1
  shift
  ansible-playbook -i tests/inventory -c local tests/test.yml "$@" 2>&1 | tee "$log"
}

[[ -e /.dockerenv ]] || fail "this script creates and deletes accounts and only runs in a container"
cd "$(dirname "$0")/.."

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq python3-venv >/dev/null
python3 -m venv /opt/ansible
export PATH=/opt/ansible/bin:$PATH
pip install -q -c tests/requirements.txt ansible

groupadd test-oldteam
groupadd test-orphan
useradd -m test-gone
useradd -M -u 4002 -G users test-nokey
useradd -M -u 4003 test-nohome

logs=$(mktemp -d)
later=(--start-at-task '*[Cc]reate groups for users')
probe='{"users_available": [{"username": "test-probe", "uid": 4009, "groups": [], "shell": "/bin/sh",
  "name": "Test Probe", "createhomedir": false, "password": "!", "update_password": "always",
  "upload_key": false}]}'

mv /.dockerenv /.dockerenv.hidden
if play "$logs/guard"; then fail "the playbook ran without the marker file"; fi
grep -q 'only runs in a container' "$logs/guard" || fail "the guard did not stop the playbook"
if play "$logs/later" "${later[@]}"; then fail "the second play ran without the marker file"; fi
if play "$logs/probe" "${later[@]}" -e "$probe"; then fail "the first play ran without the marker file"; fi
grep -q 'docker_marker' "$logs/later" || fail "the second play failed for another reason"
grep -q 'docker_marker' "$logs/probe" || fail "the first play failed for another reason"
if getent group | grep -E '^test-(full|probe):'; then fail "accounts were created without the marker file"; fi
mv /.dockerenv.hidden /.dockerenv

play "$logs/first"
play "$logs/second"

sed -n '/^PLAY \[Run the role without/,/^PLAY \[Manage/p' "$logs/first" >"$logs/unset"
grep -q ' : Create groups\]' "$logs/unset" || fail "the role did not run without variables"
if grep '^changed:' "$logs/unset"; then fail "the role changed something without variables"; fi
grep -q 'changed=0 ' "$logs/second" || fail "the second run changed something"

useradd -m test-single
play "$logs/single" -e users_deleted=test-single
if getent passwd test-single; then fail "a single name in users_deleted was not removed"; fi

if play "$logs/blank" -e "${probe/4009/null}"; then fail "a blank uid was accepted"; fi
if getent passwd test-probe; then fail "a user with a blank uid was created"; fi

if grep -F 'DEPRECATION WARNING' "$logs/first" "$logs/second"; then fail "deprecation warning"; fi
if grep -qF "\$6\$" "$logs/first" "$logs/second"; then fail "a password hash is in the output"; fi

echo "PASS"
