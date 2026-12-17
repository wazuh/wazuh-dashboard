/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import { renderHook } from '@testing-library/react';
import { TaskInfo } from '../../../../../core/common/healthcheck';
import { useRefetchWhileRunning } from './use_refetch_while_running';

const check = (status: string) => ({ name: 'task', status } as TaskInfo);

describe('useRefetchWhileRunning', () => {
  beforeEach(() => jest.useFakeTimers());
  afterEach(() => jest.useRealTimers());

  it('does not fetch while nothing is running', () => {
    const fetch = jest.fn().mockResolvedValue({});
    renderHook(() => useRefetchWhileRunning([check('finished')], fetch, 1000));

    jest.advanceTimersByTime(5000);

    expect(fetch).not.toHaveBeenCalled();
  });

  it('fetches every interval as a system request while a check is running', () => {
    const fetch = jest.fn().mockResolvedValue({});
    renderHook(() => useRefetchWhileRunning([check('running')], fetch, 1000));

    jest.advanceTimersByTime(3000);

    expect(fetch).toHaveBeenCalledTimes(3);
    expect(fetch).toHaveBeenCalledWith(undefined, { asSystemRequest: true });
  });

  it('keeps the timer when the checks change but one is still running', () => {
    const fetch = jest.fn().mockResolvedValue({});
    const { rerender } = renderHook(({ checks }) => useRefetchWhileRunning(checks, fetch, 1000), {
      initialProps: { checks: [check('running')] },
    });

    jest.advanceTimersByTime(900);
    rerender({ checks: [check('running')] });
    jest.advanceTimersByTime(100);

    expect(fetch).toHaveBeenCalledTimes(1);
  });

  it('stops once no check is running', () => {
    const fetch = jest.fn().mockResolvedValue({});
    const { rerender } = renderHook(({ checks }) => useRefetchWhileRunning(checks, fetch, 1000), {
      initialProps: { checks: [check('running')] },
    });
    jest.advanceTimersByTime(1000);
    expect(fetch).toHaveBeenCalledTimes(1);

    rerender({ checks: [check('finished')] });
    jest.advanceTimersByTime(5000);

    expect(fetch).toHaveBeenCalledTimes(1);
  });

  it('clears the timer on unmount and ignores a failed fetch', () => {
    const fetch = jest.fn().mockRejectedValue(new Error('fail'));
    const { unmount } = renderHook(() => useRefetchWhileRunning([check('running')], fetch, 1000));
    jest.advanceTimersByTime(1000);
    expect(fetch).toHaveBeenCalledTimes(1);

    unmount();
    jest.advanceTimersByTime(5000);

    expect(fetch).toHaveBeenCalledTimes(1);
  });
});
