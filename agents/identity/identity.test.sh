#!/usr/bin/env bash
# Planted cases for mint-token, the credential helper, gh-agent, and minting over ssh. A throwaway
# RSA key signs the JWT; a stub curl verifies it against the public key and
# plays GitHub's two endpoints; stub mint and gh record what they were given.
# shellcheck disable=SC2015  # ok() never fails, so A && ok || bad is if-then-else
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0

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

# mint-remote takes no override for its mint-token, so it runs from a copy beside a stub.
rdir="$tmp/remote"; mkdir -p "$rdir"; cp "$here/mint-remote" "$rdir/"
cat > "$rdir/mint-token" <<'STUB'
#!/usr/bin/env bash
d="$(dirname "$0")"
printf '%s\n' "$*" >> "$d/minted"
env > "$d/env"
echo ghs_stub
STUB
chmod +x "$rdir/mint-token"
remote() { SSH_ORIGINAL_COMMAND="$1" SECRET_FROM_BASHRC=leak URZUAHQ_AGENTS_MINT=/bin/false \
  "$rdir/mint-remote" decision-agent-kit Urzua 2>&1; }
: > "$rdir/minted"; out=$(remote 'mint-token decision-agent-kit'); rc=$?
[ "$rc" -eq 0 ] && [ "$out" = ghs_stub ] && [ "$(cat "$rdir/minted")" = decision-agent-kit ] \
  && ok "mint-remote: an allowed repository is minted, by the mint-token beside it" || bad "mint-remote allowed (rc=$rc $out)"
! grep -q -e SECRET_FROM_BASHRC -e URZUAHQ_AGENTS "$rdir/env" && grep -qx 'PATH=/usr/bin:/bin' "$rdir/env" \
  && ok "mint-remote: mint-token gets a clean environment" || bad "mint-remote env ($(cat "$rdir/env"))"
: > "$rdir/minted"; remote 'mint-token' >/dev/null
[ "$(cat "$rdir/minted")" = "decision-agent-kit urzua" ] && ok "mint-remote: none named is every allowed one" \
  || bad "mint-remote none named ($(cat "$rdir/minted"))"
: > "$rdir/minted"; remote $'mint-token\tDECISION-agent-kit  decision-agent-kit' >/dev/null
[ "$(cat "$rdir/minted")" = decision-agent-kit ] && ok "mint-remote: names match without regard to case, once each" \
  || bad "mint-remote case and repeats ($(cat "$rdir/minted"))"
long="mint-token$(printf ' urzua%.0s' $(seq 200))"
for c in 'mint-token platform' 'mint-token decision-agent-kit platform' 'mint-token decision-agent-kit;id' \
         'bash -c id' 'mint-token ../garita' $'mint-token decision-agent-kit\nid' $'mint-token d\xc3\xa9cision-agent-kit' \
         '/usr/bin/mint-token urzua' '' "$long"; do
  : > "$rdir/minted"; out=$(remote "$c"); rc=$?
  [ "$rc" -eq 2 ] && [ ! -s "$rdir/minted" ] && ok "mint-remote: refuses $(printf '%q' "${c:0:60}")" \
    || bad "mint-remote ran $(printf '%q' "${c:0:60}") (rc=$rc $out)"
done
: > "$rdir/minted"; out=$(SSH_ORIGINAL_COMMAND='mint-token' "$rdir/mint-remote" 2>&1); rc=$?
[ "$rc" -eq 2 ] && [ ! -s "$rdir/minted" ] && ok "mint-remote: a key allowed no repositories mints nothing" \
  || bad "mint-remote no allowlist (rc=$rc $out)"

# The stub ssh plays the far host: it runs mint-remote as sshd would, with the client's command.
cat > "$tmp/bin/ssh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" > "$STUB_DIR/ssh-args"
timeout 2 cat > "$STUB_DIR/ssh-stdin"
while [ "$#" -gt 0 ]; do
  case "$1" in -F|-i|-o|-p) shift 2 ;; -T|-n) shift ;; *) break ;; esac
