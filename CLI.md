# GPUI CLI

## Browse examples without generating an app

```sh
bin/gpui examples
bin/gpui examples native
bin/gpui elements
bin/gpui elements ScrollHandle::offset
bin/gpui example --inspect native/scroll
bin/gpui example --path gpui/svg
bin/gpui example --inspect svg_animation --rerender --max-fps 12
bin/gpui example --inspect awesome_gpui/flowlist
```

Use `gpui` instead of `bin/gpui` if the gem is installed. The [catalog](examples/CATALOG.md)
lists 47 GPUI examples, four Awesome GPUI studies and 13 native binding examples. Official names
can omit `gpui/`. An identifier is looked up in the shipped catalog, never
interpreted as a relative path. To inspect a trusted local file, use
`gpui inspect FILE.rb` instead. Inspection evaluates Ruby; it is not a sandbox.

`gpui elements` searches the two packaged guides offline by exact module, owner, method, `Owner::method` or fully qualified name. It shows matches across traits, plus links to the shipped RBS, limits and related demos. `Ruby` points to a public Ruby operation, not a raw Rust handle. `Managed` means the engine owns the state or lifetime. `Hidden` means there is no production Ruby method.

With the native extension available, `gpui example hello_world` and
`gpui example awesome_gpui/flowlist` **open windows**. Place `--inspect` or
`--path` before the name; arguments after the name go to the example. Use
`--inspect` for JSON (a frame, or an array for multiple windows), and
`--path` to print the packaged Ruby source path. Neither needs a native build.

## Create an editable starter

A generated app is a directory of Ruby files, not a gem to install.
From a checkout with a native build, run it directly:

```sh
bin/gpui new badge --template intake
bin/gpui run badge/app.rb
```

Already have `badge`? Run only the second command. Use
`bin/gpui inspect badge/app.rb` instead to inspect the first frame without a
window. Neither generating nor inspecting an app needs the native build.
On a fresh checkout, run `ruby script/native.rb compile` from the repository
root once for your platform and Ruby ABI before opening a window. See the
[build prerequisites](docs/release.md). Running and inspecting need GPUI's
Ruby dependencies (`json` and `rexml`); `new` does not.

With an installed gpui gem, use `gpui new badge --template intake` and
`gpui run badge/app.rb` from the same directory. Neither workflow requires
Bundler or Steep to launch the app.

`gpui templates` lists the installed starters. For example,
`gpui new inventory_app --template inventory` copies the matching Ruby source
into a new project as `app.rb`. Existing directories are never overwritten.
`gpui new my_app` without a template keeps the default starter.
Try `gpui new badge --template intake` for a two-field form or
`gpui new team --template board` for a multi-column editor. The latter starts
with sample data in memory; use Save as… to choose a **new** JSON file.
For a calendar, try `gpui new visit --template booking`. The confirmation
stays in memory; it does not send a reservation to a service.
Generating or inspecting these projects does not save user data.
See the [template guide](docs/studio.md) for commands and headless tests.

## Optional development tools

The checkout CLI uses relative paths for both Ruby code and type definitions.
In an older app directly under the checkout, use
`gem "gpui", ">= 0.0.1.pre.1", path: ".."` in the Gemfile and
`signature "../sig"` instead of `library "gpui"` in the Steepfile. Keep
`signature "sig"` for your own components. If you move the app, adjust both
paths. To switch to an installed gpui gem, remove the `path:` option and use
`library "gpui"`, as the installed CLI does.

For type checking, install Steep (`gem install steep -v '~> 1.10'`) if needed.
In the generated app directory, run `bundle install --local` when all
dependencies are available locally. This resolves libraries, not the app.
Then use:

- `bundle exec gpui generate component SideBar` writes a Ruby class and RBS.
  Add `require_relative "components/side_bar"` and call `ui.component(SideBar.new)`.
- `bundle exec gpui check` runs Steep.
- `bundle exec gpui inspect [app.rb]` executes trusted Ruby code and prints
  its initial UI snapshot without starting GPUI. It expects a single
  `GPUI.run`, `GPUI.app` or `GPUI.windows` call. Multiple windows produce
  an array of frames. Avoid other stdout output. This is not a sandbox.
