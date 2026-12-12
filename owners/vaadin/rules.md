# Owner rules: vaadin

The review of a vaadin repository reads these rules in its Load step. They extend
`references/review-rules.md` and the agent files.

## From agents/change-reviewer.md

- Public surface also includes a CSS custom property, a CSS part and a `.d.ts` entry. A CSS
  part or a CSS custom property is a styling hook.

## From agents/code-reviewer.md

- Comments: no comment longer than 1 line in a CSS file.

## From references/review-rules.md

- Tests tie-break: a path that another theme pins is pinned elsewhere, so the finding is B.
- A process step can be a `.d.ts` entry, a dev page, or a companion PR in vaadin/flow-components.
- Load of a vaadin/flow-components PR: the `@NpmPackage` annotation of the component names the
  pinned web-components version. Settle the web-components source at that tag, for example
  `git show v25.4.0-rc1:<path>`. A newer local checkout is not the pinned code.
- The configuration to check in a routed `(design)` question is the theme.
- A `(parity)` question names the wrapper API that the change must match, for example of Flow or React.

## From skills/pr-review/references/understand.md

- Team members: the members of the `vaadin` organization, and also `DiegoCardoso`,
  `alvarezguille` and `platosha`.
- The labels of each flag of the screening card:

| Flag | Labels |
| --- | --- |
| `behavior-altering` | `behavior altering change`, `breaking change` |
| `low-impact` | `Impact: Low` |
| `a11y` | `a11y`, `accessibility` |
| `untriaged` | none of `Severity: *`, `Impact: *`, `known issue`, `regression` |
| `feature-no-ac` | the issue body has no `acceptance criteria` heading |

- `SonarCloud Code Analysis` is an advisory check. Its red state is not an A.
