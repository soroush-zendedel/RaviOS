# Ravi Explorer

## 1. Overview

**Ravi Explorer** is a lightweight, terminal-based file explorer for
RaviOS. It uses `fzf` as its interactive selection interface and
provides context-aware previews and file operations through a small,
modular shell-based application.

The goal is to make common file discovery and management tasks available
from the terminal without introducing a heavyweight desktop file manager
or changing the behavior of existing command-line tools.

Ravi Explorer should be designed as a standalone RaviOS utility that can
be launched from Zsh. It must remain useful on a minimal system and
should add optional capabilities only when their supporting tools are
installed.

## 2. Design Principles

-   **Lightweight:** Keep runtime dependencies and resource usage low.
-   **Modular:** Separate the explorer interface, preview logic, and
    file operations into maintainable components.
-   **Graceful degradation:** Missing optional tools must disable only
    the related feature, not prevent Ravi Explorer from starting.
-   **Safe by default:** Destructive operations require explicit
    confirmation.
-   **Shell-friendly:** Preserve normal terminal behavior and return
    selected paths in a predictable way.
-   **No global fzf behavior changes:** Do not force file previews on
    every `fzf` invocation.
-   **RaviOS integration:** Follow the project's Buildroot package, root
    filesystem overlay, and application conventions.
-   **Terminal compatibility:** Prefer ANSI/Unicode output for image
    previews so the feature does not depend on proprietary terminal
    image protocols.

## 3. Relationship with Existing Tools

Ravi Explorer complements rather than replaces the existing command-line
tools.

  -----------------------------------------------------------------------
  Tool                                Responsibility
  ----------------------------------- -----------------------------------
  `fzf`                               Interactive filtering, selection,
                                      multi-selection, and navigation UI

  `bat`                               Syntax-highlighted text and
                                      source-code previews

  `eza`                               Directory listings and tree
                                      previews

  `zoxide`                            Optional directory-jump
                                      integration; not required by the
                                      explorer

  `chafa`                             Optional image-to-terminal preview
                                      using ANSI/Unicode symbols

  `file`                              Optional file-type identification
                                      and metadata fallback

  `pdftotext`                         Optional extraction of PDF text for
                                      previews

  `ffprobe`                           Optional audio/video metadata

  `ffmpeg`                            Optional media thumbnail
                                      extraction, if later justified
  -----------------------------------------------------------------------

The first implementation should use tools already present in RaviOS
wherever possible. At the time this specification was written, `fzf`,
`bat`, `eza`, and `zoxide` are available in the target image. `chafa`,
`file`, `pdftotext`, and `ffprobe` are optional future dependencies and
must not be assumed to exist.

## 4. User Experience and Entry Points

### 4.1 `ravi-explorer`

The primary command launches the interactive file explorer.

Expected behavior:

1.  Start in the current working directory.
2.  Display files and directories below the starting directory.
3.  Allow the user to filter entries interactively.
4.  Show a context-aware preview for the currently highlighted entry.
5.  Allow navigation into directories and back to parent directories.
6.  Support selecting one or more files.
7.  Provide a clear way to open a selected file with the system's
    configured application or return its path to the calling shell.

The initial directory may later be configurable through a command-line
option.

### 4.2 `ff`

Keep the existing `ff` command as a lightweight file-search shortcut
with a preview. It may call shared Ravi Explorer preview helpers, but it
should remain a focused command and must not unexpectedly become a full
file manager.

### 4.3 Plain `fzf`

Do not change plain `fzf` into a file-only interface. Generic fzf input
can represent history entries, process names, package names, Git
branches, Docker objects, and arbitrary text. File-specific preview
logic must be scoped to Ravi Explorer and file-oriented shortcuts such
as `ff`, `Ctrl+T`, and `Alt+C`.

## 5. Core Interface

### 5.1 Main layout

The default interface should use an `fzf` split layout:

-   File list and interactive query on the left.
-   Preview pane on the right.
-   A configurable preview width, initially around 50%.
-   A visible border and a concise prompt.
-   Reverse layout where appropriate for consistency with the existing
    RaviOS fzf configuration.

