# Changelog

## Unreleased

- Expose Calculator’s function plot as a chart for screen readers.

- Forward function keys and Insert to the Terminal PTY.

- Pin Terminal geometry for screen-reader review of keyboard scrollback.

- Create ordinary files from XDG Templates in File Manager.

- Editor keeps punctuation in reading order in mixed-language Markdown previews.

- File Manager uses the default configuration directory for Places when
  `XDG_CONFIG_HOME` is relative.

## 0.1.0

- Establish the first versioned aggregate for Calculator, Editor, File Manager,
  RSS, and Terminal.
- Include the Calculator Standard workspace, File Manager browser, and RSS reader
  redesigns in the component pins.
- Include the Editor close and stale-source fixes and the Terminal localization
  updates.
- Stage the workspace-built Terminal backend under its runtime library name so
  Terminal can start from a relocated Consumers prefix.
- Restore Terminal keyboard input and clipboard paste when returning to its
  window.
- Screen readers can inspect Terminal's visible text, including scrollback
  reached with Shift+Page Up or Shift+Page Down.
- File Manager opens local GTK bookmarks from Places in all three layouts.
- Editor wraps the Markdown preview title at larger text sizes and keeps Close
  reachable through live resize in all five shipped locales.
- Editor updates its line and column as the caret moves and restores the
  pre-edit selection when undoing a text change.
- Calculator fits enlarged keypad labels in its narrow layout.
- Calculator supports keyboard zoom and scrolling to wrapped graph coordinates.
- Calculator wraps graph input hints and exposes the full localized description.
- Calculator reflows the Graph controls at intermediate widths with enlarged
  translations.
- Calculator scales Graph axis labels, keeps tick labels apart, and uses the
  theme focus outline width.
