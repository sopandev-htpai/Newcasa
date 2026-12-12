# Contributing to Newcasa

Thanks for your interest. Newcasa is a small project maintained in spare time,
so please be patient with reviews.

## Reporting bugs and requesting features

Open an [issue](https://github.com/sopandev-htpai/Newcasa/issues). For a bug,
include your macOS version, the Newcasa version (**Newcasa → About Newcasa**),
the steps that cause the bug and what you expected to happen.

## Making changes

1. Fork the repo and create a branch from `main`.
2. Run `python3 generate_project.py` and open `Newcasa.xcodeproj`.
3. Make your change. If you add, remove or rename Swift files, re-run the
   generator and commit the regenerated `project.pbxproj` along with them.
   Change build settings in `generate_project.py` or `Config/`, never in
   Xcode's project editor.
4. Check that the app builds and that your change works.
5. Open a pull request that describes what changed and why. Add screenshots for
   UI changes.

## Guidelines

- The app should stay simple and easy to use for non-technical photographers.
  Prefer clear, familiar UI to power-user features.
- Use only Apple frameworks. Discuss any third-party dependency in an issue
  first.
- Editing must stay non-destructive until the user saves.
- Follow the existing code style: SwiftUI views, `ObservableObject` view
  models, and services for I/O and image processing.

By contributing, you agree that your contributions are licensed under the
[MIT License](LICENSE).
