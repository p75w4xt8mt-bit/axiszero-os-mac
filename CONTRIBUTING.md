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

## Submit a change

Fork the project, create a branch from the latest `main` and open one focused pull request. Describe the problem, how to reproduce it and what you tested. For a larger feature, discuss the idea in a feature request first. Do not include signing material, private workspaces or paid pack content.

GitHub runs the Mac checks on a hosted runner. A first contribution may wait for permission to run. Automated review can send the proposed patch to OpenAI for analysis. Keep sensitive information out of every commit. When a check fails, open its details, update your branch and push the correction to the same request.

A maintainer decides which app changes to accept. A passing check or merge does not publish a new installer. Please keep discussions focused on the work and respectful of other contributors.
