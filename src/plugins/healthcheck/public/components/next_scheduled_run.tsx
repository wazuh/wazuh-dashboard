/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import React, { useState } from 'react';
import { EuiBadge, EuiToolTip } from '@elastic/eui';
import { FormattedMessage, FormattedRelative } from '@osd/i18n/react';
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
    <EuiToolTip position="bottom" content={formatDate(nextScheduledRunAt)}>
      {/* Focusable so the date is also shown to keyboard users */}
      <span tabIndex={0} data-test-subj="healthcheck-next-scheduled-run">
        <EuiBadge color="hollow" iconType="clock">
          {isPast ? (
            <FormattedMessage
              id="healthcheck.nextScheduledRun.running"
              defaultMessage="The scheduled run is in progress"
            />
          ) : (
            <FormattedMessage
              id="healthcheck.nextScheduledRun"
              defaultMessage="Next scheduled run {relativeTime}"
              values={{ relativeTime: <FormattedRelative value={nextScheduledRunAt} /> }}
            />
          )}
        </EuiBadge>
      </span>
    </EuiToolTip>
  );
};
