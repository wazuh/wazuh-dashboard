/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import { Duration } from 'moment';

// Registry symbol so the brand survives duplicated copies of this module.
export const TASK_RESULT: unique symbol = Symbol.for('healthcheck.taskResult');

export type TaskResult<T = any> = { readonly [TASK_RESULT]: true } & (
  | { status: 'ok'; data?: T }
  | { status: 'warning'; message: string; data?: T }
  | { status: 'error'; message: string; data?: T }
);

export interface TaskResultFactory {
  ok: <T = any>(data?: T) => TaskResult<T>;
  warning: <T = any>(message: string, data?: T) => TaskResult<T>;
  error: <T = any>(message: string, data?: T) => TaskResult<T>;
}

export const taskResult: TaskResultFactory = {
  ok: <T = any>(data?: T): TaskResult<T> => ({ [TASK_RESULT]: true, status: 'ok', data }),
  warning: <T = any>(message: string, data?: T): TaskResult<T> => ({
    [TASK_RESULT]: true,
    status: 'warning',
    message,
    data,
  }),
  error: <T = any>(message: string, data?: T): TaskResult<T> => ({
    [TASK_RESULT]: true,
    status: 'error',
    message,
    data,
  }),
};

export interface TaskInfo {
  name: string;
  status: 'not_started' | 'running' | 'finished';
  result: 'green' | 'yellow' | 'red' | 'gray';
  createdAt: string | null;
  startedAt: string | null;
  finishedAt: string | null;
  duration: number | null; // milliseconds
  data: any;
  error: string | null;
  enabled: boolean;
  critical: boolean;
}

export interface HealthCheckConfigDefinition {
  enabled: boolean;
  checks_enabled: string | string[];
  retries_delay: Duration;
  max_retries: number;
  interval: Duration;
  server_not_ready_troubleshooting_link: string;
}

export type HealthCheckConfig = Omit<HealthCheckConfigDefinition, 'retries_delay' | 'interval'> & {
  retries_delay: number;
  interval: number;
};

export interface HealthCheckStatus {
  status: 'green' | 'yellow' | 'red' | 'gray';
  checks: TaskInfo[];
  /** ISO date of the next scheduled run of the checks, null when there is no schedule. */
  nextScheduledRunAt?: string | null;
}

/** Schedule information returned by the health check routes next to the tasks. */
export interface HealthCheckRouteSchedule {
  nextScheduledRunAt?: string | null;
  /**
   * Milliseconds until the next scheduled run, null when there is no schedule. Unlike the date,
   * it does not depend on the clock of the client.
   */
  nextScheduledRunIn?: number | null;
}
