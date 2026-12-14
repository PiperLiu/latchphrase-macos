# Contributing to Latchphrase

## Open source and paid distribution

Latchphrase is released under the [MIT License](LICENSE). The maintainer, PiperLiu, plans to keep the source open and free to build. The official Mac App Store download launches free. It may be sold in the future, and the maintainer intends to keep the store proceeds as personal income.

By intentionally submitting a contribution for inclusion, you offer your own changes under the same MIT License. You keep your copyright. The license allows commercial use and redistribution by the maintainer and others, including sale of builds incorporating your work, subject to the required notices. Contributions are voluntary. They do not entitle you to royalties, compensation, ownership of the store listing or a share of revenue. Any different arrangement must be agreed separately in writing before contributing.

Only submit work you have the right to license. Identify third-party code, artwork and other material and preserve its notices. Vendored components retain their own [licenses](THIRD_PARTY_NOTICES.md).

## Before submitting

- Read [the project contract](AGENTS.md) and relevant [specifications](spec/README.md). Explain the user-visible change and its implications for privacy and offline use.
- Use synthetic examples. Never include real projects, credentials, clipboard history, signing profiles or personal logs in issues, screenshots, commits or test data.
- Update the matching specification, tests and both localization catalogs where needed. Run `make format` and `make validate` on macOS. Report what you actually tested.
- For sensitive findings, contact the maintainer privately through [English support](https://latchphrase.birdybank.top/en/support/) or [中文支持](https://latchphrase.birdybank.top/zh/support/) before opening a public issue.
