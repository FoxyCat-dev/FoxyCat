# Development Process

FoxyCat is developed specification-first: a feature is implemented only after a specification that defines its behaviour has been reviewed and merged. Architecture decisions are recorded as ADRs.

## Language

- Specifications, ADRs, code, code comments, test names, commit messages, and PR titles/descriptions are written in English.
- Day-to-day discussion in issues and PR review comments may be in Japanese or English.
- Normative keywords `MUST`, `MUST NOT`, `SHOULD`, `SHOULD NOT`, and `MAY` follow RFC 2119 / RFC 8174.

## Specification workflow

1. **Issue** — describe the problem or feature briefly.
2. **Spec draft PR** — add or modify a spec under `specs/<area>/` using [`specs/TEMPLATE.md`](../specs/TEMPLATE.md), with `status: draft`. Spec PRs normally contain no production code; spike findings, if any, are summarized in the spec or an ADR.
3. **Review** — the author requests review and approves the PR. For solo maintenance, opening the PR, letting CI pass, and merging it after self-review counts as approval.
4. **Merge = accepted** — once a spec PR is merged with `status: accepted`, implementation may begin.
5. **Implementation** — one or more PRs in the relevant repository. Each PR references the requirement IDs it implements and adds tests tagged with those IDs (see [Traceability](#traceability)). Do not change normative behaviour defined by an accepted spec without a spec PR first. When all requirements are implemented and verified, a follow-up PR in `foxycat` sets the spec to `status: implemented`.
6. **Superseding** — changing or removing accepted requirements requires a spec PR that records `supersedes` / `superseded_by`. Released requirements are not silently rewritten.

### Spec statuses

| Status | Meaning |
| --- | --- |
| `draft` | Under discussion; implementation must not start |
| `accepted` | Approved; implementation may proceed |
| `implemented` | All requirements are implemented and verified |
| `superseded` | Replaced by another spec; see `superseded_by` |

A spec with open questions may only become `accepted` when every question is resolved or explicitly marked as deferred with a decision.

## Requirement IDs

- Functional requirements: `FR-<AREA>-NNN`
- Non-functional requirements: `NFR-<AREA>-NNN`
- Numbers are three digits, assigned in ascending order within each area, and never reused or renumbered.
- Each requirement is a single testable statement with a priority of `MUST`, `SHOULD`, or `MAY`.

| Area code | Scope |
| --- | --- |
| `SYS` | Product-wide scope, session flow, cross-component constraints |
| `CFG` | Configuration loading, schema, validation |
| `WM` | `foxycat-wm` (compositor and window management) |
| `SHELL` | `foxycat-shell` (panel, launcher, notifications, OSD, lock UI, settings) |
| `DM` | `foxycat-dm` (greeter and display-manager integration) |
| `COMMON` | `foxycat-common` shared crates |
| `PORTAL` | `foxycat-portal` |
| `TERM` | `foxycat-terminal` |
| `FILES` | `foxycat-files` |

## Traceability

- A test that verifies a requirement includes a doc comment with the requirement ID on the test function:

  ```rust
  /// REQ: FR-WM-001
  #[test]
  fn toplevel_receives_focus_when_mapped() {
      // ...
  }
  ```

- A test may reference multiple requirements with multiple `REQ:` lines.
- Tests that are not tied to a requirement do not need a `REQ:` tag.
- Each implementation PR lists the requirement IDs it implements and where they are verified.
- CI tooling (to be added) scans for `REQ:` tags and reports requirements that have no covering tests.

## Branches, PRs, and commits

- **Model:** GitHub Flow. Short-lived branches from `main`, PR, squash merge. No direct pushes to `main` once branch protection is enabled.
- **Branch names:** `spec/<area>-<spec-number>-<slug>`, `feat/<area>-<slug>`, `fix/<area>-<slug>`, `docs/<slug>`, `chore/<slug>`.
- **PR titles:** `spec(<area>): ...`, `feat(<area>): ...`, `fix(<area>): ...`, `docs: ...`, `chore: ...`. The squash-merge commit uses the PR title.
- **Commit messages** on branches should be concise, imperative, and in English.
- **CI:** GitHub Actions. Once workflows exist, every PR must pass required checks before merging. Builds run on hosted runners; real-seat, DRM, and low-end hardware checks run manually on reference hardware.

### Definition of Done

- An accepted spec exists and is linked from the PR.
- Requirements implemented by the PR are listed and covered by tests tagged with `REQ:`.
- All tests and CI checks pass.
- Relevant specs/docs are updated (including `status: implemented` when a spec is complete).
- No unrelated changes are mixed in.

## Repository conventions

- GitHub organization: `foxycat-dev`.
- Meta repository: `foxycat` (this repository). Every other repository is named `foxycat-<component>`.
- Specs, ADRs, cross-repository docs, packaging, and integration tests live in `foxycat`.
- New repositories require an ADR update or a new ADR (see [ADR-0008](adr/0008-repository-layout.md)).
- Repositories are created when work on them starts, not all upfront.
