/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import React, { useEffect } from 'react';
import { i18n } from '@osd/i18n';
import { FormattedMessage, I18nProvider } from '@osd/i18n/react';
import {
  EuiFlexGroup,
  EuiFlexItem,
  EuiHorizontalRule,
  EuiButtonEmpty,
  EuiLink,
  EuiText,
} from '@elastic/eui';
import useObservable from 'react-use/lib/useObservable';
import { useMount } from 'react-use';
import { ButtonExportHealthCheck } from './export_checks';
import { getHealthCheck } from '../dashboards_services';
import { getCore } from '../dashboards_services';
import { ChecksTable } from './table/checks_table';
import { NextScheduledRun } from './next_scheduled_run';
import { formatDate } from './services/time';
import { TitleView } from './title_view';
import { WAZUH_MAJOR, WAZUH_MINOR } from '../constants';
import { HealthCheckErrorBoundary } from './common/error_boundary/error_boundary';

export const HealthCheckContent = () => {
  const core = getCore();

  useMount(() => {
    core.chrome.setBreadcrumbs([
      {
        text: i18n.translate('healthcheck.breadcrumbs.title', {
          defaultMessage: 'Health check',
        }),
      },
    ]);

    core.chrome.docTitle.change(
      i18n.translate('healthcheck.pageTitle', { defaultMessage: 'Health check' })
    );
  });

  const { status$, client, getConfig } = getHealthCheck();
  const {
    internal: { fetch },
  } = client;
  const { status, checks, nextScheduledRunAt } = useObservable(status$, status$.getValue());

  useEffect(() => {
    getConfig().then(() => {
      fetch().catch();
    });
  }, [fetch, getConfig]);

  // Read the status again right after a scheduled run, so the table shows its results
  useEffect(() => {
    if (!nextScheduledRunAt) {
      return;
    }
    const delay = Math.max(0, new Date(nextScheduledRunAt).getTime() - Date.now()) + 5000;
    const timer = setTimeout(() => {
      fetch(undefined, { asSystemRequest: true }).catch(() => {});
    }, delay);
    return () => clearTimeout(timer);
  }, [nextScheduledRunAt, fetch]);

  return (
    <div>
      <EuiFlexGroup
        gutterSize="xs"
        justifyContent="spaceBetween"
        alignItems="center"
        responsive={false}
      >
        <EuiFlexItem grow={false}>
          <TitleView status={status} checks={checks} />
        </EuiFlexItem>
        <EuiFlexItem grow={false}>
          <EuiFlexGroup gutterSize="xs" responsive={false} alignItems="center">
            <EuiFlexItem grow={false}>
              <ButtonExportHealthCheck data={{ status, checks }} />
            </EuiFlexItem>
            <EuiFlexItem grow={false}>
              <EuiButtonEmpty iconType="iInCircle">
                <EuiLink
                  href={`https://documentation.wazuh.com/${WAZUH_MAJOR}.${WAZUH_MINOR}/user-manual/wazuh-dashboard/troubleshooting.html`}
                  external
                  target="_blank"
                  style={{ fontWeight: 400 }}
                >
                  <FormattedMessage
                    id="healthcheck.check.details.troubleshooting.linkTroubleshooting"
                    defaultMessage="Troubleshooting"
                  />
                </EuiLink>
              </EuiButtonEmpty>
            </EuiFlexItem>
          </EuiFlexGroup>
        </EuiFlexItem>
      </EuiFlexGroup>
      <EuiFlexGroup
        gutterSize="m"
        justifyContent="spaceBetween"
        alignItems="flexStart"
        responsive={false}
      >
        <EuiFlexItem>
          <EuiText size="s" color="subdued">
            <p>
              <FormattedMessage
                id="healthcheck.intro"
                defaultMessage="These checks cover what the dashboard needs to work: its connection to the server API, the manager certificates, and the objects it creates in the indexer. They do not report the overall health of the manager or the indexer."
              />
            </p>
          </EuiText>
        </EuiFlexItem>
        <EuiFlexItem grow={false}>
          <NextScheduledRun
            nextScheduledRunAt={nextScheduledRunAt}
            formatDate={(date) => formatDate(core.uiSettings, date)}
          />
        </EuiFlexItem>
      </EuiFlexGroup>
      <EuiHorizontalRule margin="xs" />
      <ChecksTable checks={checks} />
    </div>
  );
};

export const HealthCheck = () => {
  return (
    <I18nProvider>
      <HealthCheckErrorBoundary>
        <HealthCheckContent />
      </HealthCheckErrorBoundary>
    </I18nProvider>
  );
};
