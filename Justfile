set shell := ["bash", "-euo", "pipefail", "-c"]

locale := ""
app_locale := if locale == "" { "en" } else { locale }
profile_locale := if locale == "" { "system" } else { locale }
shared_scripts := env_var_or_default("PLAINROOT_SCRIPTS_ROOT", "../plainroot-scripts")

editor_build_root := env_var_or_default("PLAINROOT_CONSUMERS_BUILD_ROOT", env_var_or_default("PLAINROOT_BUILD_ROOT", "build"))
profile_catalogs := if locale == "" { "" } else { absolute_path(editor_build_root / "plainroot-editor/po") }
localized_profile := quote(shared_scripts / "bin/run-localized") + " " + quote(profile_locale) + " " + quote(profile_catalogs)

[group("help")]
default:
    @just --list

[group("build")]
build:
    ./scripts/workspace.sh build

[group("build")]
build-calculator:
    ./scripts/workspace.sh build-project plainroot-calculator

[group("build")]
build-editor:
    ./scripts/workspace.sh build-project plainroot-editor

[group("build")]
build-filemanager:
    ./scripts/workspace.sh build-project plainroot-filemanager

[group("build")]
build-rss:
    ./scripts/workspace.sh build-project plainroot-rss

[group("build")]
build-terminal:
    ./scripts/workspace.sh build-project plainroot-terminal

[group("tests")]
build-tests:
    PLAINROOT_BUILD_TESTS=true ./scripts/workspace.sh build

[group("tests")]
test:
    ./scripts/workspace.sh test

[group("tests")]
[positional-arguments]
test-list *args:
    @./scripts/run-workspace-meson-tests.sh --list "$@"

[group("tests")]
[positional-arguments]
test-project project *tests:
    @./scripts/run-workspace-meson-tests.sh "$@"

[group("apps")]
[positional-arguments]
run-calculator *args:
    ./scripts/workspace.sh build-if-needed
    ./scripts/run-workspace.sh --locale {{quote(app_locale)}} "plainroot-calculator/po" plainroot-calculator/plainroot-calculator "$@"

[group("apps")]
[positional-arguments]
run-editor *args:
    ./scripts/workspace.sh build-if-needed
    ./scripts/run-workspace.sh --locale {{quote(app_locale)}} "plainroot-editor/po" plainroot-editor/plainroot-editor "$@"

[group("apps")]
[positional-arguments]
run-filemanager *args:
    ./scripts/workspace.sh build-if-needed
    ./scripts/run-workspace.sh --locale {{quote(app_locale)}} "plainroot-filemanager/po" plainroot-filemanager/plainroot-filemanager "$@"

[group("apps")]
[positional-arguments]
run-rss *args:
    ./scripts/workspace.sh build-if-needed
    ./scripts/run-workspace.sh --locale {{quote(app_locale)}} "plainroot-rss/po" plainroot-rss/plainroot-rss "$@"

[group("apps")]
[positional-arguments]
run-terminal *args:
    ./scripts/workspace.sh build-if-needed
    ./scripts/run-workspace.sh --locale {{quote(app_locale)}} "plainroot-terminal/po" plainroot-terminal/plainroot-terminal "$@"

# Profile first content presentation in a nested Desktop session.
[group("benchmarks")]
measure-large-document-first-view fixture runs="30" open_mode="deferred" profile_dir="":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/run-desktop-debug-session.sh \
      ./plainroot-editor/scripts/profile-large-document-first-view.sh \
      {{quote(fixture)}} {{quote(runs)}} {{quote(profile_dir)}}

[group("benchmarks")]
measure-large-line-unicode runs="30" size_mib="16" profile_dir="":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/profile-workspace-large-line.sh unicode {{quote(runs)}} {{quote(size_mib)}} {{quote(profile_dir)}}

[group("benchmarks")]
measure-large-line-compositor-pointer runs="30" size_mib="16" profile_dir="" pointer_drag="0":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/profile-workspace-large-line.sh pointer {{quote(runs)}} {{quote(size_mib)}} {{quote(profile_dir)}} {{quote(pointer_drag)}}

[group("benchmarks")]
measure-large-line-compositor-pointer-drag runs="1" size_mib="16" profile_dir="":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/profile-workspace-large-line.sh pointer {{quote(runs)}} {{quote(size_mib)}} {{quote(profile_dir)}} 1

[group("benchmarks")]
measure-large-line-early-index runs="30" size_mib="256" profile_dir="" source_bidi_during_index="false":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/profile-workspace-large-line.sh early-index {{quote(runs)}} {{quote(size_mib)}} {{quote(profile_dir)}} {{quote(source_bidi_during_index)}}

[group("benchmarks")]
measure-large-document-clipboard mode fixture profile_dir="":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/profile-workspace-clipboard.sh copy {{quote(mode)}} {{quote(fixture)}} {{quote(profile_dir)}}

[group("benchmarks")]
measure-large-document-paste fixture paste_bytes="4096" profile_dir="" mode="replace-all":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/profile-workspace-clipboard.sh paste {{quote(fixture)}} {{quote(paste_bytes)}} {{quote(profile_dir)}} {{quote(mode)}}

[group("benchmarks")]
measure-large-document-paste-repeat fixture paste_bytes="1048576" runs="30" profile_dir="" mode="append-eof":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/repeat-large-document-paste-profile.sh \
      {{quote(fixture)}} {{quote(paste_bytes)}} {{quote(runs)}} {{quote(profile_dir)}} {{quote(mode)}}

[group("benchmarks")]
measure-large-document-first-view-headless fixture runs="30" open_mode="deferred" profile_dir="":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/profile-workspace-first-view-headless.sh {{quote(fixture)}} {{quote(runs)}} {{quote(open_mode)}} {{quote(profile_dir)}}

[group("benchmarks")]
[positional-arguments]
rerun-large-document-ui-headless *args:
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/rerun-large-document-ui-headless.sh "$@"

[group("benchmarks")]
[positional-arguments]
measure-large-documents *args:
    ./scripts/workspace.sh build-if-needed
    ./scripts/measure-large-documents.sh "$@"

[group("benchmarks")]
[positional-arguments]
measure-large-document-memory *args:
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/run-desktop-debug-session.sh --staged ./scripts/measure-large-document-memory.sh "$@"

[group("benchmarks")]
measure-large-document-interactions output_dir fixture actions="1000" edit_bytes="4096":
    ./scripts/workspace.sh build-if-needed
    {{localized_profile}} ./scripts/profile-workspace-document-interactions.sh \
      {{quote(output_dir)}} {{quote(fixture)}} {{quote(actions)}} {{quote(edit_bytes)}}

[group("staged")]
stage:
    ./scripts/workspace.sh stage

[group("repos")]
update:
    git submodule update --remote --merge

[group("repos")]
status:
    {{quote(shared_scripts / "bin/workspace-repos")}} . status

[group("repos")]
push:
    {{quote(shared_scripts / "bin/workspace-repos")}} . push
