#!/usr/bin/env bash
# Planted cases for mint-token, the credential helper and gh-agent. A throwaway
# RSA key signs the JWT; a stub curl verifies it against the public key and
# plays GitHub's two endpoints; stub mint and gh record what they were given.
# shellcheck disable=SC2015  # ok() never fails, so A && ok || bad is if-then-else
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
export URZUAHQ_AGENTS_GITCONFIG="$tmp/no-gitconfig"

ok() { echo "  ok    $1"; }
bad() { echo "  FAIL  $1"; fail=1; }

cfg="$tmp/cfg"
mkdir -p "$cfg" "$tmp/bin"
openssl genrsa -out "$cfg/app.pem" 2048 2>/dev/null
openssl rsa -in "$cfg/app.pem" -pubout -out "$tmp/pub.pem" 2>/dev/null
chmod 600 "$cfg/app.pem"
chmod 700 "$cfg"
printf 'APP_ID=12345\n' > "$cfg/config"

cat > "$tmp/bin/curl" <<'STUB'
#!/usr/bin/env bash
set -uo pipefail
conf=$(cat)
jwt=$(printf '%s' "$conf" | sed -n 's/^header = "Authorization: Bearer \(.*\)"$/\1/p')
case " $* " in *"$jwt"*) echo "jwt in argv" >&2; exit 9 ;; esac
IFS=. read -r h c s <<< "$jwt"
unb() { local x; x=$(printf '%s' "$1" | tr '_-' '/+'); while [ $(( ${#x} % 4 )) -ne 0 ]; do x="$x="; done; printf '%s' "$x" | openssl base64 -d -A; }
unb "$s" > "$STUB_DIR/sig"
printf '%s.%s' "$h" "$c" | openssl dgst -sha256 -verify "$STUB_DIR/pub.pem" -signature "$STUB_DIR/sig" >/dev/null || { echo "bad signature" >&2; exit 22; }
unb "$c" > "$STUB_DIR/claims"
method="" data="" url=""
while [ "$#" -gt 0 ]; do
  case "$1" in -X) method="$2"; shift ;; --data) data="$2"; shift ;; -H|-K) shift ;; -*) ;; *) url="$1" ;; esac
  shift
done
printf '%s %s %s\n' "$method" "$url" "$data" >> "$STUB_DIR/calls"
[ "${STUB_REFUSE:-}" != 1 ] || exit 22
case "$method $url" in
  "GET https://api.test/orgs/urzuahq/installation") echo '{"id":777}' ;;
  "POST https://api.test/app/installations/777/access_tokens") echo '{"token":"ghs_test"}' ;;
  *) exit 22 ;;
esac
STUB
chmod +x "$tmp/bin/curl"

