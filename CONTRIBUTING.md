# Contributing to Research Workbench

Thank you for helping improve the project.

## Development setup

1. Use an Apple Silicon Mac with macOS 14 or newer.
2. Install Xcode or compatible Command Line Tools.
3. Run `swift test --arch arm64` before submitting a change.
4. Run `./build-app.sh` for changes that affect bundling, localization, permissions, or the app icon.

## Pull requests

- Keep changes focused and explain the user-visible outcome.
- Preserve local-first behavior and never log secrets, OAuth tokens, email bodies, or credentials.
- Add or update tests for parsing and data-model changes.
- Provide both English and Simplified Chinese strings for new user-facing copy.
- Avoid destructive Git operations and unexpected repository mutations.
- Include a screenshot for meaningful UI changes.

## Architecture notes

- `AppModel.swift` owns persisted workspace state and refresh orchestration.
- `Services.swift` contains local Keychain, infrastructure, Git, Calendar, and Codex integrations.
- `ExternalServices.swift` contains conference and Outlook integrations.
- SwiftUI screens are split by feature under `Sources/ResearchWorkbench/`.
- Localization resources live in `Sources/ResearchWorkbench/Resources/`.

By contributing, you agree that your contribution is licensed under the MIT License.
