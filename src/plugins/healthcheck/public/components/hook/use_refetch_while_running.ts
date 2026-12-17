/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import { useEffect } from 'react';
import { TaskInfo } from '../../../../../core/common/healthcheck';
import { TASK } from '../../constants';

type Fetch = (tasknames?: string[], options?: { asSystemRequest?: boolean }) => Promise<unknown>;

/**
 * Fetch the checks every `intervalMs` while any of them is running, so a long run is
 * reflected in the table as it finishes. It stops when none is running or on unmount.
 */
export const useRefetchWhileRunning = (checks: TaskInfo[], fetch: Fetch, intervalMs = 3000) => {
  const running = checks.some(({ status }) => status === TASK.RUN_STATUS.RUNNING);

  useEffect(() => {
    if (!running) {
      return;
    }
    // System requests, so the polling does not count as user activity
    const timer = setInterval(() => {
      fetch(undefined, { asSystemRequest: true }).catch(() => {});
    }, intervalMs);
    return () => clearInterval(timer);
  }, [running, fetch, intervalMs]);
};
