/*
 * Copyright OpenSearch Contributors
 * SPDX-License-Identifier: Apache-2.0
 */

// Wazuh: covers the `src/.i18nrc.json` entry Wazuh adds to `CopySource`. Kept apart from the
// upstream `copy_source_task.test.ts` so that file stays unchanged.

import { join, resolve } from 'path';
import { tmpdir } from 'os';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'fs';
import { ToolingLog } from '@osd/dev-utils';
import { CopySource } from './copy_source_task';
import { Build, Config } from '../lib';

describe('CopySource (Wazuh)', () => {
  let tmpRoot: string;
  let sourceRoot: string;
  let targetRoot: string;

  const writeSourceFile = (path: string, content = '{}') => {
    const fullPath = join(sourceRoot, path);
    mkdirSync(resolve(fullPath, '..'), { recursive: true });
    writeFileSync(fullPath, content);
  };

  beforeEach(() => {
    tmpRoot = mkdtempSync(join(tmpdir(), 'copy-source-'));
    sourceRoot = join(tmpRoot, 'repo');
    targetRoot = join(tmpRoot, 'build');
    mkdirSync(targetRoot, { recursive: true });

    // The task fails when a file it names one by one is missing.
    writeSourceFile('yarn.lock', '');
    writeSourceFile('config/opensearch_dashboards.yml', '');
    writeSourceFile('config/node.options', '');
    writeSourceFile('opensearch_dashboards.d.ts', '');
    writeSourceFile('src/.i18nrc.json', '{"translations":["translations/zh-CN.json"]}');
    writeSourceFile('src/translations/zh-CN.json');
    writeSourceFile('src/plugins/foo/.eslintrc.js', '');
  });

  afterEach(() => {
    rmSync(tmpRoot, { force: true, recursive: true });
  });

  const runCopySource = () =>
    CopySource.run(
      ({
        resolveFromRepo: (...paths: string[]) => join(sourceRoot, ...paths),
      } as unknown) as Config,
      new ToolingLog(),
      ({ resolvePath: (...paths: string[]) => join(targetRoot, ...paths) } as unknown) as Build
    );

  it('copies the platform translations manifest with its catalogs', async () => {
    await runCopySource();

    expect(readFileSync(join(targetRoot, 'src/.i18nrc.json'), 'utf8')).toBe(
      '{"translations":["translations/zh-CN.json"]}'
    );
    expect(existsSync(join(targetRoot, 'src/translations/zh-CN.json'))).toBe(true);
  });

  it('fails when the platform translations manifest is missing', async () => {
    rmSync(join(sourceRoot, 'src/.i18nrc.json'));

    await expect(runCopySource()).rejects.toThrow('src/.i18nrc.json');
  });

  it('still skips other dotfiles', async () => {
    await runCopySource();

    expect(existsSync(join(targetRoot, 'src/plugins/foo/.eslintrc.js'))).toBe(false);
  });
});
