# Plainroot Desktop Consumers

This workspace contains standalone applications built on Plainroot's shared
APIs. It owns Calculator, Editor, File Manager, RSS, and Terminal, along with their build,
test, profiling, and run recipes. Desktop services and shared libraries remain
in their own roots.

Clone this root and its component repositories with:

```sh
git clone --recurse-submodules https://github.com/LineageWorks/plainroot-desktop-consumers.git
cd plainroot-desktop-consumers
```

The sibling `plainroot-api` checkout supplies shared library sources and
uninstalled Meson packages. RSS also consumes the Notifications client library
from `plainroot-desktop`, so that sibling checkout is needed when building
RSS. Set `PLAINROOT_API_ROOT` or `PLAINROOT_DESKTOP_ROOT` to use other
checkouts. The shared `plainroot-scripts` checkout is expected beside this
root; set `PLAINROOT_SCRIPTS_ROOT` to override it.

Calculator, Editor, File Manager, [RSS](https://github.com/LineageWorks/plainroot-rss),
and Terminal are pinned as independent Git submodules.

## Build and run

```sh
just build
just test
just build-editor
just --set locale ar run-editor
just run-calculator
just --set locale de run-filemanager ~/Documents
just run-rss
just run-terminal
just stage
```

Each consumer uses shared libraries from `plainroot-api/build` without
installing them on the host. RSS builds the Notifications project from the
Desktop root as an explicit dependency. Build trees and staged files live in
this root by default. `PLAINROOT_REBUILD=0` reuses a complete tree for run
recipes. `PLAINROOT_CONSUMERS_BUILD_ROOT`, `PLAINROOT_API_BUILD_ROOT`,
`PLAINROOT_DESKTOP_BUILD_ROOT`, `PLAINROOT_BUILD_TYPE`,
`PLAINROOT_BUILD_JOBS`, `PLAINROOT_PREFIX`, and `PLAINROOT_STAGE_ROOT` can
override those defaults.

When Terminal uses a shared `libghostty-vt` from `build/terminal-deps` or
`PLAINROOT_TERMINAL_BACKEND_PREFIX`, `just stage` includes the library under
its runtime name. It also copies the backend license when present in the
development prefix. System-installed backends remain package dependencies.

Plainroot Editor's profiling tools and large-document workflows are owned by
this consumer workspace. They use the Desktop root's isolated Hyprland
session runner when a compositor session is needed. Recipes that launch Editor
also accept the locale selector, for example
`just --set locale he measure-large-document-first-view "/path/to/document"`.
Profiles inherit the session locale by default.

## License

The workspace scripts, build files, and accompanying workspace documentation are
licensed under the [MIT License](LICENSE). Each component retains its own license.
