/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import React, { useState } from 'react';
import { EuiText } from '@elastic/eui';
import { FormattedMessage } from '@osd/i18n/react';
import moment from 'moment';
import { useInterval } from 'react-use';

interface NextScheduledRunProps {
  /** ISO date of the next scheduled run. Nothing is rendered without it. */
  nextScheduledRunAt?: string | null;
  formatDate: (date: string) => string;
}

export const NextScheduledRun = ({ nextScheduledRunAt, formatDate }: NextScheduledRunProps) => {
  // Re-render every second so the relative time keeps up to date
  const [, setTick] = useState(0);
  useInterval(() => setTick((tick) => tick + 1), nextScheduledRunAt ? 1000 : null);

  if (!nextScheduledRunAt) {
    return null;
  }

  const isPast = moment(nextScheduledRunAt).isBefore(moment());

  return (
    <div
      data-test-subj="healthcheck-next-scheduled-run"
      style={{
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'flex-end',
        whiteSpace: 'nowrap',
        paddingRight: 12,
        marginRight: 4,
        borderRight: '1px solid #D3DAE6',
      }}
    >
      <EuiText size="xs" color="subdued">
        <FormattedMessage
          id="healthcheck.nextScheduledRun.label"
          defaultMessage="Next scheduled run"
        />
      </EuiText>
      <EuiText size="s">
        <strong>
          {isPast ? (
            <FormattedMessage
              id="healthcheck.nextScheduledRun.running"
              defaultMessage="in progress · {date}"
              values={{ date: formatDate(nextScheduledRunAt) }}
            />
          ) : (
            <FormattedMessage
              id="healthcheck.nextScheduledRun.value"
              defaultMessage="{relativeTime} · {date}"
              values={{
                relativeTime: moment(nextScheduledRunAt).fromNow(),
                date: formatDate(nextScheduledRunAt),
              }}
            />
          )}
        </strong>
      </EuiText>
    </div>
  );
};
