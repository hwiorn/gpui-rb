# GPUI-14 | Public native routes and verified source credits

Goal: goal_gpui_14_scoped_parity. Contract: docs/requirements/native-scope.allium.
Design and promise ledger: .omnia/sessions/scope-design.md, .omnia/sessions/scope-plan.json.
Using GPUI Plain DESIGN.md from DESIGN.md. All tokens below are normative.

## As built

- **GPUI/ScopeMotion** (REQ-SCOPE-1): Functional easing, a one-time subtree transform, live segment and spring frame callbacks, child actions and paint hooks have separate scoped identities.
- **GPUI/ScopeComposition** (REQ-SCOPE-2): Compose multiple measured siblings and nest queries, variable or uniform rows and scroll regions. Reuse model keys and scroll handles; retire removed rows, failed batches and old listeners.
- **GPUI/ScopeCache** (REQ-SCOPE-3): Keep one provider identity for explicit loads, visible assets and late-only consumers. A cache item can own a BGRA frame past eviction without retaining a Rust reference.
- **GPUI/ScopeImages** (REQ-SCOPE-4): Use registered formats, file or byte sources, typed defaults, failure/loading subtrees and retries. Interactive status content must not be hidden in passive appearances.
- **GPUI/ScopeDrag** (REQ-SCOPE-5): Use typed same-window payloads, previews, dynamic styles, auxiliary click and explicit file export at handoff. A local object never becomes platform data.
- **GPUI/ScopeActions** (REQ-SCOPE-6): Dispatch typed scope actions through capture and bubble filters; unknown or retired routes cannot invoke handlers by arbitrary Ruby method name.
- **GPUI/ScopeStyle** (REQ-SCOPE-7): Report owned geometry, resolved style and Ruby source locations in the correct element lifecycle phases.
- **GPUI/ScopeTips** (REQ-SCOPE-8): Keep UTF-8 hover ranges, link controls and delay with the originating view. Hints can be passive or hoverable; leaving removes the controls.
- **GPUI/ScopeAccess** (REQ-SCOPE-9): Typed requests include semantic children and the active descendant with bounded flattened nodes. The test bridge does not represent OS assistive delivery.
- **GPUI/ScopeRows** (REQ-SCOPE-10): Measure entire models in batches, observe more than 128 indices, preserve focus through row changes and keep the unmeasured path lazy.
- **GPUI/ScopeMedia** (REQ-SCOPE-11): Owned, stride-aware full-range NV12 supports a retained thread-local native lease in a block, including passive surfaces. macOS host windows use CoreVideo; the memory driver converts to an image. SVG supports named assets and live per-channel easing.
- **GPUI/ScopeText** (REQ-SCOPE-12): Combine family, run and highlight ranges and query positions and lines during layout. No borrowed native glyph pointer may be used after the callback.
- **GPUI/ScopeUniform** (REQ-SCOPE-13): Measure a uniform sample or set explicit dimensions, decorate with interactive layers and report the logical top on a flipped, partly scrolled list.
- **GPUI/ScopeCredits** (REQ-SCOPE-14): CREDITS.md links verified example, source and asset provenance and the license texts in both manifests. It does not convert authorship into copyright for the 16 flagged statements.
- **GPUI/ScopeInventory** (REQ-SCOPE-15): The 86 formerly scoped names now have a public operation, linked signature and runtime suite. Of 280 upstream names, 272 are Ruby, 7 managed and 1 hidden; the 34 additional crate names contribute 29, 4 and 1. These counts describe entry points, not one-to-one low-level Rust or OS parity.

## Boundaries and verification

The extension still targets gpui 0.3.0. The upstream element baseline is 3a887c8b1ecff68d0783a5383626f877ffda44fb. The example baseline is 6aa42c98805f7eddafad72376316d0c75cbb0975. No new runtime dependency, host prompt, or automatic network fetch. Use identity and opaque scoped tokens rather than serialized Ruby objects or raw native pointers. The animation and decoration content limits protect transient callbacks; they do not prohibit normal nested viewports. No live desktop or GPU performance claim.

The isolated driver demonstrated that visible output alone was not evidence of a subscribed provider, and a button label alone was not evidence that a link changed the selected palette. Regression checks now cover late image reports, actual state styling, retired callbacks, scroll-handle collisions and expired surface leases. Fifteen isolated bad-case probes fail on the controlled defect and recover when the original bytes are restored.

## Reproduction

    ruby -Ilib test/native_scope_test.rb --verbose
    ruby script/check.rb
    bin/gpui elements container_query::container_query
    bin/gpui example --inspect native/layers
    bin/gpui elements surface::surface
    bin/gpui example --inspect native/media

See docs/element-methods.md and docs/element-crate.md for the separate inventories and docs/elements.md for reproducible source audits. Installation, per-ABI packaging and official three-lens review are tracked separately from this behavior verification.
