# Contributing

This repository shares the source for packaged releases. You can [build a local copy](docs/development.md), inspect the code and make a fork under the [license](LICENSE). Review [artwork permissions](docs/assets.md) before distributing a fork. The project does not promise ongoing support or pull request reviews.

## Send beta feedback

Email **feedbackdukeonai@agentmail.to** with the subject **AxisZero beta feedback | 0.4 (5)**. A short example helps.

- What did you try?
- What did you expect and what happened instead?
- Which macOS version and Apple chip did you use?
- Can you reproduce it with fictional data?

Use text only. Skip attachments, personal details and account information. AgentMail receives your message and AI summarizes feedback for human review. For vulnerabilities, use [private security reporting](SECURITY.md).

## Check a local change

Run `make check app`. For changes to data formats, add a small check in [Tests](Tests) and verify an older workspace still opens or fails safely. Use synthetic records. Keep private files and credentials out of Git.
