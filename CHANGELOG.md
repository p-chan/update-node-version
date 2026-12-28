# Changelog

## [0.6.0](https://github.com/p-chan/update-node-version/compare/v0.5.0...v0.6.0) (2026-12-28)


### ⚠ BREAKING CHANGES

* `cooldown` now defaults to `0` instead of `3`. To keep waiting three days, set `cooldown: 3`.

### Features

* change the default `cooldown` to 0 ([#18](https://github.com/p-chan/update-node-version/issues/18)) ([e6f066e](https://github.com/p-chan/update-node-version/commit/e6f066e385daf50c02408c3e565fa04de778a9e7))

## [0.5.0](https://github.com/p-chan/update-node-version/compare/v0.4.0...v0.5.0) (2026-12-18)


### ⚠ BREAKING CHANGES

* `track: major` is removed. To stay on the current major version, remove `track` and remove `major` from `update-types`, such as `minor, patch`.

### Features

* replace `track: major` with `update-types: minor, patch` ([#14](https://github.com/p-chan/update-node-version/issues/14)) ([a526327](https://github.com/p-chan/update-node-version/commit/a52632749f42395594d9469d050e29d5f9054897))


### Bug Fixes

* update within a major version newer than the track ([#13](https://github.com/p-chan/update-node-version/issues/13)) ([fd82515](https://github.com/p-chan/update-node-version/commit/fd82515ef9e277600346315343ffb41545d16865))

## [0.4.0](https://github.com/p-chan/update-node-version/compare/v0.3.0...v0.4.0) (2026-12-18)


### Features

* add the `update-types` input ([#9](https://github.com/p-chan/update-node-version/issues/9)) ([33ec57c](https://github.com/p-chan/update-node-version/commit/33ec57ceb3e11ca2643fc70c1ee4a2c1330d46dc))
* skip versions whose pull requests were closed ([#11](https://github.com/p-chan/update-node-version/issues/11)) ([57fa6f9](https://github.com/p-chan/update-node-version/commit/57fa6f9442758b007ef71e5f24d48ea9ea59631e))

## [0.3.0](https://github.com/p-chan/update-node-version/compare/v0.2.1...v0.3.0) (2026-12-18)


### ⚠ BREAKING CHANGES

* `track` no longer defaults to `major`. Set it to `major`, `lts` or `latest`.

### Features

* require the `track` input ([#7](https://github.com/p-chan/update-node-version/issues/7)) ([465fe57](https://github.com/p-chan/update-node-version/commit/465fe5742d9d7554971c628e22a41f0adf928207))

## [0.2.1](https://github.com/p-chan/update-node-version/compare/v0.2.0...v0.2.1) (2026-12-17)


### Bug Fixes

* use `chore` type in pull request titles ([#5](https://github.com/p-chan/update-node-version/issues/5)) ([540e454](https://github.com/p-chan/update-node-version/commit/540e454a4a9ace9a50029ea118eee02d6d7e7807))

## [0.2.0](https://github.com/p-chan/update-node-version/compare/v0.1.0...v0.2.0) (2026-12-17)


### Features

* use Dependabot-style pull request titles ([#3](https://github.com/p-chan/update-node-version/issues/3)) ([77c0f77](https://github.com/p-chan/update-node-version/commit/77c0f778ec80952994248e6e6695dbad7cfc10fb))

## 0.1.0 (2026-12-16)


### Features

* add action to update .node-version ([#1](https://github.com/p-chan/update-node-version/issues/1)) ([a42a71e](https://github.com/p-chan/update-node-version/commit/a42a71eb5e56d44b0dce2bb1b7249d19d11b76d3))
