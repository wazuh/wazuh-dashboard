/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import { first } from 'rxjs/operators';
import { HealthcheckService } from './service';
import { HealthCheckConfig, TaskInfo } from 'src/core/common/healthcheck';
import { httpServiceMock } from '../http/http_service.mock';
import { notificationServiceMock } from '../notifications/notifications_service.mock';
import { chromeServiceMock } from '../chrome/chrome_service.mock';
import { uiSettingsServiceMock } from '../ui_settings/ui_settings_service.mock';

const initialChecks = [
  { name: 'task:1', result: 'green', status: 'finished' },
  { name: 'task:2', result: 'green', status: 'finished' },
];
const runChecks = [{ name: 'task:2', result: 'red', status: 'finished' }];
const mergedChecks = [
  { name: 'task:1', result: 'green', status: 'finished' },
  { name: 'task:2', result: 'red', status: 'finished' },
];

const check = (name: string, overrides: Partial<TaskInfo>): TaskInfo =>
  ({ name, status: 'finished', critical: false, ...overrides } as TaskInfo);

describe('HealthcheckService', () => {
  it('ensure mount is called on start', async () => {
    const service = new HealthcheckService();

    const core = {
      http: httpServiceMock.createStartContract(),
      notifications: notificationServiceMock.createStartContract(),
      chrome: chromeServiceMock.createStartContract(),
      uiSettings: uiSettingsServiceMock.createStartContract(),
      healthCheckConfig: {} as HealthCheckConfig,
    };

    service.start(core);
  });

  // Disabled because the run checks is not allowed
  it.skip('fetch-run', async () => {
    const service = new HealthcheckService();

    const core = {
      http: httpServiceMock.createStartContract(),
      notifications: notificationServiceMock.createStartContract(),
      chrome: chromeServiceMock.createStartContract(),
      uiSettings: uiSettingsServiceMock.createStartContract(),
      healthCheckConfig: {} as HealthCheckConfig,
    };

    const start = service.start(core);

    const responseFetch = await start.client.internal.fetch();
    expect(responseFetch.checks).toEqual(initialChecks);

    expect((await start.status$.pipe(first()).toPromise()).checks).toEqual(initialChecks);

    const responseRun = await start.client.internal.run();
    expect(responseRun.checks).toEqual(runChecks);

    expect((await start.status$.pipe(first()).toPromise()).checks).toEqual(mergedChecks);

    const responseFetch2 = await start.client.internal.fetch();
    expect(responseFetch2.checks).toEqual(initialChecks);
  });

  describe('fetch', () => {
    const startService = () => {
      const http = httpServiceMock.createStartContract();
      http.get.mockResolvedValue({ tasks: [] });
      const notifications = notificationServiceMock.createStartContract();
      const start = new HealthcheckService().start({
        http,
        notifications,
        chrome: chromeServiceMock.createStartContract(),
        uiSettings: uiSettingsServiceMock.createStartContract(),
        healthCheckConfig: {} as HealthCheckConfig,
      });
      return { http, notifications, start };
    };

    it('sends a regular request by default', async () => {
      const { http, start } = startService();

      await start.client.internal.fetch();

      expect(http.get).toHaveBeenCalledTimes(1);
      expect(http.get).toHaveBeenCalledWith('/api/healthcheck/internal', {
        query: undefined,
        asSystemRequest: undefined,
      });
    });

    it('shows an error toast when a user request fails, but not a system one', async () => {
      const { http, notifications, start } = startService();
      http.get.mockRejectedValue(new Error('down'));

      await expect(
        start.client.internal.fetch(undefined, { asSystemRequest: true })
      ).rejects.toThrow();
      expect(notifications.toasts.add).not.toHaveBeenCalled();

      await expect(start.client.internal.fetch()).rejects.toThrow();
      expect(notifications.toasts.add).toHaveBeenCalledTimes(1);
    });

    it('sends a system request when requested, so it is not user activity', async () => {
      const { http, start } = startService();

      await start.client.internal.fetch(undefined, { asSystemRequest: true });

      expect(http.get).toHaveBeenCalledWith('/api/healthcheck/internal', {
        query: undefined,
        asSystemRequest: true,
      });
    });

    it('builds the next scheduled run on the browser clock from the time left', async () => {
      const { http, start } = startService();
      // The server date is 1 hour ahead of the browser clock, the time left is 5 minutes
      http.get.mockResolvedValue({
        tasks: [],
        nextScheduledRunAt: new Date(Date.now() + 60 * 60 * 1000 + 5 * 60 * 1000).toISOString(),
        nextScheduledRunIn: 5 * 60 * 1000,
      });
      const before = Date.now();

      const { nextScheduledRunAt } = await start.client.internal.fetch();

      const diff = new Date(nextScheduledRunAt as string).getTime() - before;
      expect(diff).toBeGreaterThanOrEqual(5 * 60 * 1000);
      expect(diff).toBeLessThan(5 * 60 * 1000 + 1000);
    });

    it('falls back to the server date without the time left', async () => {
      const { http, start } = startService();
      const date = new Date(Date.now() + 1000).toISOString();
      http.get.mockResolvedValue({ tasks: [], nextScheduledRunAt: date });

      expect((await start.client.internal.fetch()).nextScheduledRunAt).toBe(date);
    });
  });

  it.each`
    scenario                                    | checks                                                                                           | status
    ${'there are no checks'}                    | ${[]}                                                                                            | ${'green'}
    ${'every check is green'}                   | ${[check('task:1', { result: 'green' }), check('task:2', { result: 'green' })]}                  | ${'green'}
    ${'a critical check is green'}              | ${[check('task:1', { result: 'green', critical: true })]}                                        | ${'green'}
    ${'a non critical check is red'}            | ${[check('task:1', { result: 'green' }), check('task:2', { result: 'red' })]}                    | ${'red'}
    ${'a critical check is red'}                | ${[check('task:1', { result: 'green' }), check('task:2', { result: 'red', critical: true })]}    | ${'red'}
    ${'a non critical check is yellow'}         | ${[check('task:1', { result: 'green' }), check('task:2', { result: 'yellow' })]}                 | ${'yellow'}
    ${'a critical check is yellow'}             | ${[check('task:1', { result: 'yellow', critical: true })]}                                       | ${'red'}
    ${'a red check and a yellow check coexist'} | ${[check('task:1', { result: 'yellow' }), check('task:2', { result: 'red' })]}                   | ${'red'}
    ${'a red check has not finished'}           | ${[check('task:1', { result: 'red', status: 'running' })]}                                       | ${'green'}
    ${'a critical check has not started'}       | ${[check('task:1', { result: 'gray', status: 'not_started', critical: true })]}                  | ${'green'}
    ${'an unfinished check hides a green one'}  | ${[check('task:1', { result: 'green' }), check('task:2', { result: 'red', status: 'running' })]} | ${'green'}
  `('computeOverallStatus returns $status when $scenario', async ({ checks, status }) => {
    const service = new HealthcheckService();

    expect(service.computeOverallStatus(checks)).toBe(status);
  });

  it('returns the description a plugin registered for a check', () => {
    const service = new HealthcheckService();
    const description = {
      title: 'Index patterns',
      description: 'Creates the index patterns.',
      remediation: 'Restart the dashboard.',
    };

    service.setup().describe('saved-objects:index-patterns', description);
    const start = service.start({
      http: httpServiceMock.createStartContract(),
      notifications: notificationServiceMock.createStartContract(),
      chrome: chromeServiceMock.createStartContract(),
      uiSettings: uiSettingsServiceMock.createStartContract(),
      healthCheckConfig: {} as HealthCheckConfig,
    });

    expect(start.getDescription('saved-objects:index-patterns')).toEqual(description);
    expect(start.getDescription('server-api:run-as')).toBeUndefined();
  });

  it('generateNextState computes the status and sorts the checks by name', async () => {
    const service = new HealthcheckService();
    const checks = [check('task:2', { result: 'red' }), check('task:1', { result: 'green' })];

    expect(service.generateNextState({ checks })).toEqual({
      status: 'red',
      checks: [check('task:1', { result: 'green' }), check('task:2', { result: 'red' })],
    });
  });

  it('generateNextState reports green when every check is green', async () => {
    const service = new HealthcheckService();
    const checks = [check('task:1', { result: 'green' }), check('task:2', { result: 'green' })];

    expect(service.generateNextState({ checks })).toEqual({ status: 'green', checks });
  });
});
