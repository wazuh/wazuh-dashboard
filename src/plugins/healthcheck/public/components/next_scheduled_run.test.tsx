/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import React from 'react';
import { render } from '@testing-library/react';
import { I18nProvider } from '@osd/i18n/react';
import { NextScheduledRun } from './next_scheduled_run';

const renderComponent = (nextScheduledRunAt?: string | null) =>
  render(
    <I18nProvider>
      <NextScheduledRun
        nextScheduledRunAt={nextScheduledRunAt}
        formatDate={(date) => `at ${date}`}
      />
    </I18nProvider>
  );

describe('NextScheduledRun', () => {
  it('renders nothing without a next run', () => {
    expect(renderComponent(null).container).toBeEmptyDOMElement();
    expect(renderComponent(undefined).container).toBeEmptyDOMElement();
  });

  it('renders the relative time and the formatted date of the next run', () => {
    const next = new Date(Date.now() + 2 * 60 * 1000 + 5000).toISOString();
    const { getByTestId } = renderComponent(next);

    const element = getByTestId('healthcheck-next-scheduled-run');
    expect(element).toHaveTextContent('Next scheduled run');
    expect(element).toHaveTextContent(`in 2 minutes · at ${next}`);
  });

  it('says that the run is in progress when the next run date is past', () => {
    const past = new Date(Date.now() - 10 * 1000).toISOString();
    const { getByTestId } = renderComponent(past);

    expect(getByTestId('healthcheck-next-scheduled-run')).toHaveTextContent('in progress · at ');
  });
});