done
shift
[ -z "${STUB_REPLY:-}" ] || { printf '%b' "$STUB_REPLY"; exit 0; }
SSH_ORIGINAL_COMMAND="$*" exec "$STUB_REMOTE" decision-agent-kit
STUB
chmod +x "$tmp/bin/ssh"
sdir="$tmp/ssh-cfg"; mkdir -p "$sdir"; : > "$sdir/mint_ed25519"; : > "$sdir/known_hosts"
viassh() { PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" STUB_REMOTE="$rdir/mint-remote" URZUAHQ_AGENTS_DIR="$sdir" \
  URZUAHQ_AGENTS_MINT_HOST="${HOST_OVERRIDE-beau@keyhost}" "$here/mint-over-ssh" "$@" 2>&1; }
: > "$rdir/minted"; out=$(printf 'PR BODY\n' | viassh decision-agent-kit); rc=$?
args=$(cat "$tmp/ssh-args")
if [ "$rc" -eq 0 ] && [ "$out" = ghs_stub ] && [ "$(cat "$rdir/minted")" = decision-agent-kit ] \
  && [[ "$args" == "-F none -T -n -p 22 "* ]] && [[ "$args" == *"BatchMode=yes"* ]] && [[ "$args" == *"IdentitiesOnly=yes"* ]] \
  && [[ "$args" == *"StrictHostKeyChecking=yes"* ]] && [[ "$args" == *"GlobalKnownHostsFile=/dev/null"* ]] \
  && [[ "$args" == *" beau@keyhost mint-token decision-agent-kit" ]]; then
  ok "mint-over-ssh: a token through the far host's mint-remote, with no user ssh config"
else bad "mint-over-ssh (rc=$rc out=$out args=$args)"; fi
[ ! -s "$tmp/ssh-stdin" ] && ok "mint-over-ssh: the caller's stdin never reaches the far host" || bad "mint-over-ssh stdin ($(cat "$tmp/ssh-stdin"))"
: > "$rdir/minted"; out=$(viassh platform); rc=$?
[ "$rc" -eq 2 ] && [ ! -s "$rdir/minted" ] && ok "mint-over-ssh: the far host's allowlist holds" || bad "mint-over-ssh allowlist (rc=$rc $out)"
out=$(STUB_REPLY='ghs_a\nprotocol=http\n' viassh); rc=$?
[ "$rc" -eq 2 ] && [[ "$out" != *ghs_a* ]] && ok "mint-over-ssh: a reply that isn't one token is refused" || bad "mint-over-ssh reply (rc=$rc $out)"
out=$(URZUAHQ_AGENTS_MINT_PORT=2222 viassh decision-agent-kit); rc=$?
[ "$rc" -eq 0 ] && [[ "$(cat "$tmp/ssh-args")" == "-F none -T -n -p 2222 "* ]] && ok "mint-over-ssh: URZUAHQ_AGENTS_MINT_PORT picks the port" \
  || bad "mint-over-ssh port (rc=$rc $(cat "$tmp/ssh-args"))"
for p in 0 65536 22x -1 ' 22' '2222 -oProxyCommand=x'; do
  rm -f "$tmp/ssh-args"; out=$(URZUAHQ_AGENTS_MINT_PORT="$p" viassh); rc=$?
  [ "$rc" -eq 2 ] && [ ! -e "$tmp/ssh-args" ] && ok "mint-over-ssh: refuses port $(printf '%q' "$p")" || bad "mint-over-ssh port $p (rc=$rc $out)"
done
rm -f "$tmp/ssh-args"; out=$(viassh 'a b'); rc=$?
[ "$rc" -eq 2 ] && [ ! -e "$tmp/ssh-args" ] && ok "mint-over-ssh: a bad name is refused before ssh" || bad "mint-over-ssh name (rc=$rc $out)"
rm -f "$tmp/ssh-args"; out=$(HOST_OVERRIDE='-oProxyCommand=x' viassh); rc=$?
[ "$rc" -eq 2 ] && [ ! -e "$tmp/ssh-args" ] && ok "mint-over-ssh: a host that reads as an option is refused" || bad "mint-over-ssh host (rc=$rc $out)"

if [ "$fail" -eq 0 ]; then echo "identity: all cases passed"; else echo "identity: FAILURES"; fi
exit "$fail"
