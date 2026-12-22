# Change Log

All notable changes to the Wazuh app project will be documented in this file.

## Wazuh dashboard v4.14.13 - OpenSearch Dashboards 2.19.7 - Revision 00

### Added

- Support for Wazuh 4.14.13

### Changed

- Set the `Secure` attribute on the session cookie in the default `opensearch_dashboards.yml`, as the installation assistant does [#1861](https://github.com/wazuh/wazuh-dashboard/issues/1861)

### Fixed

- Restore supported saved objects even when the import contains an unsupported Advanced Settings object [#1689](https://github.com/wazuh/wazuh-dashboard/issues/1689)
- Fixed an upgrade overwriting a modified `node.options` (RPM) or leaving out the Node.js options the dashboard needs (DEB) [#1747](https://github.com/wazuh/wazuh-dashboard/issues/1747)

## Wazuh dashboard v4.14.12 - OpenSearch Dashboards 2.19.7 - Revision 02

### Added

- Support for Wazuh 4.14.12

### Fixed

- Fixed the file modes of the DEB and RPM packages, which changed with each build [#1789](https://github.com/wazuh/wazuh-dashboard/issues/1789)
- Removed the Lucene syntax warning from the DQL search bar, which was shown by mistake for valid queries with hyphens in unquoted values [#9558](https://github.com/wazuh/wazuh-dashboard-plugins/issues/9558)

## Wazuh dashboard v4.14.11 - OpenSearch Dashboards 2.19.7 - Revision 02

### Added

- Support for Wazuh 4.14.11

## Wazuh dashboard v4.14.10 - OpenSearch Dashboards 2.19.6 - Revision 02

### Added

- Support for Wazuh 4.14.10

## Wazuh dashboard v4.14.9 - OpenSearch Dashboards 2.19.6 - Revision 02

### Added

- Support for Wazuh 4.14.9

## Wazuh dashboard v4.14.8 - OpenSearch Dashboards 2.19.6 - Revision 02

### Added

- Support for Wazuh 4.14.8

## Wazuh dashboard v4.14.7 - OpenSearch Dashboards 2.19.5 - Revision 01

### Added

- Support for Wazuh 4.14.7

## Wazuh dashboard v4.14.6 - OpenSearch Dashboards 2.19.5 - Revision 02

### Added

- Support for Wazuh 4.14.6

## Wazuh dashboard v4.14.5 - OpenSearch Dashboards 2.19.5 - Revision 01

### Added

- Support for Wazuh 4.14.5

### Changed

- Disabled home:useNewHomePage setting [#1132](https://github.com/wazuh/wazuh-dashboard/pull/1132)

## Wazuh dashboard v4.14.4 - OpenSearch Dashboards 2.19.4 - Revision 02

### Added

- Support for Wazuh 4.14.4

## Wazuh dashboard v4.14.3 - OpenSearch Dashboards 2.19.4 - Revision 03

### Added

- Support for Wazuh 4.14.3

## Wazuh dashboard v4.14.2 - OpenSearch Dashboards 2.19.4 - Revision 04

### Added

- Support for Wazuh 4.14.2

## Wazuh dashboard v4.14.1 - OpenSearch Dashboards 2.19.3 - Revision 02

### Added

- Support for Wazuh 4.14.1

## Wazuh dashboard v4.14.0 - OpenSearch Dashboards 2.19.3 - Revision 03

### Added

- Support for Wazuh 4.14.0
- Added Anomaly Detection plugins to default installation [#843](https://github.com/wazuh/wazuh-dashboard/pull/843) [#905](https://github.com/wazuh/wazuh-dashboard/pull/905) [#909](https://github.com/wazuh/wazuh-dashboard/pull/909) [#913](https://github.com/wazuh/wazuh-dashboard/pull/913)
- Added directive to the dashboard service to automatically restart it on crash [#919](https://github.com/wazuh/wazuh-dashboard/pull/919)

## Wazuh dashboard v4.13.1 - OpenSearch Dashboards 2.19.2 - Revision 01

### Added

- Support for Wazuh 4.13.1

## Wazuh dashboard v4.13.0 - OpenSearch Dashboards 2.19.2 - Revision 08

### Added

- Support for Wazuh 4.13.0

### Fixed

- Fixed a problem that caused configuration files to be duplicated [#790](https://github.com/wazuh/wazuh-dashboard/issues/790)
- Fixed a problem with the service file that was marked world-inaccessible [#740](https://github.com/wazuh/wazuh-dashboard/pull/740)

### Changed

- Reduced default session and cookie expiration to 15 minutes for the Wazuh security plugin [#749](https://github.com/wazuh/wazuh-dashboard/issues/749) [#321](https://github.com/wazuh/wazuh-security-dashboards-plugin/pull/321)

## Wazuh dashboard v4.12.0 - OpenSearch Dashboards 2.19.1 - Revision 03

### Added

- Support for Wazuh 4.12.0

### Fixed

- Fixed a style issue with the empty button texts are cut off in v7 theme of OpenSearch Dashboards 2.19.0 upgrade [#423](https://github.com/wazuh/wazuh-dashboard/issues/423)
- Fixed horizontal scrolling in the v7 theme of the Discover plugin to improve accessibility when many columns exceed the viewport width, ensuring easier navigation [#7330](https://github.com/wazuh/wazuh-dashboard-plugins/issues/7330)
- Fixed tooltip text for no cached mapping field, because the change of the Management application to Dashboard management [#614](https://github.com/wazuh/wazuh-dashboard/pull/614)
- Fixed the menu items that appeared expanded [#611](https://github.com/wazuh/wazuh-dashboard/pull/611)

## Wazuh dashboard v4.11.2 - OpenSearch Dashboards 2.16.0 - Revision 02

### Added

- Support for Wazuh 4.11.2

### Fixed

- Fixed that `/etc/default/wazuh-dashboard` file was overwritten during an upgrade in RPM-based operating systems [#590](https://github.com/wazuh/wazuh-dashboard/pull/590)

## Wazuh dashboard v4.11.1 - OpenSearch Dashboards 2.16.0 - Revision 02

### Added

- Support for Wazuh 4.11.1

## Wazuh dashboard v4.11.0 - OpenSearch Dashboards 2.16.0 - Revision 03

### Added

- Support for Wazuh 4.11.0

### Fixed

- Fix redirection on IDP initiated SAML configurations [#171](https://github.com/wazuh/wazuh-security-dashboards-plugin/pull/171)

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