The interface must remain usable in narrow terminal windows. If the
preview pane cannot fit, it should be hidden or reduced rather than
making the selection list unusable.

### 5.2 Entry presentation

Each entry should provide enough information to distinguish it without
excessive clutter:

-   Entry name.
-   Directory/file distinction.
-   Optional file size and modification time, if these can be obtained
    cheaply.
-   Hidden files should be handled consistently, with a documented
    default and an option to include or exclude them.

Avoid scanning the entire filesystem by default. Search should be scoped
to the current working directory or an explicitly supplied starting
path. Never silently search from `/`.

### 5.3 Navigation

The explorer should support:

-   Enter: open or enter the highlighted entry, according to its type.
-   Backspace or a documented key: move to the parent directory.
-   Esc: close the current interaction without performing an operation.
-   A documented key: open the highlighted file.
-   A documented key: toggle hidden files.
-   A documented key: show available actions/help.

Exact key bindings should be finalized during implementation and
documented in the help screen and README.

## 6. Smart Preview Engine

Preview behavior must be selected by file type and must never assume
that every entry is text.

The preview engine should be a separate helper with a stable interface.
It receives a path and terminal dimensions, detects the entry type, and
emits a bounded preview to standard output.

### 6.1 Directories

For directories:

-   Show a compact directory listing.
-   Use `eza` when available.
-   Prefer a shallow tree preview, initially around two levels.
-   Fall back to `ls` if `eza` is unavailable.
-   Avoid recursively traversing large directory trees.

### 6.2 Text and source-code files

For text-like files:

-   Use `bat` for syntax highlighting and line numbers when available.
-   Limit the preview to a reasonable number of lines, initially around
    200.
-   Respect terminal color support.
-   Fall back to `sed` or `head` if `bat` is unavailable.
-   Handle empty, unreadable, and very large files gracefully.

Do not print unbounded file contents into the preview pane.

### 6.3 Images

Image preview is an important planned capability.

Use **Chafa** as the preferred optional image renderer:

-   Convert the image into ANSI/Unicode terminal symbols.
-   Prefer a symbol/half-block style that works in ordinary
    ANSI-compatible terminals.
-   Do not require Sixel, Kitty graphics, or another proprietary
    terminal image protocol.
-   Fit the output to the preview pane's available width and height.
-   Preserve aspect ratio as well as practical terminal-cell constraints
    allow.
-   Avoid generating temporary files unless the selected rendering mode
    requires them.
-   Handle unsupported formats and corrupt images with a concise
    explanatory message.

Foot compatibility must be verified during implementation. Do not assume
that every Chafa output mode behaves identically in all terminal
configurations.

If Chafa is unavailable, show a clear fallback message and basic image
metadata if an appropriate tool is present. The explorer itself must
continue to work.

### 6.4 PDF documents

Planned optional PDF support:

-   Use `pdftotext` to extract a limited amount of text for the preview.
-   Show a concise message when the utility is unavailable.
-   Do not convert or render entire documents just to populate the
    preview.
-   A future enhancement may provide page thumbnails, but this is not
    required for the initial implementation.

### 6.5 Audio and video

Planned optional media support:

-   Use `ffprobe` to display metadata such as format, duration,
    dimensions, codec, and bitrate when available.
-   Do not attempt to play media inside the fzf preview pane.
-   Video thumbnail extraction may be added later if a suitable
    lightweight dependency and safe temporary-file strategy are
    established.
-   Audio waveform visualization is outside the initial scope.

### 6.6 Unknown, binary, and special files

-   Use `file` when available to identify unknown file types.
-   Do not dump arbitrary binary content directly into the terminal.
-   For devices, sockets, FIFOs, and other special filesystem entries,
    show the entry type and avoid treating them as ordinary files.
-   If no identification tool is available, show a safe generic message.

## 7. File Discovery and Search

