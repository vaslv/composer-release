# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Public API surface

The `composer release` command (also `vendor/bin/release`): its options, exit
codes, the `release.tagMessage` git setting, and the `Release summary` block it
prints. The PHP classes only register the command and are not an API.

## [1.0.1] - 2026-12-14

### Changed

- Development: the test suite also runs on PHPUnit 13 (`^9.6 || ^13.0`);
  PHPUnit 9.6 stays for PHP 7.4–8.3. Nothing changes for consumers.

## [1.0.0] - 2026-12-04

The API is now considered stable: from here on, breaking changes only come
with a new major version. Projects requiring `^0.3` need to switch to `^1.0`
(`composer require --dev vaslv/composer-release:^1.0`).

### Added

- Non-interactive mode for agents and scripts: `--bump=patch|minor|major` or
  `--set-version=X.Y.Z`, `--push` / `--no-push`, `-y` / `--yes`, and
  `-n` / `--no-interaction` to force it on a terminal.
- Without a terminal on stdin, a missing answer is a clear error (exit code 2)
  listing the flags to pass, instead of a `read` that silently got an empty
  answer.
- Container detection (`LARAVEL_SAIL`, `/.dockerenv`, `/run/.containerenv`,
  `/proc/1/cgroup`): pushing is neither offered nor done from inside a
  container; the tag is created and the push command is printed for the host.
  `--allow-container-push` overrides it.
- `origin/<branch>` is fetched before anything is created; a branch that is
  behind or has diverged from it is refused.
- `--push` without an `origin` remote is refused before anything is created.
- A failed push still prints the summary, says the tag exists only locally,
  gives the `git tag -d` undo command, and exits `1`.
- The tag is checked to point at `HEAD` before it is pushed.
- A warning with the `git config release.tagMessage 'Release {tag}'` hint when
  no tag message template is set.
- A closing `Release summary` on stdout: tag, commit, whether it was pushed
  and why not, and the exact, shell-escaped `git push --atomic` command when
  an `origin` remote exists.
- `--help`.

### Changed

- An `origin` that cannot be fetched stops an unattended run, or one with
  `--push`, before anything is created; previously a failed tag fetch only
  warned and the next version was computed from local tags. On a terminal
  without `--push` it still warns and continues.
- With stdin not a terminal (a pipe, `/dev/null`) the command no longer reads
  answers from stdin: pass flags instead. Piping answers, e.g.
  `printf '1\ny\n' | composer release`, now fails with exit code 2 and the list
  of flags to pass.

## [0.3.0] - 2026-08-17

### Added

- Configurable annotated tag message: `git config release.tagMessage 'Release {tag}'`.
  `{tag}` is replaced with the new tag; the template is never evaluated.

## [0.2.0] - 2026-08-16

### Changed

- **Breaking:** the release is tag-only. `composer.json`'s `version` field is no
  longer updated and no release commit is created; a committed `version` field
  triggers a warning with migration steps.

## [0.1.0] - 2026-07-18

### Added

- Initial release: `composer release` picks the next patch / minor / major /
  custom version from existing semver tags, keeps the tag prefix, creates an
  annotated tag and optionally pushes the branch and the tag atomically.

[Unreleased]: https://github.com/vaslv/composer-release/compare/1.0.1...HEAD
[1.0.1]: https://github.com/vaslv/composer-release/compare/1.0.0...1.0.1
[1.0.0]: https://github.com/vaslv/composer-release/compare/0.3.0...1.0.0
[0.3.0]: https://github.com/vaslv/composer-release/compare/0.2.0...0.3.0
[0.2.0]: https://github.com/vaslv/composer-release/compare/0.1.0...0.2.0
[0.1.0]: https://github.com/vaslv/composer-release/releases/tag/0.1.0
