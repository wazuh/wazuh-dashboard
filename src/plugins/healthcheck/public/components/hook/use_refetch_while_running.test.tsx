/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import { renderHook } from '@testing-library/react';
import { TaskInfo } from '../../../../../core/common/healthcheck';
import { useRefetchWhileRunning } from './use_refetch_while_running';

const check = (status: string) => ({ name: 'task', status } as TaskInfo);

// This Jest has no advanceTimersByTimeAsync: advance in steps and let promises settle in between
const advance = async (ms: number, step = 100) => {
  for (let elapsed = 0; elapsed < ms; elapsed += step) {
    jest.advanceTimersByTime(Math.min(step, ms - elapsed));
    for (let i = 0; i < 5; i++) {
      await Promise.resolve();
    }
  }
};

describe('useRefetchWhileRunning', () => {
  beforeEach(() => jest.useFakeTimers());
  afterEach(() => jest.useRealTimers());

  it('does not fetch while nothing is running', async () => {
    const fetch = jest.fn().mockResolvedValue({});
    renderHook(() => useRefetchWhileRunning([check('finished')], fetch, 1000));

    await advance(5000);

    expect(fetch).not.toHaveBeenCalled();
  });

  it('fetches every interval as a system request while a check is running', async () => {
    const fetch = jest.fn().mockResolvedValue({});
    renderHook(() => useRefetchWhileRunning([check('running')], fetch, 1000));

    await advance(3000);

    expect(fetch).toHaveBeenCalledTimes(3);
    expect(fetch).toHaveBeenCalledWith(undefined, { asSystemRequest: true });
  });

  it('keeps the timer when the checks change but one is still running', async () => {
    const fetch = jest.fn().mockResolvedValue({});
    const { rerender } = renderHook(({ checks }) => useRefetchWhileRunning(checks, fetch, 1000), {
      initialProps: { checks: [check('running')] },
    });

    await advance(900);
    rerender({ checks: [check('running')] });
    await advance(100);

    expect(fetch).toHaveBeenCalledTimes(1);
  });

  it('stops once no check is running', async () => {
    const fetch = jest.fn().mockResolvedValue({});
    const { rerender } = renderHook(({ checks }) => useRefetchWhileRunning(checks, fetch, 1000), {
      initialProps: { checks: [check('running')] },
    });
    await advance(1000);
    expect(fetch).toHaveBeenCalledTimes(1);

    rerender({ checks: [check('finished')] });
    await advance(5000);

    expect(fetch).toHaveBeenCalledTimes(1);
  });

  it('clears the timer on unmount and ignores a failed fetch', async () => {
    const fetch = jest.fn().mockRejectedValue(new Error('fail'));
    const { unmount } = renderHook(() => useRefetchWhileRunning([check('running')], fetch, 1000));
    await advance(1000);
    expect(fetch).toHaveBeenCalledTimes(1);

    unmount();
    await advance(5000);

    expect(fetch).toHaveBeenCalledTimes(1);
  });

  it('does not start a request while the previous one is still in flight', async () => {
    const fetch = jest.fn().mockReturnValue(new Promise(() => {}));
    renderHook(() => useRefetchWhileRunning([check('running')], fetch, 1000));

    await advance(5000);

    expect(fetch).toHaveBeenCalledTimes(1);
  });
});