-   Search should begin at the current working directory by default.
-   An optional starting directory should be supported.
-   Do not search the entire operating system unless the user explicitly
    requests it.
-   Exclude noisy or expensive locations only through clear, documented
    rules; do not silently hide user files.
-   Respect filesystem permissions and handle inaccessible directories
    without terminating the explorer.
-   Avoid following symbolic links recursively by default, to reduce the
    risk of loops and unexpectedly broad searches.
-   A future implementation may use `fd` as an optional faster
    file-discovery backend. `find` or another portable fallback should
    remain available.
-   Git ignore integration may be considered later, but should not make
    Git a mandatory dependency.

## 8. Selection and Multi-Selection

Support fzf multi-selection for file-oriented tasks.

Expected capabilities:

-   Select one entry.
-   Select multiple entries.
-   Select all currently filtered entries, where supported by fzf.
-   Clear the current selection.
-   Preserve paths containing spaces, tabs, quotes, and other valid
    filename characters.

Path handling must be robust. Do not parse newline-delimited path lists
where filenames containing newlines could cause ambiguity. Prefer
NUL-delimited data internally wherever the chosen shell and fzf
integration support it. If a limitation requires a different transport,
document it and handle edge cases explicitly.

## 9. File Operations

File operations should be added in phases. They must be implemented
separately from the preview engine.

Planned operations:

-   Open file.
-   Enter directory.
-   Copy.
-   Move.
-   Rename.
-   Delete.
-   Create directory.
-   Create an empty file.
-   Copy selected path(s) to the system clipboard, if a compatible
    clipboard utility is available.

Safety requirements:

-   Delete must require explicit confirmation.
-   Multi-file destructive actions must clearly show the number and
    names of affected entries.
-   Never delete recursively without an explicit user-confirmed action.
-   Do not overwrite an existing destination silently.
-   Handle permission errors and partial failures clearly.
-   Preserve filenames exactly; do not use unsafe `eval` or construct
    shell commands from untrusted filenames.
-   Operations should not follow symlinks in a way that unexpectedly
    affects their targets.
-   Escaping and quoting must be correct for all supported paths.

## 10. Open and Return Behavior

Ravi Explorer should support two distinct usage patterns:

1.  **Interactive file manager:** Open a selected file with the
    configured RaviOS application or enter a selected directory.
2.  **Path selection:** Return the selected path or paths to the calling
    shell or command.

The implementation must define a reliable mechanism for returning paths
from a child process. Do not rely on ordinary command substitution for
arbitrary filenames unless its limitations are explicitly accepted. A
future Zsh wrapper may be used for shell-native directory changes,
because a child process cannot change its parent shell's working
directory.

Opening files should use RaviOS's existing application/opening
conventions where available. Do not hard-code a desktop application that
may not be installed.

## 11. Zsh Integration

-   Provide a simple `ravi-explorer` command.
-   Keep existing fzf key bindings and Zsh plugins working.
-   Do not override native `cd`, `zoxide`, or existing completion
    behavior.
-   Do not change global `FZF_DEFAULT_OPTS` to include a file preview.
-   Reuse shared preview code for `ff`, `Ctrl+T`, or `Alt+C` only where
    appropriate.
-   Any optional shell integration must be guarded by command/file
    availability checks.
-   Avoid slow work during shell startup. Expensive discovery or
    initialization must happen only when the user launches the explorer.

A future shell function may allow the user to select a directory and
change the current interactive shell's working directory.

## 12. Architecture and Suggested File Layout

The implementation should follow the RaviOS repository's existing
conventions. The following is a logical layout, not a requirement to
create every file at once:

``` text
ravi-explorer/
├── ravi-explorer                 # Main entry point
├── lib/
│   ├── common.sh                 # Shared helpers and environment checks
│   ├── source.sh                 # File and directory discovery
│   ├── preview.sh                # Smart preview dispatcher
│   ├── navigation.sh             # Directory navigation
│   └── operations.sh             # Copy, move, rename, delete, etc.
├── README.md
└── tests/
    ├── preview-tests.sh
    ├── path-handling-tests.sh
    └── operations-tests.sh
```

