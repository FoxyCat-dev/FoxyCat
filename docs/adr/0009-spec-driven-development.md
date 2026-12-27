# ADR-0009: Specification-driven development

- Status: Accepted
- Date: 2026-12-27

## Context

FoxyCat spans multiple repositories and security-sensitive systems (compositor, display manager). The maintainer wants behaviour to be defined and approved in specifications before implementation, with traceability between requirements and tests. Development is currently solo with a PR-based workflow and may grow to more contributors.

## Decision

- Specifications live in the `foxycat` meta repository under `specs/<area>/`, written in English using `specs/TEMPLATE.md`.
- No implementation work starts before the relevant spec PR has been merged as `accepted`. Merging the spec PR is the approval record; for solo development, self-review and merge counts as approval.
- Requirements use stable IDs (`FR-<AREA>-NNN`, `NFR-<AREA>-NNN`) with RFC 2119 priorities and testable statements.
- Implementation PRs list the requirement IDs they implement. Tests verifying a requirement carry a `REQ: <ID>` doc comment so traceability can be checked automatically.
- Architectural decisions that constrain multiple components are recorded as ADRs in `docs/adr/`. Specs conform to accepted ADRs or trigger a new/superseding ADR.
- The detailed workflow is maintained in `docs/development-process.md`.

## Consequences

- Behaviour is reviewed before code is written; PR review can focus on implementation against an agreed spec.
- Extra overhead for small changes; trivial fixes and non-normative cleanup do not need a spec, but any change to normative behaviour does.
- Requirement-to-test traceability can be checked by CI once tooling exists.
- Accepted requirements are not silently changed; changes go through a spec PR and are recorded with `supersedes` metadata.
