/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import { BehaviorSubject } from 'rxjs';
import { get } from 'lodash';
import { HealthCheckRouteSchedule, TaskInfo } from 'src/core/common/healthcheck';
import { HealthCheckDescription, HealthCheckServiceStartDeps } from './types';
import { TASK } from './constants';

export function mergeArraysOfByProp<T>(arr1: T[], arr2: T[], prop: string) {
  const map = new Map(arr1.map((item: T) => [get(item, prop), { ...item }]));

  arr2.forEach((item: T) => map.set(get(item, prop), { ...item }));

  return [...map.values()];
}
export interface HealthCheckStatus {
  status: TaskInfo['result'];
  checks: TaskInfo[];
  nextScheduledRunAt?: string | null;
}
/**
 * Date of the next scheduled run on the clock of the browser. It is built from the time left
 * reported by the server, so a browser clock that differs from the server one does not matter.
 */
export function toLocalNextRun(response: HealthCheckRouteSchedule): string | null | undefined {
  return typeof response.nextScheduledRunIn === 'number'
    ? new Date(Date.now() + response.nextScheduledRunIn).toISOString()
    : response.nextScheduledRunAt;
}
export class HealthcheckService {
  status$: BehaviorSubject<HealthCheckStatus> = new BehaviorSubject({
    status: 'gray',
    checks: [],
  } as HealthCheckStatus);
  private readonly descriptions = new Map<string, HealthCheckDescription>();
  constructor() {}
  setup() {
    const deps = {
      status$: this.status$,
      describe: (name: string, description: HealthCheckDescription) => {
        this.descriptions.set(name, description);
      },
    };
    return deps;
  }
  start(core: HealthCheckServiceStartDeps) {
    const status$ = this.status$;
    const deps = {
      status$: this.status$,
      getDescription: (name: string) => this.descriptions.get(name),
      client: {
        internal: {
          fetch: async (taskNames?: string[], options?: { asSystemRequest?: boolean }) => {
            try {
              let query;

              if (taskNames && taskNames?.length > 0) {
                query = {
                  name: taskNames.join(','),
                };
              }

              // Requests sent on a timer, with no user input, are flagged as system requests so
              // they do not count as user activity (e.g. they do not renew the session).
              const response = await core.http.get('/api/healthcheck/internal', {
                query,
                asSystemRequest: options?.asSystemRequest,
              });
              const nextState = this.generateNextState({
                checks: response.tasks,
                nextScheduledRunAt: toLocalNextRun(response),
              });
              status$.next(nextState);
              return nextState;
            } catch (error) {
              // Polling failures are not reported: they would raise a toast on every tick
              if (!options?.asSystemRequest) {
                core.notifications.toasts.add({
                  color: 'danger',
                  title: 'Error fetching the health check.',
                  text: error.message,
                });
              }
              throw error;
            }
          },
          run: async (taskNames?: string[]) => {
            try {
              let query;

              if (taskNames && taskNames?.length > 0) {
                query = {
                  name: taskNames.join(','),
                };
              }

              const response = await core.http.post('/api/healthcheck/internal', { query });

              const nextState = this.generateNextState({
                checks: mergeArraysOfByProp(
                  status$.getValue()?.checks || [],
                  response.tasks,
                  'name'
                ),
                nextScheduledRunAt: toLocalNextRun(response),
              });

              // Update the observer with the merge of results
              status$.next(nextState);

              // Return the requested checks from the response
              return this.generateNextState({ checks: response.tasks });
            } catch (error) {
              core.notifications.toasts.add({
                color: 'danger',
                title: 'Error running the health check.',
                text: error.message,
              });
              throw error;
            }
          },
        },
      },
      getConfig: async () => {
        try {
          return await core.http.get('/api/healthcheck/config');
        } catch (error) {
          core.notifications.toasts.add({
            color: 'danger',
            title: 'Error getting the health check config.',
            text: error.message,
          });
          throw error;
        }
      },
    };

    return deps;
  }
  stop() {}

  computeOverallStatus(checks: HealthCheckStatus['checks']): HealthCheckStatus['status'] {
    const finishedChecks = checks.filter(({ status }) => status === TASK.RUN_STATUS.FINISHED);

    if (
      finishedChecks.some(
        ({ result, critical }) =>
          result === TASK.RUN_RESULT.RED || (critical && result !== TASK.RUN_RESULT.GREEN)
      )
    ) {
      return TASK.RUN_RESULT.RED;
    }

    if (finishedChecks.some(({ result }) => result !== TASK.RUN_RESULT.GREEN)) {
      return TASK.RUN_RESULT.YELLOW;
    }

    return TASK.RUN_RESULT.GREEN;
  }

  generateNextState({
    checks,
    nextScheduledRunAt,
  }: {
    checks: HealthCheckStatus['checks'];
    nextScheduledRunAt?: HealthCheckStatus['nextScheduledRunAt'];
  }): HealthCheckStatus {
    const status = this.computeOverallStatus(checks);
    return {
      status,
      checks: this.sortByProp(checks, 'name'),
      ...(nextScheduledRunAt !== undefined ? { nextScheduledRunAt } : {}),
    };
  }

  private sortByProp(arr: any[], prop: string, ascending = true) {
    return arr.slice().sort((a, b) => {
      if (get(a, prop) < get(b, prop)) return ascending ? -1 : 1;
      if (get(a, prop) > get(b, prop)) return ascending ? 1 : -1;
      return 0;
    });
  }
}
