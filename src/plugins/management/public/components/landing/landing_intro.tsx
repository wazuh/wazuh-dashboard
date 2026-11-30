/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import React from 'react';
import { FormattedMessage } from '@osd/i18n/react';
import { i18n } from '@osd/i18n';
import {
  EuiDescriptionList,
  EuiFlexGrid,
  EuiFlexItem,
  EuiLink,
  EuiPanel,
  EuiSpacer,
  EuiText,
  EuiTitle,
} from '@elastic/eui';
import { ApplicationStart, DocLinksStart, ScopedHistory } from 'opensearch-dashboards/public';
import { reactRouterNavigate } from '../../../../opensearch_dashboards_react/public';
import { ManagementApp } from '../../utils';

const DASHBOARDS_APP_ID = 'dashboards';
const CUSTOM_BRANDING_DOC_PATH = 'user-manual/wazuh-dashboard/custom-branding.html';
const CERTIFICATES_DOC_PATH =
  'user-manual/wazuh-dashboard/configuring-third-party-certs/index.html';

const TOOL_DESCRIPTIONS: Record<string, string> = {
  indexPatterns: i18n.translate('management.landing.tools.indexPatterns.description', {
    defaultMessage: 'Tell the dashboard which indices to read and how to interpret their fields.',
  }),
  dataSources: i18n.translate('management.landing.tools.dataSources.description', {
    defaultMessage: 'Connect to other OpenSearch clusters and query their data.',
  }),
  objects: i18n.translate('management.landing.tools.objects.description', {
    defaultMessage: 'Export, import and inspect saved dashboards, visualizations and searches.',
  }),
  settings: i18n.translate('management.landing.tools.settings.description', {
    defaultMessage:
      'Change options that apply to the whole dashboard, such as date formats and theme.',
  }),
};

export interface LandingIntroProps {
  application: Pick<ApplicationStart, 'getUrlForApp' | 'navigateToApp'>;
  docLinks: Pick<DocLinksStart, 'links'>;
  history: ScopedHistory;
  apps: ManagementApp[];
}

/**
 * Returns the base URL of the versioned documentation, derived from the documentation index link
 * provided by core so the version is resolved in one place.
 */
const getDocsBaseUrl = (docLinks: LandingIntroProps['docLinks']) =>
  docLinks.links.wazuh.index.replace(/index\.html$/, '');

interface CommonTask {
  id: string;
  title: React.ReactNode;
  description: React.ReactNode;
  link: React.ReactNode;
}

export const LandingIntro = ({ application, docLinks, history, apps }: LandingIntroProps) => {
  const docsBaseUrl = getDocsBaseUrl(docLinks);
  // Same shape as reactRouterNavigate: a real href (open in a new tab works) plus an in-app
  // navigation on a plain click.
  const dashboardsLinkProps = {
    href: application.getUrlForApp(DASHBOARDS_APP_ID),
    onClick: (event: React.MouseEvent) => {
      event.preventDefault();
      application.navigateToApp(DASHBOARDS_APP_ID);
    },
  };

  const commonTasks: CommonTask[] = [
    {
      id: 'buildDashboard',
      title: (
        <FormattedMessage
          id="management.landing.tasks.buildDashboard.title"
          defaultMessage="Build a dashboard"
        />
      ),
      description: (
        <FormattedMessage
          id="management.landing.tasks.buildDashboard.description"
          defaultMessage="Create dashboards and visualizations from your data in Explore > Dashboards."
        />
      ),
      link: (
        <EuiLink {...dashboardsLinkProps} data-test-subj="managementLandingTaskLinkBuildDashboard">
          <FormattedMessage
            id="management.landing.tasks.buildDashboard.link"
            defaultMessage="Go to Dashboards"
          />
        </EuiLink>
      ),
    },
    {
      id: 'customBranding',
      title: (
        <FormattedMessage
          id="management.landing.tasks.customBranding.title"
          defaultMessage="Change the logo and title"
        />
      ),
      description: (
        <FormattedMessage
          id="management.landing.tasks.customBranding.description"
          defaultMessage="Logos, the login page and the browser title are set in the opensearch_dashboards.yml file."
        />
      ),
      link: (
        <EuiLink
          href={`${docsBaseUrl}${CUSTOM_BRANDING_DOC_PATH}`}
          target="_blank"
          external
          data-test-subj="managementLandingTaskLinkCustomBranding"
        >
          <FormattedMessage
            id="management.landing.tasks.customBranding.link"
            defaultMessage="Read the custom branding guide"
          />
        </EuiLink>
      ),
    },
    {
      id: 'certificate',
      title: (
        <FormattedMessage
          id="management.landing.tasks.certificate.title"
          defaultMessage="Change the certificate"
        />
      ),
      description: (
        <FormattedMessage
          id="management.landing.tasks.certificate.description"
          defaultMessage="Replace the certificate that browsers see with one from a trusted certificate authority."
        />
      ),
      link: (
        <EuiLink
          href={`${docsBaseUrl}${CERTIFICATES_DOC_PATH}`}
          target="_blank"
          external
          data-test-subj="managementLandingTaskLinkCertificate"
        >
          <FormattedMessage
            id="management.landing.tasks.certificate.link"
            defaultMessage="Read the certificates guide"
          />
        </EuiLink>
      ),
    },
  ];

  const tools = apps.map((app) => ({
    title: (
      <EuiLink
        {...reactRouterNavigate(history, app.basePath)}
        data-test-subj={`managementLandingToolLink-${app.id}`}
      >
        {app.title}
      </EuiLink>
    ),
    description: TOOL_DESCRIPTIONS[app.id] ?? '',
  }));

  return (
    <div data-test-subj="managementLandingIntro">
      <EuiTitle size="xs">
        <h2>
          <FormattedMessage id="management.landing.tasks.title" defaultMessage="Common tasks" />
        </h2>
      </EuiTitle>
      <EuiSpacer size="s" />
      <EuiFlexGrid columns={3} gutterSize="m" data-test-subj="managementLandingCommonTasks">
        {commonTasks.map((task) => (
          <EuiFlexItem key={task.id} data-test-subj={`managementLandingTask-${task.id}`}>
            <EuiPanel paddingSize="m" hasShadow={false} hasBorder>
              <EuiTitle size="xxs">
                <h3>{task.title}</h3>
              </EuiTitle>
              <EuiSpacer size="xs" />
              <EuiText size="s" color="subdued">
                <p>{task.description}</p>
              </EuiText>
              <EuiSpacer size="s" />
              <EuiText size="s">{task.link}</EuiText>
            </EuiPanel>
          </EuiFlexItem>
        ))}
      </EuiFlexGrid>

      {tools.length > 0 && (
        <>
          <EuiSpacer size="l" />
          <EuiTitle size="xs">
            <h2>
              <FormattedMessage
                id="management.landing.tools.title"
                defaultMessage="Tools in this section"
              />
            </h2>
          </EuiTitle>
          <EuiSpacer size="s" />
          <EuiDescriptionList
            listItems={tools}
            textStyle="reverse"
            data-test-subj="managementLandingTools"
          />
        </>
      )}
    </div>
  );
};
