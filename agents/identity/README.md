# Agent identity

Coding agents act on urzuahq's repositories as the `urzuahq-agents` GitHub App, not as the
maintainer. The pull request's author and pusher is then the App's bot account. A maintainer
approval is a review by someone other than the author, which GitHub and garita (RFC-5 §2) can
count, and a bot's own review never fills a seat.

The App is installed on every urzuahq repository.

| Permission | Level | For |
|---|---|---|
| Contents | write | pushing branches |
| Pull requests | write | opening, updating and commenting on pull requests |
| Workflows | write | changes under `.github/workflows/` |
| Issues | write | filing and linking issues |
| Actions | write | re-running CI jobs |
| Checks, Commit statuses | read | CI results and logs |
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
- `gh-agent <args>` runs `gh` with a token for the current checkout's urzuahq repository. It stops
  with an error while the agents' git config names any credential helper but the App's.
- `identity.test.sh` holds the planted cases: a throwaway key, and a stub GitHub that checks the
  signature.

## Setup on the devbox

The maintainer creates the App and its private keys; nothing here creates either. Each host
gets a key of its own, so one can be revoked without the others. A key cannot be narrowed: any of
them can mint for every repository the App is installed on.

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
   	helper =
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

   Never run `gh auth setup-git` or `gh auth login` with this config active: `gh` replaces the
   helper with its own login, and every push after that is recorded as the maintainer's. A read-only
   file doesn't stop it. `gh-agent` refuses both commands and checks the file, with any it includes,
   on every run. The config may name no other helper at all, not even for gist or another host such as
   gitlab, or `gh-agent` refuses. It can't see a shell where `GIT_CONFIG_GLOBAL` isn't set, or a repository's own
   `credential.helper`. To see who pushed, read `gh-agent api "repos/urzuahq/<repo>/activity"`.

   Each commit carries a `Requested-by:` trailer naming the person who directed the agent
   (garita RFC-5 §3).
4. Agents run `gh-agent` where they would run `gh`, and their environment has no `GH_TOKEN` of
   the maintainer's.

## Open question: the agent host's pull-request tools

The agent host's own pull-request tools (create, read, review, merge) act with whatever GitHub
credential the host holds, not the agent's git helper or `gh-agent`. Until they use an App token,
a pull request they open is still authored by the maintainer's account, and the maintainer
still cannot approve it. Someone must find out whether the host can take a token per project or
use a credential helper. If it can, it should mint through `mint-token`. If it cannot, agents
open pull requests with `gh-agent pr create` and keep the host's tools for linking and watching.
