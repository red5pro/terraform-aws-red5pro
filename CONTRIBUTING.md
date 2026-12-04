# Contributing

## Branches and pull requests

- `master` is the default and release branch. It is protected: changes land
  only through a pull request with one approval and passing checks.
- Branch from `master`. Maintainers use `feature/<TICKET>`, e.g.
  `feature/DEV-1234`.
- Merge with a merge commit. Do not force-push `master`.
- Label emergency fixes `hotfix`. They still need a review and passing checks.

## Commit messages

- Subject: `<TICKET>: <Summary>` for maintainers, e.g.
  `DEV-1234: Add RabbitMQ cluster support`. External contributors write the
  summary only.
- Imperative mood, capitalized, no trailing period, about 72 characters.
- Add a body after a blank line when the change is not obvious: what changed
  and why, not how.
- The pull request title follows the same format.

## Checks

Every pull request to `master` runs these GitHub Actions jobs. All must pass.

| Job | What it runs |
| --- | --- |
| `ci-terraform` | `terraform fmt -check -recursive`, `terraform validate` for the root module and each `examples/*` |
| `ci-shellcheck` | `shellcheck -S warning` on all `*.sh` |
| `ci-yaml` | `yamllint` with `.yamllint.yml` |
| `ci-actionlint` | `actionlint` on the workflows |
| `sast-trivy` | `trivy config` with severity HIGH and CRITICAL |
| `sast-gitleaks` | `gitleaks` on the commits of the pull request |

Run them locally before you push:

```bash
terraform fmt -recursive
for d in . examples/*/; do (cd "$d" && terraform init -backend=false && terraform validate); done
docker run --rm -v "$PWD:/mnt" -w /mnt koalaman/shellcheck:v0.12.0 -S warning $(git ls-files '*.sh')
docker run --rm -v "$PWD:/repo" -w /repo aquasec/trivy:0.77.0 config --severity HIGH,CRITICAL .
docker run --rm -v "$PWD:/repo" -w /repo zricethezav/gitleaks:v8.30.1 git --log-opts="origin/master..HEAD" /repo
```

`terraform validate` in an example needs the Red5 Pro build zip named in its
`main.tf`; an empty file with that name is enough.

## Content rules

- Never commit secrets, `*.tfvars`, state files, private keys or real
  passwords. Examples use placeholders such as `example_password`.
- No internal links, customer names or environment details in code, docs,
  commit messages or pull request text.
- Update `README.md` and the matching `examples/*/README.md` when variables,
  outputs or example code change.
