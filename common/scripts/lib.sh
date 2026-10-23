set -uo pipefail

passed=0
failed=0

require_root() {
  if ((EUID != 0)); then
    echo "Run as root: sudo -i $0" >&2
    exit 2
  fi
}

section() {
  printf '\n========== %s ==========\n' "$1"
}

# Print the label and the command that is about to run.
print_step() {
  printf '\n--- %s\n$ %s\n' "$1" "${*:2}"
}

# show "Label" cmd [args...]: display configuration or state.
show() {
  print_step "$@"
  "${@:2}"
}

# check "Label" cmd [args...]: PASS if the command succeeds.
check() {
  print_step "$@"
  if "${@:2}"; then
    echo "PASS"
    passed=$((passed + 1))
  else
    echo "FAIL"
    failed=$((failed + 1))
  fi
}

# check_fail "Label" cmd [args...]: PASS if the command fails.
check_fail() {
  print_step "$@"
  if "${@:2}"; then
    echo "FAIL (expected the command to fail)"
    failed=$((failed + 1))
  else
    echo "PASS (failed as expected)"
    passed=$((passed + 1))
  fi
}

summary() {
  printf '\n========== Result: %d passed, %d failed ==========\n' "$passed" "$failed"
  exit $((failed > 0))
}
