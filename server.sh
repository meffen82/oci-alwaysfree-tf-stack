#!/usr/bin/env bash
# ABOUTME: Manages several OCI servers from one checkout of this stack.
# ABOUTME: Each server keeps its own settings and state in servers/<name>/.

set -euo pipefail

usage() {
    cat <<'EOF'
Usage:
  ./server.sh list                        Show the configured servers
  ./server.sh new <name>                  Create settings for a new server
  ./server.sh <name> init                 Install the Terraform provider
  ./server.sh <name> plan [options]       Show what would change
  ./server.sh <name> apply [options]      Create or change the server
  ./server.sh <name> output [options]     Show IP address and IDs
  ./server.sh <name> destroy [options]    Delete the server
EOF
}

die() { printf 'Error: %s\n' "$1" >&2; exit 1; }

check_name() {
    [[ "$1" =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "invalid server name '$1' (use lowercase letters, digits and hyphens)"
    case "$1" in
        list|new|help) die "'$1' is a reserved word, choose another server name" ;;
    esac
}

cd "$(dirname "${BASH_SOURCE[0]}")"

case "${1:-}" in
    ""|-h|--help|help)
        usage
        exit 0
        ;;
    list)
        for dir in servers/*/; do
            [[ -f "${dir}terraform.tfvars" ]] && basename "$dir"
        done
        exit 0
        ;;
    new)
        [[ $# -eq 2 ]] || { usage >&2; exit 1; }
        check_name "$2"
        [[ ! -e "servers/$2" ]] || die "servers/$2 already exists"
        umask 077
        mkdir -p "servers/$2"
        {
            cat terraform.tfvars.example
            printf '\n# Profile in ~/.oci/config that holds the API key for this account.\n'
            printf 'oci_profile = "%s"\n' "$2"
        } >"servers/$2/terraform.tfvars"
        printf 'Created servers/%s/terraform.tfvars. Edit it, then run: ./server.sh %s plan\n' "$2" "$2"
        exit 0
        ;;
esac

[[ $# -ge 2 ]] || { usage >&2; exit 1; }
name=$1
command=$2
shift 2
check_name "$name"

dir="servers/$name"
[[ -f "$dir/terraform.tfvars" ]] || die "no server '$name' (create it with: ./server.sh new $name)"

# Terraform loads these from the root for every server, which would mix settings.
for file in terraform.tfvars terraform.tfvars.json *.auto.tfvars *.auto.tfvars.json; do
    [[ ! -e "$file" ]] || die "$file in the project root would apply to every server; move it to servers/<name>/terraform.tfvars"
done

# State and settings are fixed by the server name; saved plan files could belong to another server.
for arg in "$@"; do
    case "$arg" in
        -state*|--state*|-var-file*|--var-file*|-backup*|--backup*)
            die "$arg is not allowed, the server name selects settings and state" ;;
        -*) ;;
        *) [[ "$command" == output ]] || die "unexpected argument '$arg' (write options as -option=value)" ;;
    esac
done

export TF_WORKSPACE=default
state="-state=$PWD/$dir/terraform.tfstate"
vars="-var-file=$PWD/$dir/terraform.tfvars"

case "$command" in
    init)               exec terraform init "$@" ;;
    plan|apply|destroy) printf 'Server: %s\n' "$name" >&2
                        exec terraform "$command" "$state" "$vars" "$@" ;;
    output)             exec terraform output "$state" "$@" ;;
    *)                  usage >&2; exit 1 ;;
esac