- `bundle exec gpui run [app.rb] [arguments...]` launches the app.
- `bundle exec gpui dev` restarts the process on changes to app.rb or
  components/**/*.rb. Each restart discards runtime state. Closing the app
  ends the watcher.

## Portable source package

From a trusted project directory, name the new output directory, the entry
script and each additional source file or asset explicitly:

```sh
bundle exec gpui package my_app app.rb components/side_bar.rb assets/logo.png
ruby my_app/run.rb
```

Copy the whole output directory. It includes a Ruby launcher, a sorted
`manifest.json` with runtime requirements, and the listed files under `src/`.
The launcher starts the entry with `src/` as its working directory and
forwards arguments. Packaging does not run the entry or discover dependencies.
For a custom runtime, include the standard libraries and native extensions
used by your app. In particular, `JsonStore` loads `digest/sha2` on file
access and `tempfile` on write; apps not using the store need neither for GPUI.
`Calendar` loads Ruby's `date` library only when you create one.
Install Ruby >= 3.2, a compatible native gpui gem >= 0.0.1.pre.1 and any
app dependencies separately on the target. This is not a standalone binary.

Use a fresh output name (letter followed by letters, digits, underscores or
hyphens). Inputs are project-relative regular files with slash separators;
start each path segment with a letter, digit or underscore. Hidden files,
directories, symlinks, traversal, duplicate names and overwrites are rejected.
Do not pass secrets, shell globs or modify the source tree during packaging.

## Standalone directory with a supplied runtime (POSIX)

```sh
gpui package kiosk main.rb assets/logo.png --runtime portable
./kiosk/run
```

The final option names a **trusted, staged, project-relative** directory,
not a system Ruby install. Supply a relocatable CRuby >= 3.2 matching the
target OS/CPU and GPUI native ABI. Prepare `portable/runtime.json` with an
explicit file list, for example (abbreviated; not a complete runtime):

```json
{"files":["bin/ruby","lib/ruby/4.0.0/set.rb","gems/lib/gpui.rb","gems/lib/gpui/gpui_native.bundle","licenses/MIT.txt"]}
```

- Include executable `bin/ruby` and its runtime libraries under `lib/`.
  Its compiled-in paths and dynamic library references must be relocatable.
- Merge the Ruby and native load paths of gpui and all dependencies (including
  json and rexml) into `gems/lib/`. Include `gpui.rb` and either
  `gpui/gpui_native.bundle` or `gpui/gpui_native.so` there. Resolve any
  filename conflicts before packaging. Include notices under `licenses/`.
- List every file explicitly. The source path restrictions above apply.
  No discovery, downloads or runtime execution occurs during packaging.
  Audit this trusted allowlist for secrets and redistribution rights.
  Structural checks cannot verify binary compatibility or completeness.
- Move the entire output preserving permissions. Launch **`./run`**, not
  `ruby run.rb`. The shell wrapper starts the supplied Ruby without RubyGems
  or RUBYOPT; the bootstrap limits Ruby load paths to bundled directories.
  Bundler activation and dependencies requiring RubyGems are not supported.
  This is not a sandbox, cross-compiler, code signer or OS installer.
- Before shipping, package a small script that requires `gpui` and calls
  `GPUI.validate { |ui| ui.text("ready") }`. Move the directory to a clean
  target with no installed gpui and run its launcher to test native loading.

## Opt-in stateful restarts

Use `gpui dev --preserve` on POSIX to retain selected values during file
changes. Declare each key once, outside the render block:

```ruby
count = GPUI.state(0, key: :count)
```

Only explicitly named strings, integers, finite floats and booleans travel
over a private socket as a single JSON object (4096 bytes including newline).
Names are unique short strings or symbols matching
`[A-Za-z_][A-Za-z0-9_.-]{0,63}`. A different value type resets that key.
Never mark secrets. The watcher writes no state files and keeps nothing
after it exits. This still restarts the process, not in-place code reload.
Plain `gpui dev` and normal app launches ignore keys.
