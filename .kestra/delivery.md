# Public issue delivery

Implement the selected public Nursery issue against the captured base commit. Its reproduction, acceptance criteria and compatibility requirements define the scope. Use CONTRIBUTING.md and preserve existing behavior outside that issue.

Verify the reproduction on the base, add a regression covering the public consumer boundary, then run the focused check and full ExUnit suite on the candidate. For documentation bugs, exercise the actual documented example. Report the observed failure, correction and verification in the handoff.

Use one issue per execution. Keep private security reports and their fixes on the private advisory workflow. A draft pull request is a maintainer review handoff.
