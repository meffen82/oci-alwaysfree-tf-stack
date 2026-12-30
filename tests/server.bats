#!/usr/bin/env bats

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
  ROOT="$BATS_TEST_TMPDIR/root"
  mkdir -p "$ROOT" "$BATS_TEST_TMPDIR/bin"
  cp "$REPO_ROOT/server.sh" "$REPO_ROOT/terraform.tfvars.example" "$ROOT/"
  printf '#!/usr/bin/env bash\nprintf "workspace=%%s\\n" "$TF_WORKSPACE"\nprintf "arg=%%s\\n" "$@"\n' >"$BATS_TEST_TMPDIR/bin/terraform"
  chmod +x "$BATS_TEST_TMPDIR/bin/terraform"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "new creates private settings that name their own OCI profile" {
  run "$ROOT/server.sh" new alice
  [ "$status" -eq 0 ]
  grep -qx 'oci_profile = "alice"' "$ROOT/servers/alice/terraform.tfvars"
  [ -z "$(find "$ROOT/servers/alice" -perm /077)" ]
  run "$ROOT/server.sh" list
  [ "$output" = "alice" ]
}

@test "new never overwrites an existing server" {
  "$ROOT/server.sh" new alice
  echo keep >"$ROOT/servers/alice/terraform.tfvars"
  run "$ROOT/server.sh" new alice
  [ "$status" -ne 0 ]
  [ "$(cat "$ROOT/servers/alice/terraform.tfvars")" = keep ]
}

@test "each server uses only its own state and settings" {
  "$ROOT/server.sh" new alice
  "$ROOT/server.sh" new bob
  run "$ROOT/server.sh" bob apply -target=x
  [ "$status" -eq 0 ]
  [[ "$output" == *"workspace=default"* ]]
  [[ "$output" == *"arg=-state=$ROOT/servers/bob/terraform.tfstate"* ]]
  [[ "$output" == *"arg=-var-file=$ROOT/servers/bob/terraform.tfvars"* ]]
  [[ "$output" == *"arg=-target=x"* ]]
  [[ "$output" != *alice* ]]
}

@test "unknown servers and unsafe names are rejected" {
  run "$ROOT/server.sh" nobody plan
  [ "$status" -ne 0 ]
  run "$ROOT/server.sh" ../alice plan
  [ "$status" -ne 0 ]
  run "$ROOT/server.sh" new list
  [ "$status" -ne 0 ]
}

@test "shared root settings and state overrides are rejected" {
  "$ROOT/server.sh" new alice
  run "$ROOT/server.sh" alice plan -state=other.tfstate
  [ "$status" -ne 0 ]
  run "$ROOT/server.sh" alice apply saved.tfplan
  [ "$status" -ne 0 ]
  touch "$ROOT/terraform.tfvars"
  run "$ROOT/server.sh" alice plan
  [ "$status" -ne 0 ]
}
