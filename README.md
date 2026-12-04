# vaslv/composer-release

Release helper for Composer projects. It looks at your existing git tags,
offers the next patch / minor / major version, then tags and (optionally)
pushes — so you never have to check what the last version was before cutting a
release. It asks on a terminal and takes flags everywhere else, so agents and
scripts can run it without a single question.

The git tag is the only source of truth. A release writes no files and creates
no release commit: nothing in the working tree records the version, so nothing
can drift from the tag or conflict on a merge.

```
Current version: v1.4.2

Select next version:
  1) patch  → v1.4.3
  2) minor  → v1.5.0
  3) major  → v2.0.0
  4) custom
  q) quit
```

## Requirements

- bash and git available in `PATH`
- Composer 2.x (to install the plugin; the release script itself never shells
  out to composer)

## Installation

```bash
composer require --dev vaslv/composer-release
```

The package is a Composer plugin, so on first install Composer will ask whether
you trust it. Answer `y`, or allow it up front:

```bash
composer config allow-plugins.vaslv/composer-release true
```

## Usage

The plugin registers a native Composer command:

```bash
composer release
```

The script is also exposed through `vendor/bin`, so these work too:

```bash
vendor/bin/release
composer exec release
```

### Options

Every question has a flag; a flag skips its question.

| Option | Effect |
|---|---|
| `--bump=patch\|minor\|major` | Bump the latest version instead of picking from the menu. |
| `--set-version=X.Y.Z` | Release exactly this version. Give it without a prefix; the repository's existing prefix is applied. |
| `--push` | Push the branch and the tag without asking. |
| `--no-push` | Do not push and do not ask. |
| `-y`, `--yes` | Answer yes to `Proceed?` and to the not-on-`main` question. |
| `-n`, `--no-interaction` | Never ask, even on a terminal (Composer's global option, forwarded). |
| `--allow-container-push` | Allow pushing from inside a container ([below](#containers)). |
| `-h`, `--help` | Show usage. |

The option is `--set-version`, not `--version`: Composer reserves `--version`
for itself and prints its own version instead of running the command.

### Without a terminal (agents, CI)

When stdin is not a terminal, or with `-n`, the command never asks. It then
needs `--bump` or `--set-version`, and `--yes`; a missing one is an error with
exit code 2 that lists the flags to pass, and nothing is created. Without
`--push` it creates the tag only. Unattended, or with `--push`, an `origin`
that cannot be fetched stops the release before anything is created: the next
version and the branch check both depend on it.

What an agent runs:

```bash
composer release --bump=minor --yes
```

```
Release summary
  tag:     1.5.0
  commit:  4713764…
  pushed:  no (no --push given)
  push:    git push --atomic origin main 1.5.0
```

The summary is printed on stdout (progress and warnings go to stderr). When an
`origin` remote exists it carries the exact push command, shell-escaped, so
whoever is allowed to push can run it as is. Add `--push` only when pushing
from where the command runs is intended; `--push` without an `origin` remote
is refused before anything is created.

If the push itself fails, the tag stays local: the summary says so, adds the
`git tag -d` command to undo it, and the command exits `1`.

Exit codes: `0` released, quit or aborted at a prompt; `1` refused (dirty tree,
detached HEAD, not-`main` question declined, origin unreachable, branch behind
or diverged, tag exists) or the push failed; `2` wrong or missing options.

### Containers

Releases are pushed from the host, where the developer's SSH keys and identity
live. Inside a container — detected by `LARAVEL_SAIL`, `/.dockerenv`,
`/run/.containerenv` or a container entry in `/proc/1/cgroup` — the command
does not offer to push: it creates the tag and prints the push command to run
on the host. `--push` in a container is refused before anything is created.
Pass `--allow-container-push` together with `--push` (or answer the question)
when the container is meant to push.

```bash
./vendor/bin/sail composer release --bump=patch --yes
git push --atomic origin main 1.4.3     # then, on the host
```

## What it does

1. Refuses to run with a dirty working tree or on a detached HEAD; asks (or
   needs `--yes`) when you are not on `main`/`master`.
2. Fetches tags and the current branch from `origin` (when the remote exists).
   A branch that is behind `origin/<branch>` or has diverged from it is refused
   before anything is created; a branch that is ahead, or not on `origin` yet,
   is fine. If `origin` cannot be fetched, an unattended run or one with
   `--push` stops; on a terminal without `--push` it warns, compares with the
   last fetched `origin/<branch>` if there is one, and says so if there is
   none.
3. Finds the latest semver tag — `1.2.3` and `v1.2.3` styles are both
   supported, mixed styles compare correctly, and the existing prefix is
   preserved.
4. Lets you pick patch / minor / major / custom for the next version, or takes
   `--bump` / `--set-version`.
5. Creates an annotated tag on `HEAD`, its message defaulting to the tag itself
   and configurable (see below). That is the whole release: no file is written
   and no commit is made.
6. Pushes the branch and the tag to `origin` in one atomic push — after
   checking the tag points at `HEAD`, and only on an explicit yes or `--push`;
   from a container only with `--allow-container-push`. The branch goes along even though nothing was
   committed — the tagged commit may simply not be on `origin` yet, and an
   atomic push never leaves a tag pointing at a commit nobody can fetch.
7. Prints a summary: tag, commit, whether it was pushed and why not, and the
   push command when there is an `origin` to push to.

Every destructive step needs an explicit yes, typed or passed as a flag.

If `composer.json` still commits a `version` field, the command prints a
warning. It does not touch the field — see below.

## Configuring the tag message

By default the annotated tag carries the tag as its message (`v1.2.3`), and
the command warns that no template is set. Set a template once per repository
to use your own wording instead:

```bash
git config release.tagMessage 'Release {tag}'
```

- `{tag}` is replaced with the tag being created, prefix included.
- A template without the placeholder is used verbatim — handy for a fixed
  message like `ship it`.
- The template is never evaluated: `$(...)`, backticks and `$VAR` end up in the
  message as literal text.
- Add `--global` to apply it to every repository, or drop the setting with
  `git config --unset release.tagMessage`.

## Migrating from 0.1.x

0.1.x updated a `version` field in `composer.json` and made a
`chore(release): <tag>` commit whenever the project committed one. 0.2.0 drops
that entirely: the release is always tag-only.

If your project commits the field:

```bash
composer config --unset version
composer update --lock          # refresh the lock file's content hash
```

Removing the field changes `composer.json`, which changes the hash recorded in
`composer.lock`; without the second command `composer validate` reports the
lock file as out of date.

Nothing else is required — a project that never committed the field already
behaved this way.

## Getting the version into a deployed application

A library needs no follow-up: Packagist derives the version from the tag. An
application does, because the deployed artifact has no tags. Pass the tag in at
build time and bake it into the image — that is the whole recipe.

`Dockerfile`, as the **last** layers so a version bump invalidates nothing
above them:

```dockerfile
ARG APP_VERSION=dev
ARG VCS_REF=
ARG BUILD_DATE=

ENV APP_VERSION=${APP_VERSION}

LABEL org.opencontainers.image.version="${APP_VERSION}" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.created="${BUILD_DATE}"
```

CI (GitLab shown; GitHub Actions is the same with `github.ref_name` /
`github.sha`) — note the single variable feeding both the image tag and the
build argument, so the two can never disagree:

```yaml
- export APP_VERSION="${CI_COMMIT_TAG:-$CI_COMMIT_SHORT_SHA}"
- export IMAGE="$REGISTRY/$PROJECT:$APP_VERSION"
- >-
  docker build
  --build-arg APP_VERSION="$APP_VERSION"
  --build-arg VCS_REF="$CI_COMMIT_SHA"
  --build-arg BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  -t "$IMAGE" .
```

In a Laravel application, read it in `config/app.php` — `env()` must be called
inside the config file, because `php artisan config:cache` does not load `.env`
at all and a runtime `env()` would return `null` silently, only in production:

```php
'version' => env('APP_VERSION') ?: null,
```

Two traps worth stating outright:

- **Do not put `APP_VERSION` in `.env`.** Laravel's dotenv is immutable and
  leaves an already-set process variable alone, so the value baked into the
  image always wins and the `.env` entry is ignored without a word.
- **Keep the version a property of the artifact, not of the run.** Passing it
  as a runtime environment variable instead of a build argument means the same
  image reports different versions depending on how it was started.

What a running container actually is:

```bash
docker inspect <container> --format '{{index .Config.Labels "org.opencontainers.image.version"}}'
```

## Development

```bash
composer install
composer analyse         # PHPStan, level max
composer test            # PHPUnit smoke tests for the plugin wiring
composer test-shell      # bats end-to-end tests for the release script
```

The two suites stay separate commands on purpose: `composer test` needs only
PHP, while `test-shell` needs [bats](https://bats-core.readthedocs.io) and
`script` (util-linux, for the interactive tests' terminal) and runs the actual
script against throwaway git repositories.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## License

MIT
