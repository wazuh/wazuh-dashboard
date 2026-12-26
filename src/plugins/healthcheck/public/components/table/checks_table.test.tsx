/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import React from 'react';
import { fireEvent, render } from '@testing-library/react';
import { I18nProvider } from '@osd/i18n/react';
import { TaskInfo } from '../../../../../core/common/healthcheck';
import { ChecksTable } from './checks_table';

jest.mock('../../dashboards_services', () => ({
  getCore: () => ({ uiSettings: { get: () => undefined } }),
  getHealthCheck: () => ({
    getDescription: (name: string) => ({
      title: `Title of ${name}`,
      description: `Description of ${name}`,
      remediation: 'Remediation',
    }),
  }),
}));

jest.mock('../services/time', () => ({ formatDate: (_: unknown, date: string) => date }));

const createCheck = (name: string): TaskInfo => ({
  name,
  status: 'finished',
  result: 'green',
  createdAt: null,
  startedAt: null,
  finishedAt: null,
  duration: null,
  data: null,
  error: null,
  enabled: true,
  critical: false,
});

const checks = [createCheck('server-api:run-as'), createCheck('index-patterns')];

const renderTable = () =>
  render(
    <I18nProvider>
      <ChecksTable checks={checks} />
    </I18nProvider>
  );

const flyoutTitle = (_container?: HTMLElement) => document.querySelector('.euiFlyoutHeader h2');

describe('ChecksTable row click', () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  it('opens the flyout of the check when its row is clicked', () => {
    const { container, getByTestId } = renderTable();

    expect(flyoutTitle(container)).toBeNull();

    fireEvent.click(getByTestId('row-server-api:run-as'));

    expect(flyoutTitle(container)).toHaveTextContent('Title of server-api:run-as');
  });

  it('closes the flyout when the same row is clicked again and switches rows', () => {
    const { container, getByTestId } = renderTable();

    fireEvent.click(getByTestId('row-server-api:run-as'));
    fireEvent.click(getByTestId('row-index-patterns'));
    expect(flyoutTitle(container)).toHaveTextContent('Title of index-patterns');

    fireEvent.click(getByTestId('row-index-patterns'));
    expect(flyoutTitle(container)).toBeNull();
  });

  it('closes the open row after the checks are refetched as new objects', () => {
    const { container, getByTestId, rerender } = renderTable();

    fireEvent.click(getByTestId('row-index-patterns'));
    rerender(
      <I18nProvider>
        <ChecksTable checks={checks.map((check) => ({ ...check }))} />
      </I18nProvider>
    );
    fireEvent.click(getByTestId('row-index-patterns'));

    expect(flyoutTitle(container)).toBeNull();
  });

  it('opens the flyout with one click on the same row after closing it with the X button', () => {
    const { container, getByTestId } = renderTable();

    fireEvent.click(getByTestId('row-index-patterns'));
    fireEvent.click(getByTestId('euiFlyoutCloseButton'));
    expect(flyoutTitle(container)).toBeNull();

    fireEvent.click(getByTestId('row-index-patterns'));
    expect(flyoutTitle(container)).toHaveTextContent('Title of index-patterns');
  });

  it('does not reopen the flyout when a check that disappeared comes back', () => {
    const { container, getByTestId, rerender } = renderTable();
    const wrap = (items: TaskInfo[]) => (
      <I18nProvider>
        <ChecksTable checks={items} />
      </I18nProvider>
    );

    fireEvent.click(getByTestId('row-index-patterns'));
    rerender(wrap([checks[0]]));
    rerender(wrap(checks));

    expect(flyoutTitle(container)).toBeNull();
  });

  it('opens the flyout once when the inspect button is clicked', () => {
    const { container, getAllByLabelText } = renderTable();

    fireEvent.click(getAllByLabelText('Inspect')[0]);

    expect(flyoutTitle(container)).toHaveTextContent('Title of server-api:run-as');
  });

  it('does not open the flyout while text is selected', () => {
    jest.spyOn(window, 'getSelection').mockReturnValue({
      toString: () => 'copied text',
    } as Selection);
    const { container, getByTestId } = renderTable();

    fireEvent.click(getByTestId('row-server-api:run-as'));

    expect(flyoutTitle(container)).toBeNull();
  });
});