mint() { PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" URZUAHQ_AGENTS_CONFIG="$cfg/config" \
  URZUAHQ_AGENTS_API=https://api.test "$here/mint-token" "$@"; }

: > "$tmp/calls"
out=$(mint platform 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = ghs_test ] && grep -qx 'POST https://api.test/app/installations/777/access_tokens {"repositories":\["platform"\]}' "$tmp/calls"; then
  ok "a token scoped to one repository, signed by the key"
else bad "a token scoped to one repository (rc=$rc out=$out calls=$(cat "$tmp/calls"))"; fi

if jq -e '.iss == "12345" and (.exp - .iat) == 600' "$tmp/claims" >/dev/null; then
  ok "the JWT names the App and lives 10 minutes"
else bad "the JWT claims: $(cat "$tmp/claims")"; fi

: > "$tmp/calls"
mint >/dev/null 2>&1
if grep -qx 'POST https://api.test/app/installations/777/access_tokens {}' "$tmp/calls"; then
  ok "no repository named: the whole installation"
else bad "no repository named: $(cat "$tmp/calls")"; fi

out=$(mint 'bad/name' 2>&1); rc=$?
[ "$rc" -eq 2 ] && ok "a repository name with a slash is refused" || bad "bad repo name (rc=$rc $out)"

chmod 644 "$cfg/app.pem"; out=$(mint 2>&1); rc=$?; chmod 600 "$cfg/app.pem"
[ "$rc" -eq 2 ] && [[ "$out" == *"mode 644"* ]] && ok "a key readable by others is refused" || bad "key mode (rc=$rc $out)"

out=$(STUB_REFUSE=1 mint 2>&1); rc=$?
[ "$rc" -eq 3 ] && ok "GitHub refusing is exit 3" || bad "refusal (rc=$rc $out)"

printf 'APP_ID=abc\n' > "$cfg/config"; out=$(mint 2>&1); rc=$?
[ "$rc" -eq 2 ] && ok "a non-numeric APP_ID is refused" || bad "APP_ID (rc=$rc $out)"
printf 'APP_ID=12345\nTOKEN=x\n' > "$cfg/config"; out=$(mint 2>&1); rc=$?
[ "$rc" -eq 2 ] && ok "an unknown config key is refused" || bad "unknown key (rc=$rc $out)"
printf 'APP_ID=12345\r\nINSTALLATION_ID=777' > "$cfg/config"; out=$(mint 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ "$out" = ghs_test ] && ok "CRLF lines and no final newline are read" || bad "CRLF config (rc=$rc $out)"
printf 'APP_ID=12345\n' > "$cfg/config"
chmod 755 "$cfg"; out=$(mint 2>&1); rc=$?; chmod 700 "$cfg"
[ "$rc" -eq 2 ] && [[ "$out" == *"mode 700"* ]] && ok "a key directory others can enter is refused" || bad "key dir (rc=$rc $out)"

cat > "$tmp/bin/stub-mint" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$STUB_DIR/minted"
echo ghs_stub
STUB
chmod +x "$tmp/bin/stub-mint"

helper() { printf '%b' "$2" | STUB_DIR="$tmp" URZUAHQ_AGENTS_MINT="$tmp/bin/stub-mint" \
  "$here/git-credential-urzuahq-agents" "$1"; }

: > "$tmp/minted"
out=$(helper get 'protocol=https\nhost=github.com\npath=urzuahq/garita.git\n\n')
if [ "$out" = $'username=x-access-token\npassword=ghs_stub' ] && [ "$(cat "$tmp/minted")" = garita ]; then
  ok "helper: an urzuahq repository gets a token for that repository"
else bad "helper urzuahq (out=$out minted=$(cat "$tmp/minted"))"; fi

for c in 'protocol=https\nhost=github.com\npath=someone/else\n\n' \
         'protocol=https\nhost=github.com\n\n' \
         'protocol=https\nhost=example.com\npath=urzuahq/garita\n\n' \
         'protocol=http\nhost=github.com\npath=urzuahq/garita\n\n' \
         'protocol=https\nhost=github.com\npath=urzuahq/garita/extra\n\n'; do
  : > "$tmp/minted"
  out=$(helper get "$c")
  if [ -z "$out" ] && [ ! -s "$tmp/minted" ]; then ok "helper: no answer for $(printf '%b' "$c" | tr '\n' ' ')"
  else bad "helper answered $(printf '%b' "$c" | tr '\n' ' ')"; fi
done

cat > "$tmp/bin/fail-mint" <<'STUB'
#!/usr/bin/env bash
exit 3
STUB
chmod +x "$tmp/bin/fail-mint"
out=$(printf 'protocol=https\nhost=github.com\npath=urzuahq/garita\n\n' | URZUAHQ_AGENTS_MINT="$tmp/bin/fail-mint" \
  "$here/git-credential-urzuahq-agents" get 2>/dev/null)
[ "$out" = quit=1 ] && ok "helper: a failed mint tells git to stop, not prompt" || bad "helper failed mint (out=$out)"

: > "$tmp/minted"
out=$(helper get 'protocol=https\nhost=GitHub.com\npath=URZUAHQ/Garita/\n\n')
[ "$(cat "$tmp/minted")" = garita ] && ok "helper: host and org match without regard to case" || bad "helper case (out=$out)"

out=$(helper store 'protocol=https\nhost=github.com\npath=urzuahq/garita\n\n')
[ -z "$out" ] && ok "helper: store and erase are no-ops" || bad "helper store"

cat > "$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s|%s\n' "$GH_TOKEN" "$*"
STUB
chmod +x "$tmp/bin/gh"
git init -q "$tmp/repo" && git -C "$tmp/repo" remote add origin https://github.com/urzuahq/platform.git
: > "$tmp/minted"
out=$(cd "$tmp/repo" && PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" URZUAHQ_AGENTS_MINT="$tmp/bin/stub-mint" "$here/gh-agent" pr list)
if [ "$out" = 'ghs_stub|pr list' ] && [ "$(cat "$tmp/minted")" = platform ]; then
  ok "gh-agent: the checkout's repository, token in GH_TOKEN"
else bad "gh-agent (out=$out minted=$(cat "$tmp/minted"))"; fi

: > "$tmp/minted"
out=$(cd "$tmp" && PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" URZUAHQ_AGENTS_MINT="$tmp/bin/stub-mint" "$here/gh-agent" api user)
if [ "$out" = 'ghs_stub|api user' ] && [ "$(cat "$tmp/minted")" = "" ]; then
  ok "gh-agent: outside an urzuahq checkout, the whole installation"
else bad "gh-agent outside (out=$out minted=$(cat "$tmp/minted"))"; fi

ga() { (cd "$1" && shift && PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" URZUAHQ_AGENTS_MINT="$tmp/bin/stub-mint" "$here/gh-agent" "$@"); }
: > "$tmp/minted"; ga "$tmp/repo" pr create -R urzuahq/garita >/dev/null
[ "$(cat "$tmp/minted")" = garita ] && ok "gh-agent: -R wins over the checkout" || bad "gh-agent -R ($(cat "$tmp/minted"))"
: > "$tmp/minted"; ga "$tmp/repo" pr view --repo=https://github.com/URZUAHQ/urzua.git >/dev/null
[ "$(cat "$tmp/minted")" = urzua ] && ok "gh-agent: --repo= as a URL, any case" || bad "gh-agent --repo= ($(cat "$tmp/minted"))"
: > "$tmp/minted"; GH_AGENT_REPOS="garita platform" ga "$tmp/repo" api x >/dev/null
[ "$(cat "$tmp/minted")" = "garita platform" ] && ok "gh-agent: GH_AGENT_REPOS names the scope" || bad "gh-agent GH_AGENT_REPOS ($(cat "$tmp/minted"))"

gc="$tmp/gitconfig"
helper_config() { # helper values, one per argument
  local h
  printf '[credential "https://github.com"]\n\tuseHttpPath = true\n' > "$gc"
  for h in "$@"; do printf '\thelper = %s\n' "$h" >> "$gc"; done
}
guarded() { # want-exit description gh-args...
  local want="$1" desc="$2" got; shift 2
  : > "$tmp/minted"
  URZUAHQ_AGENTS_GITCONFIG="$gc" ga "$tmp/repo" "$@" >"$tmp/said" 2>"$tmp/err"; got=$?
  if [ "$got" -eq "$want" ] && { [ "$want" -eq 0 ] || { [ -s "$tmp/err" ] && [ ! -s "$tmp/minted" ]; }; }; then ok "gh-agent: $desc"
  else bad "gh-agent: $desc (want exit $want, got $got; $(cat "$tmp/err"))"; fi
}
helper_config "" "$here/git-credential-urzuahq-agents"
guarded 0 "the App's helper after a reset is accepted" pr list
helper_config "" "!/usr/bin/gh auth git-credential"
guarded 2 "gh's own helper is refused" pr list
helper_config "" "$here/git-credential-urzuahq-agents" "!/usr/bin/gh auth git-credential"
guarded 2 "gh's helper beside the App's is refused" pr list
helper_config "" "$here/git-credential-urzuahq-agents"
printf '[credential]\n\thelper = store\n' >> "$gc"
guarded 2 "a helper for every host is refused" pr list
helper_config
guarded 2 "a config with no helper is refused" pr list
echo '[broken' > "$gc"
guarded 2 "an unreadable config is refused" pr list
helper_config "" "$here/git-credential-urzuahq-agents"
guarded 2 "auth setup-git is refused" auth setup-git
guarded 2 "auth login is refused" auth login
guarded 2 "auth refresh is refused" auth refresh
guarded 2 "auth setup-git is refused behind a flag" auth --hostname=github.com setup-git
guarded 0 "auth status still runs" auth status
guarded 0 "a word like login outside auth is no matter" pr create --title "auth login"

secret=ghp_planted0123456789
helper_config "" "\"!f() { echo username=me; echo password=$secret; }; f\""
guarded 2 "a helper holding a password is refused" pr list
grep -q "$secret" "$tmp/err" "$tmp/said" && bad "gh-agent: a refusal prints the helper" || ok "gh-agent: a refusal does not print the helper"

helper_config "" "\"$here/git-credential-urzuahq-agents; !gh auth git-credential #/git-credential-urzuahq-agents\""
guarded 2 "a command that only ends in the App helper's name is refused" pr list

helper_config "" "$here/git-credential-urzuahq-agents" ""
guarded 2 "an empty helper after the App's is refused" pr list
helper_config "" "$here/git-credential-urzuahq-agents"
printf '[credential "https://gist.github.com"]\n\thelper =\n' >> "$gc"
guarded 0 "an empty helper for another host is accepted" pr list

helper_config "" "$here/git-credential-urzuahq-agents"
mv "$gc" "$tmp/included"
printf '[include]\n\tpath = included\n' > "$gc"
guarded 0 "the App's helper in an included file is accepted" pr list
printf '[credential "https://github.com"]\n\thelper = store\n' > "$tmp/personal"
{ printf '[include]\n\tpath = personal\n'; cat "$tmp/included"; } > "$gc"
guarded 2 "a personal helper in an included file is refused" pr list
helper_config "" "$here/git-credential-urzuahq-agents"
printf '[include]\n\tpath = no-such-file\n' >> "$gc"
guarded 0 "an include of a file that isn't there is accepted, as git does" pr list

rm -f "$gc"
guarded 0 "a host with no agents' git config is left alone" pr list
GIT_CONFIG_GLOBAL="$gc" guarded 2 "a missing config that GIT_CONFIG_GLOBAL names is refused" pr list
GIT_CONFIG_GLOBAL=/dev/null guarded 0 "a missing config that GIT_CONFIG_GLOBAL does not name is left alone" pr list

if [ "$fail" -eq 0 ]; then echo "identity: all cases passed"; else echo "identity: FAILURES"; fi
exit "$fail"