Possible Buildroot integration:

``` text
buildroot-external/
├── package/
│   └── ravi-explorer/
│       ├── Config.in
│       ├── ravi-explorer.mk
│       └── ravi-explorer.hash
└── rootfs-overlay/
    └── ...
```

The exact package and installation paths must match the current RaviOS
external-tree conventions. Prefer installing application files under a
suitable `/usr/lib/ravi-explorer/` directory and the executable entry
point under `/usr/bin/`, unless the repository has an established
alternative.

Do not add a large framework or runtime solely for this utility. Use the
lightest implementation that remains maintainable and testable.

## 13. Configuration

Provide sensible defaults and keep configuration optional.

Potential configuration values:

-   Default starting directory.
-   Whether hidden files are shown.
-   Preview pane width.
-   Maximum text preview lines.
-   Directory tree depth.
-   Preferred opener command.
-   Optional ignored paths.
-   Optional preview tool paths.

Configuration should live in an appropriate RaviOS user/system
configuration location, with user settings taking precedence over system
defaults. Do not require a configuration file for basic operation.

## 14. Error Handling and Performance

-   Check required dependencies at startup.
-   `fzf` is required; optional preview tools are not.
-   If fzf is missing, print a clear dependency error and exit.
-   Avoid expensive MIME detection or metadata probing for every item in
    a large list.
-   Preview only the currently highlighted entry.
-   Keep preview output bounded by terminal dimensions and configured
    limits.
-   Avoid repeated expensive work where caching is practical and safe.
-   Cancel or supersede stale preview processes when the selection
    changes, using fzf's supported preview behavior.
-   Handle terminal resize, interrupted commands, and user cancellation
    cleanly.
-   Restore terminal state on exit, including after errors or signals.
-   Never emit debug logs into the fzf interface. Send diagnostics to
    stderr or an optional log.

## 15. Security and Robustness

-   Treat filenames and filesystem content as untrusted input.
-   Never evaluate filenames as shell code.
-   Quote paths correctly and use `--` where supported to prevent option
    injection.
-   Do not execute files merely because they are selected or previewed.
-   Do not follow symlinks recursively by default.
-   Do not use elevated privileges.
-   Do not change file ownership or permissions automatically.
-   Confirm destructive operations and report their outcome.
-   Ensure temporary files, if any, are created safely and cleaned up on
    normal exit and interruption.

## 16. Buildroot and RaviOS Integration Requirements

-   Add Ravi Explorer as a dedicated external Buildroot package if that
    matches project conventions.
-   Keep package metadata, license information, source version, and
    hashes consistent with RaviOS package policy.
-   Declare required and optional dependencies accurately.
-   Do not make optional preview tools mandatory dependencies.
-   Add the package to the RaviOS defconfig only after the package
    builds and installs successfully.
-   Install scripts with appropriate permissions and predictable paths.
-   Do not modify unrelated desktop, browser, Ollama, Docker, kernel, or
    existing shell configuration.
-   Preserve current fzf, Zsh, Foot, eza, bat, and zoxide behavior.
-   Verify that the package can be rebuilt independently and as part of
    the full RaviOS image.

## 17. Testing and Acceptance Criteria

### Core functionality

-   [ ] `ravi-explorer` launches from an interactive Zsh session.
-   [ ] The starting directory is the current working directory unless
    overridden.
-   [ ] Search does not unexpectedly begin at `/`.
-   [ ] Files and directories can be filtered and selected.
-   [ ] Directory navigation works in both directions.
-   [ ] Esc exits cleanly.
-   [ ] Plain `fzf` behavior is unchanged.
-   [ ] Existing `ff`, `Ctrl+T`, `Alt+C`, Zsh completion, and `cd`
    behavior remain functional.

### Preview

-   [ ] Text files preview with `bat` when installed.
-   [ ] Text preview is bounded and has a fallback.
-   [ ] Directories preview with `eza` when installed and have a
    fallback.
