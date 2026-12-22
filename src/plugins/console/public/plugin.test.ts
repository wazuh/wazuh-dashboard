/*
 * Copyright Wazuh
 * SPDX-License-Identifier: Apache-2.0
 */

import { coreMock } from '../../../core/public/mocks';
import { ConsoleUIPlugin } from './plugin';
import { AppSetupUIPluginDependencies } from './types';

describe('ConsoleUIPlugin', () => {
  const originalCreateObjectURL = URL.createObjectURL;

  afterEach(() => {
    URL.createObjectURL = originalCreateObjectURL;
  });

  it('leaves URL.createObjectURL to the other apps on setup', () => {
    const createObjectURL = jest.fn(() => 'blob:ace-worker');
    URL.createObjectURL = createObjectURL;

    new ConsoleUIPlugin().setup(coreMock.createSetup(), ({
      devTools: { register: jest.fn() },
    } as unknown) as AppSetupUIPluginDependencies);

    const workerSource = new Blob(['self.onmessage = () => {};'], {
      type: 'application/javascript',
    });
    expect(URL.createObjectURL).toBe(createObjectURL);
    expect(URL.createObjectURL(workerSource)).toBe('blob:ace-worker');
  });
});
