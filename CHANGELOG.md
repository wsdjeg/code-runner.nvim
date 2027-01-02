# Changelog

## [2.0.1](https://github.com/wsdjeg/code-runner.nvim/compare/v2.0.0...v2.0.1) (2027-01-02)


### Documentation

* fix two-step runner example in README ([657cf6b](https://github.com/wsdjeg/code-runner.nvim/commit/657cf6b22e056119f80c1b8afce6e4ce6baf9516))

## [2.0.0](https://github.com/wsdjeg/code-runner.nvim/compare/v1.1.0...v2.0.0) (2027-01-02)


### ⚠ BREAKING CHANGES

* remove task code, let tasks.nvim call open()

### Features

* **picker:** add picker.nvim source to focus or stop jobs ([5e57ef8](https://github.com/wsdjeg/code-runner.nvim/commit/5e57ef8f1b365e03e9c6e7a8590cee1f937ff9ed))
* **runner:** add keep and show options for background jobs ([1b8a92f](https://github.com/wsdjeg/code-runner.nvim/commit/1b8a92f5f468bc6bb7cca5a82504e93f5c707eb3))
* support output transform ([0a2e00d](https://github.com/wsdjeg/code-runner.nvim/commit/0a2e00d8d7973fb267a1395cdf8317eb243c0730))
* support runner encoding and handle as text ([ade95a7](https://github.com/wsdjeg/code-runner.nvim/commit/ade95a7260f49248b9dd0126dd797668dda64f5e))


### Bug Fixes

* **runner:** show kept job when it is the current job ([bde110c](https://github.com/wsdjeg/code-runner.nvim/commit/bde110cbc5dabbc2e773e47caf255246b18ab49d))
* **syntax:** highlight the [Error] message body ([8ce4000](https://github.com/wsdjeg/code-runner.nvim/commit/8ce4000edbc85747e201471d8ed0248fbd526afd))
* **syntax:** load output highlighting from syntax/nvim-code-runner.lua ([62ef56a](https://github.com/wsdjeg/code-runner.nvim/commit/62ef56a4ee5669c67cb9933c0b5603f7e2eb9800))
* **task:** pass encoding option through to job ([1064aec](https://github.com/wsdjeg/code-runner.nvim/commit/1064aec9f2c41c890b7a079455513f1e0acda68f))
* update release-please-action ([d05ce1f](https://github.com/wsdjeg/code-runner.nvim/commit/d05ce1fc768ad8868bb1330f5eb88b7ce01d6fcf))


### Code Refactoring

* remove task code, let tasks.nvim call open() ([13dc522](https://github.com/wsdjeg/code-runner.nvim/commit/13dc522816d97d3320d281cec7f8eefb8cf577cc))
* **syntax:** install output buffer highlighting from lua ([1def2a4](https://github.com/wsdjeg/code-runner.nvim/commit/1def2a464e9aa046f91b9c071084e9bf43c4d37b))


### Documentation

* add CI badge to README ([e7d11a9](https://github.com/wsdjeg/code-runner.nvim/commit/e7d11a9711bfad13a179a6b5bb054c4f9adc1df1))
* document keep/show options, output window and toggles ([2483553](https://github.com/wsdjeg/code-runner.nvim/commit/24835538ecd62ea3c565fd01ab8b2e5e1eeca660))
* reorder badges to match nvim-plug convention ([c117a8a](https://github.com/wsdjeg/code-runner.nvim/commit/c117a8a3c804c90028c77cfe5c5dc27ab3a018b1))
* update AGENTS.md with accurate project structure ([e216e31](https://github.com/wsdjeg/code-runner.nvim/commit/e216e31a35c01b27f73f4ba86194913f1ed666c4))
* use test.yml for CI badge ([6b9e024](https://github.com/wsdjeg/code-runner.nvim/commit/6b9e024256ef2c7af90095d07fd671ab3eea03bc))


### Tests

* add coverage reporting and wall-clock profiling to test tooling ([6db93ac](https://github.com/wsdjeg/code-runner.nvim/commit/6db93ace2c9c118eb225d1dcce8e3cc3c2ac895a))
* add test suite and CI workflow ([6f0d764](https://github.com/wsdjeg/code-runner.nvim/commit/6f0d7648efcb0ae2ab29aba7eccdddd9a302e063))
* use cross-platform jobs in background and focus specs ([051a92b](https://github.com/wsdjeg/code-runner.nvim/commit/051a92b74a4f9409667fae18e14a6326e9c0af1c))
* use tempname() instead of hardcoded /tmp path ([c397a9a](https://github.com/wsdjeg/code-runner.nvim/commit/c397a9a8ece78d2f6a58e5803b0b4286f63a211d))

## [1.1.0](https://github.com/wsdjeg/code-runner.nvim/compare/v1.0.0...v1.1.0) (2025-11-23)


### Features

* add luarocks support ([5a9647d](https://github.com/wsdjeg/code-runner.nvim/commit/5a9647df814383aabb422b3e3bc1db160efc51b8))
* use api functions instead of vim.cmd ([0975117](https://github.com/wsdjeg/code-runner.nvim/commit/0975117d928216a3a2218ce764caf409c5755704))


### Bug Fixes

* fix merge_list arguments ([29db7ed](https://github.com/wsdjeg/code-runner.nvim/commit/29db7ed7517a31cd0d873013bfeaa99b4768fca7))
* fix resize line type ([400283b](https://github.com/wsdjeg/code-runner.nvim/commit/400283ba752ef48c62d1ec58702f9dacfe56ef4a))

## 1.0.0 (2025-10-25)


### Features

* implement logger ([77feab0](https://github.com/wsdjeg/code-runner.nvim/commit/77feab0b185e155fdfa9ff9b5a3b2d88c37cde9b))


### Bug Fixes

* address deprecations on `init.lua` ([8d20087](https://github.com/wsdjeg/code-runner.nvim/commit/8d2008769cd31988156caf6d408a94c619930267))
* **init:** fixed deprecations, some code improvements ([d562373](https://github.com/wsdjeg/code-runner.nvim/commit/d5623736a37d1c4213e38c72b86e9946ae2e59c5))
* remove job.stop when usestdin is true ([970a483](https://github.com/wsdjeg/code-runner.nvim/commit/970a48386aebb7b4a7d3bf7c6258eb681b0d50d5))
* replaced `vim.api.buf_set_keymap` with `vim.keymap.set` ([a75a635](https://github.com/wsdjeg/code-runner.nvim/commit/a75a63537e11c42b427f4db4b4193e630d14fdc2))
* update output buffer syntax ([8993e7f](https://github.com/wsdjeg/code-runner.nvim/commit/8993e7f2b02b560b491e196d3f405e73e2f990e9))
* use `vim.cmd.<command>()` when possible ([5ab018a](https://github.com/wsdjeg/code-runner.nvim/commit/5ab018a0fb05e3f3e4409ab7d36f0eb182463a68))
