# Agent identity

Coding agents act on urzuahq's repositories as the `urzuahq-agents` GitHub App, not as the
maintainer. The pull request's author and pusher is then the App's bot account. A maintainer
approval is a review by someone other than the author, which GitHub and garita (RFC-5 §2) can
count, and a bot's own review never fills a seat.

The App is installed on `urzua`, `garita`, `platform`, `agent-cli-kit` and `decision-agent-kit`.

| Permission | Level | For |
|---|---|---|
| Contents | write | pushing branches |
| Pull requests | write | opening, updating and commenting on pull requests |
| Workflows | write | changes under `.github/workflows/` |
| Issues | write | filing and linking issues |
| Actions, Checks, Commit statuses | read | CI results and logs |
| Metadata | read | required by GitHub |

It has no administration, secrets, environments, members or organization permission, so it
cannot change a ruleset, read a secret or touch the org. It holds no release secret: the release
Apps of RFC-1 R7 are separate and never on the devbox.

## Files

- `mint-token [repo...]` prints a 1-hour installation token, scoped to the named repositories,
  or to the whole installation when none is named. It signs a 10-minute JWT with the App's private
  key, and it never writes the token to disk. The JWT reaches curl on stdin, never in its
  arguments.
- `git-credential-urzuahq-agents` is a git credential helper. It answers only for
  `https://github.com/urzuahq/<repo>`, with a token for that one repository; git asks the next
  helper for anything else.
- `gh-agent <args>` runs `gh` with a token for the current checkout's urzuahq repository.
- `mint-remote <repo...>` is an ssh forced command on the devbox. It lets another host's key
  mint tokens for the named repositories and nothing else.
- `mint-over-ssh [repo...]` runs on that other host in place of `mint-token`, and asks
  `mint-remote` over ssh.
- `identity.test.sh` holds the planted cases: a throwaway key, and a stub GitHub that checks the
  signature.

## Setup on the devbox

The maintainer creates the App and its private key; nothing here creates either.

1. Place the key at `~/.config/urzuahq-agents/app.pem`, with the directory at mode 0700 and the
   file at 0600. `mint-token` refuses a key that other users can read.
2. Write `~/.config/urzuahq-agents/config`:

   ```
   APP_ID=<the App ID from the App's settings page>
   ```

   `INSTALLATION_ID=<n>` is optional; without it, `mint-token` looks up the urzuahq installation.
   `KEY_FILE=<path>` overrides the key's location.
3. The agents and the maintainer share one OS user, so the agents get a git config of their own,
   `~/.config/urzuahq-agents/gitconfig`, rather than a change to `~/.gitconfig`:

   ```
   [credential "https://github.com"]
   	useHttpPath = true
   	helper = /path/to/git-credential-urzuahq-agents
   [url "https://github.com/"]
   	insteadOf = git@github.com:
   	insteadOf = ssh://git@github.com/
   [core]
   	sshCommand = false
   [user]
   	name = urzuahq-agents[bot]
   	email = <id>+urzuahq-agents[bot]@users.noreply.github.com
   ```

   The agents' environment sets `GIT_CONFIG_GLOBAL=~/.config/urzuahq-agents/gitconfig` and
   `GIT_TERMINAL_PROMPT=0`; the maintainer's shell sets neither. The file does not include
   `~/.gitconfig`, so none of the maintainer's helpers or URL rewrites apply. SSH remotes are
   rewritten to HTTPS and SSH itself is disabled, so an agent's push never uses the
   maintainer's token or SSH key. A failed mint fails the push instead of prompting. `<id>` is
   the bot account's id, from `gh api /users/urzuahq-agents%5Bbot%5D --jq .id`.

   Each commit carries a `Requested-by:` trailer naming the person who directed the agent
   (garita RFC-5 §3).
4. Agents run `gh-agent` where they would run `gh`, and their environment has no `GH_TOKEN` of
   the maintainer's.

## Setup on a host without the key

The App's private key stays on the devbox. Another host gets tokens by ssh to the devbox, with a
key of its own that can run only `mint-remote` for the repositories its line names, and only
from that host's address:

```
restrict,from="<ip>",command="/home/<user>/.config/urzuahq-agents/bin/mint-remote decision-agent-kit" ssh-ed25519 AAAA... <host>-mint
```

The line goes in `~/.ssh/authorized_keys_urzuahq_mint`, which only a port of its own reads. When
the devbox's tailnet answers port 22 itself, connections there never reach OpenSSH, so OpenSSH
also listens on a second port bound to the tailnet address. A drop-in in `/etc/ssh/sshd_config.d/`
keeps port 22 as it was:

```
ListenAddress 0.0.0.0:22
ListenAddress [::]:22
ListenAddress <devbox tailnet ip>:2222

Match LocalPort 2222
	AllowUsers <user>@<other host's ip>
	AuthenticationMethods publickey
	PasswordAuthentication no
	KbdInteractiveAuthentication no
	AuthorizedKeysFile .ssh/authorized_keys_urzuahq_mint
	AuthorizedKeysCommand none
	AllowTcpForwarding no
	AllowAgentForwarding no
	AllowStreamLocalForwarding no
	X11Forwarding no
	PermitTTY no
	PermitTunnel no
	PermitUserRC no
Match all
```

`Match all` ends the block, because the drop-in is included before the rest of `sshd_config`. The
tailnet's policy must let the other host reach that port.

`restrict` turns off the terminal, forwarding and the agent. `mint-remote` runs `mint-token`
from its own directory with a clean environment, so nothing the login shell exports reaches it.
Copy both files into `bin/` from a merged commit; never link them into a checkout, whose branch
would then choose the code a remote key runs.

Whoever holds the key can mint fresh 1-hour tokens for those repositories, with all of the App's
permissions on them, until its line is removed. The devbox logs each mint to the journal under
`urzuahq-agents-mint`.

On the other host:

1. Make `~/.config/urzuahq-agents/` (mode 0700) holding the key `mint_ed25519` and a
   `known_hosts` with the devbox's host key. `mint-over-ssh` reads no other ssh config or
   known_hosts, so the user's agent and keys are never offered.
2. Write the agents' git config as in step 3 above, with the helper's path on this host.
3. The agents' environment also sets `URZUAHQ_AGENTS_MINT=<path>/mint-over-ssh` and
   `URZUAHQ_AGENTS_MINT_HOST=<user>@<devbox>` and `URZUAHQ_AGENTS_MINT_PORT=2222`, so the helper
   and `gh-agent` mint through it. Its `known_hosts` entry names the port:
   `[<devbox>]:2222 ssh-ed25519 ...`.
   `gh-agent` with no repository then gets the key's repositories, not the whole installation.

When the devbox is down, agents on the other host cannot push.

## Open question: the agent host's pull-request tools

The agent host's own pull-request tools (create, read, review, merge) act with whatever GitHub
credential the host holds, not the agent's git helper or `gh-agent`. Until they use an App token,
a pull request they open is still authored by the maintainer's account, and the maintainer
still cannot approve it. Someone must find out whether the host can take a token per project or
use a credential helper. If it can, it should mint through `mint-token`. If it cannot, agents
open pull requests with `gh-agent pr create` and keep the host's tools for linking and watching.
