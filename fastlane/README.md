fastlane documentation
----

# Installation

Make sure you have the latest version of the Xcode command line tools installed:

```sh
xcode-select --install
```

For _fastlane_ installation instructions, see [Installing _fastlane_](https://docs.fastlane.tools/#installing-fastlane)

# Available Actions

## iOS

### ios produce_app

```sh
[bundle exec] fastlane ios produce_app
```

Register bundle ID and create app on App Store Connect

### ios set_note

```sh
[bundle exec] fastlane ios set_note
```

Update what's to test note on the latest build

### ios beta

```sh
[bundle exec] fastlane ios beta
```

Push a new beta build to TestFlight

### ios ship_upload

```sh
[bundle exec] fastlane ios ship_upload
```

Build + upload the CURRENT build (no auto-increment) to App Store Connect

### ios ship_stage

```sh
[bundle exec] fastlane ios ship_stage
```

Stage v1.1: upload screenshots + notes, select the build (NO submit)

### ios ship_submit

```sh
[bundle exec] fastlane ios ship_submit
```

Submit v1.1 for review with auto-release (build already selected)

----

This README.md is auto-generated and will be re-generated every time [_fastlane_](https://fastlane.tools) is run.

More information about _fastlane_ can be found on [fastlane.tools](https://fastlane.tools).

The documentation of _fastlane_ can be found on [docs.fastlane.tools](https://docs.fastlane.tools).
