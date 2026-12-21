# Change Log

All notable changes to the Wazuh app project will be documented in this file.

## Wazuh dashboard v4.10.7 - OpenSearch Dashboards 2.19.7 - Revision 00

### Added

- Support for Wazuh 4.10.7

## Wazuh dashboard v4.10.6 - OpenSearch Dashboards 2.19.7 - Revision 02

### Added

- Support for Wazuh 4.10.6

### Changed

- Bumped Node.js to 22.23.4 [#1757](https://github.com/wazuh/wazuh-dashboard/issues/1757)

### Fixed

- Fixed the Indexer management menu group, which was called Management [#1843](https://github.com/wazuh/wazuh-dashboard/issues/1843)

## Wazuh dashboard v4.10.5 - OpenSearch Dashboards 2.19.6 - Revision 01

### Added

- Support for Wazuh 4.10.5

## Wazuh dashboard v4.10.4 - OpenSearch Dashboards 2.19.5 - Revision 01

### Added

- Support for Wazuh 4.10.4

## Wazuh dashboard v4.10.3 - OpenSearch Dashboards 2.16.0 - Revision 01

### Added

- Support for Wazuh 4.10.3

### Changed

- Added `noreplace` directive to `/etc/default/wazuh-dashboard` for RPM packages to prevent overwriting user-modified configurations during package upgrades. [#668](https://github.com/wazuh/wazuh-dashboard/pull/668)

## Wazuh dashboard v4.10.2 - OpenSearch Dashboards 2.16.0 - Revision 01

### Added

- Support for Wazuh 4.10.2

## Wazuh dashboard v4.10.1 - OpenSearch Dashboards 2.16.0 - Revision 01

### Added

- Support for Wazuh 4.10.1

### Fixed

- Fix red mask style for chromium browsers [#481](https://github.com/wazuh/wazuh-dashboard/pull/481)

## Wazuh dashboard v4.10.0 - OpenSearch Dashboards 2.16.0 - Revision 08

### Changed

- Reduced the size of the loading logo [#373](https://github.com/wazuh/wazuh-dashboard/pull/373)

### Fixed

- Apply the NodeJS options defined at node.options file to the node exec command [#471](https://github.com/wazuh/wazuh-dashboard/pull/471)

### Removed

- Removed the setting home:useNewHomePage from the advanced settings because the views are not finished [#282](https://github.com/wazuh/wazuh-dashboard/pull/282)

## Wazuh dashboard v4.9.2 - OpenSearch Dashboards 2.13.0 - Revision 01

### Added

- Support for Wazuh 4.9.2

## Wazuh dashboard v4.9.1 - OpenSearch Dashboards 2.13.0 - Revision 04

### Added

- Support for Wazuh 4.9.1

### Changed

- Changed link to sample data in the dashboards section and references to Opensearch Dashboards [#311](https://github.com/wazuh/wazuh-dashboard/pull/311)

### Fixed

- Fixed bug that caused the terminal to freeze on deb upgrades [#301](https://github.com/wazuh/wazuh-dashboard/pull/301)
- Fixed the name of the "Index management" category to "Indexer management" [#330](https://github.com/wazuh/wazuh-dashboard/pull/330)

## Wazuh dashboard v4.9.0 - OpenSearch Dashboards 2.13.0 - Revision 07

### Added

- Support for Wazuh 4.9.0

### Changed

- Changed default theme [#174](https://github.com/wazuh/wazuh-dashboard/pull/174)
- Changed default logos and main menu app categories [141](https://github.com/wazuh/wazuh-dashboard/pull/141)
- Changed default value of useExpandedHeader to false [#247](https://github.com/wazuh/wazuh-dashboard/pull/247)
- Changed build number to match the Wazuh standard [#284](https://github.com/wazuh/wazuh-dashboard/pull/284)
