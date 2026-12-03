# sp-automation Changelog

> [!NOTE]
> All notable changes to this project will be documented in this file; the format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/) and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

<!--
### Added - For new features.
### Changed - For changes in existing functionality.
### Deprecated - For soon-to-be removed features.
### Removed - For now removed features.
### Fixed - For any bug fixes.
### Security - In case of vulnerabilities.
-->

## TBD

### Added

- **Automated app registration output generation**: New scripts automatically detect changed YAML files and generate markdown documentation for newly created or updated app registrations
  - `scripts/detect-changed-apps.sh`: Pre-Terraform script to detect changed YAML files and generate processing manifest
  - `scripts/generate-output-markdown.sh`: Post-Terraform script to query state and generate markdown output files
  - Output files stored in `output/<business_unit>/<app_name>.md` with client ID, object ID, and usage examples
  - Sample output format documented in `output/README.md`
  - Comprehensive documentation in `scripts/README.md`
