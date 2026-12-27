# ADR-0008: Repository layout and naming

- Status: Accepted
- Date: 2026-12-27

## Context

The project needs to decide how many repositories to maintain and how to name them. The maintainer wants to keep the repository count predictable and reasonable, and is creating a GitHub organization for the project.

## Decision

- GitHub organization: `foxycat-dev`.
- First-party repositories are named `foxycat` (meta repository) and `foxycat-<component>`.
- The meta repository `foxycat` holds specs, ADRs, cross-component docs, packaging, integration tests, and release tooling.
- Core repositories:
  - `foxycat` (meta)
  - `foxycat-wm`
  - `foxycat-shell`
  - `foxycat-dm`
  - `foxycat-common`
  - `foxycat-portal`
- App repositories: `foxycat-terminal`, `foxycat-files`.
- Shell components stay together in `foxycat-shell`; they are not split into one repository per widget/daemon. Settings UI starts in `foxycat-shell` and may split into `foxycat-settings` later.
- Each future app gets its own `foxycat-<app>` repository. Theme assets, website, and org profile repositories are added only when needed.
- Repositories are created when work on them starts. Not all repositories need to exist on day one.
- Adding a new repository requires updating this ADR or adding a new ADR.

## Consequences

- Planned repository count: 6 core + 2 app repositories = 8 now; roughly 10-12 including later theme, website, settings split, and extra apps.
- Cross-repository changes are coordinated via specs and requirement IDs in `foxycat`.
- Shared code is consumed from `foxycat-common` (crates), so independent repositories remain practical.
- Splitting the shell into many repositories is explicitly avoided to keep the count manageable.
