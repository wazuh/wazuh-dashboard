/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import React from 'react';
import { fireEvent, render, screen } from '@testing-library/react';
import { I18nProvider } from '@osd/i18n/react';
import { ScopedHistory } from 'opensearch-dashboards/public';
import { LandingIntro, LandingIntroProps } from './landing_intro';
import { ManagementApp } from '../../utils';

const DOCS_BASE = 'https://documentation.wazuh.com/5.0/';

const createApp = (id: string, title: string) =>
  new ManagementApp({
    id,
    title,
    basePath: `/opensearch-dashboards/${id}`,
    mount: jest.fn(),
  });

const createHistory = () =>
  (({
    createHref: jest.fn(({ pathname }: { pathname: string }) => `/app/management${pathname}`),
    push: jest.fn(),
  } as unknown) as ScopedHistory);

const renderIntro = (overrides: Partial<LandingIntroProps> = {}) => {
  const props: LandingIntroProps = {
    application: {
      getUrlForApp: jest.fn((appId: string) => `/app/${appId}`),
      navigateToApp: jest.fn(),
    },
    docLinks: ({
      links: { wazuh: { index: `${DOCS_BASE}index.html` } },
    } as unknown) as LandingIntroProps['docLinks'],
    history: createHistory(),
    apps: [
      createApp('indexPatterns', 'Index patterns'),
      createApp('dataSources', 'Data sources'),
      createApp('objects', 'Saved objects'),
      createApp('settings', 'Advanced settings'),
    ],
    ...overrides,
  };

  render(
    <I18nProvider>
      <LandingIntro {...props} />
    </I18nProvider>
  );

  return props;
};

describe('LandingIntro', () => {
  it('links the common tasks to the Dashboards app and the versioned documentation', () => {
    renderIntro();

    expect(screen.getByTestId('managementLandingTaskLinkBuildDashboard')).toHaveAttribute(
      'href',
      '/app/dashboards'
    );
    expect(screen.getByTestId('managementLandingTaskLinkCustomBranding')).toHaveAttribute(
      'href',
      `${DOCS_BASE}user-manual/wazuh-dashboard/custom-branding.html`
    );
    expect(screen.getByTestId('managementLandingTaskLinkCertificate')).toHaveAttribute(
      'href',
      `${DOCS_BASE}user-manual/wazuh-dashboard/configuring-third-party-certs/index.html`
    );
  });

  it('opens the documentation links in a new tab', () => {
    renderIntro();

    expect(screen.getByTestId('managementLandingTaskLinkCustomBranding')).toHaveAttribute(
      'target',
      '_blank'
    );
    expect(screen.getByTestId('managementLandingTaskLinkCertificate')).toHaveAttribute(
      'target',
      '_blank'
    );
  });

  it('navigates in-app when "Go to Dashboards" is clicked', () => {
    const { application } = renderIntro();

    fireEvent.click(screen.getByTestId('managementLandingTaskLinkBuildDashboard'));

    expect(application.navigateToApp).toHaveBeenCalledWith('dashboards');
  });

  it('describes each enabled tool in one line', () => {
    renderIntro();

    expect(screen.getByTestId('managementLandingToolLink-indexPatterns')).toHaveTextContent(
      'Index patterns'
    );
    expect(
      screen.getByText(
        'Tell the dashboard which indices to read and how to interpret their fields.'
      )
    ).toBeInTheDocument();
    expect(
      screen.getByText('Connect to other OpenSearch clusters and query their data.')
    ).toBeInTheDocument();
    expect(
      screen.getByText('Export, import and inspect saved dashboards, visualizations and searches.')
    ).toBeInTheDocument();
    expect(
      screen.getByText(
        'Change options that apply to the whole dashboard, such as date formats and theme.'
      )
    ).toBeInTheDocument();
  });

  it('lists only the apps it receives', () => {
    renderIntro({ apps: [createApp('indexPatterns', 'Index patterns')] });

    expect(screen.getByTestId('managementLandingToolLink-indexPatterns')).toBeInTheDocument();
    expect(screen.queryByTestId('managementLandingToolLink-dataSources')).not.toBeInTheDocument();
  });

  it('lists an app without a known description by its title only', () => {
    renderIntro({ apps: [createApp('customApp', 'Custom app')] });

    expect(screen.getByTestId('managementLandingToolLink-customApp')).toHaveTextContent(
      'Custom app'
    );
  });

  it('links each tool to its page in the management app', () => {
    const history = createHistory();
    renderIntro({ history, apps: [createApp('objects', 'Saved objects')] });

    expect(screen.getByTestId('managementLandingToolLink-objects')).toHaveAttribute(
      'href',
      '/app/management/opensearch-dashboards/objects'
    );
  });

  it('hides the tools list when the section has no enabled apps', () => {
    renderIntro({ apps: [] });

    expect(screen.queryByTestId('managementLandingTools')).not.toBeInTheDocument();
    expect(screen.getByTestId('managementLandingCommonTasks')).toBeInTheDocument();
  });
});