-   [ ] Images preview with Chafa in Foot using an
    ANSI/Unicode-compatible mode.
-   [ ] Missing Chafa does not break the explorer.
-   [ ] PDFs show extracted text when `pdftotext` is installed.
-   [ ] Audio/video files show metadata when `ffprobe` is installed.
-   [ ] Binary and unknown files are handled safely.
-   [ ] Large files and directories do not cause excessive latency or
    memory use.

### File operations

-   [ ] Multi-selection works.
-   [ ] Paths with spaces and special characters are preserved.
-   [ ] Copy, move, and rename handle conflicts safely.
-   [ ] Delete requires explicit confirmation.
-   [ ] Permission errors and partial failures are reported.
-   [ ] No operation executes untrusted filename content.

### System integration

-   [ ] Buildroot package builds successfully.
-   [ ] Installed paths and permissions are correct.
-   [ ] RaviOS boots and existing desktop/session behavior is unchanged.
-   [ ] Shell startup time is not materially increased.
-   [ ] Explorer works without optional dependencies.
-   [ ] Terminal state is restored after normal exit, cancellation, and
    errors.

## 18. Implementation Roadmap

### Phase 1 --- Minimal working explorer

-   Add the standalone `ravi-explorer` command.
-   Use fzf for file and directory selection.
-   Scope discovery to the current directory or an explicit path.
-   Add text preview through `bat`.
-   Add directory preview through `eza`.
-   Add safe fallbacks.
-   Preserve plain fzf and existing Zsh behavior.
-   Add basic tests and Buildroot packaging.

**Phase 1 is complete when the explorer is reliable with only the
currently available core tools.**

### Phase 2 --- Image preview

-   Add Chafa as an optional Buildroot package.
-   Verify its output modes in the RaviOS Foot terminal.
-   Implement size-aware image preview.
-   Test common formats, large images, corrupt files, and missing-tool
    behavior.

### Phase 3 --- Documents and media metadata

-   Add optional `pdftotext` support.
-   Add optional `ffprobe` support.
-   Keep preview output concise and bounded.
-   Evaluate whether media thumbnails are worth their extra
    dependencies.

### Phase 4 --- File management

-   Add multi-selection workflows.
-   Implement copy, move, rename, create, and delete.
-   Add explicit confirmations and robust path handling.
-   Add optional clipboard integration.

### Phase 5 --- Advanced integrations

Possible future enhancements, subject to performance and dependency
review:

-   Optional `fd` backend for faster discovery.
-   Git-aware file status and repository navigation.
-   Search within file contents.
-   Recent files and bookmarked directories.
-   Archive inspection.
-   Optional package explorer.
-   Optional process explorer.
-   Optional Docker container/image explorer.
-   SSH host navigation.
-   Configurable actions and user-defined preview handlers.

These advanced integrations are future possibilities, not requirements
for the first release.

## 19. Explicit Non-Goals

The initial Ravi Explorer implementation must not:

-   Replace or globally reconfigure fzf.
-   Search the entire filesystem by default.
-   Become a heavyweight graphical file manager.
-   Require a proprietary terminal graphics protocol.
-   Require every optional preview utility to be installed.
-   Automatically execute selected files.
-   Perform destructive operations without confirmation.
-   Add unrelated system services or background daemons.
-   Change existing RaviOS desktop, browser, Docker, Ollama, or session
    startup behavior.

## 20. Definition of Done

Ravi Explorer's first stable release is ready when:

1.  It is packaged and installed cleanly through RaviOS Buildroot.
2.  It provides fast, directory-scoped interactive file discovery.
3.  It has reliable text and directory previews using the tools already
    available in RaviOS.
4.  It does not alter generic fzf behavior or existing Zsh integrations.
5.  It degrades gracefully when optional tools are absent.
6.  Its architecture allows image, PDF, media, and file-operation
    features to be added without rewriting the core.
7.  Its behavior and key bindings are documented and its core
    path-handling behavior is tested.
