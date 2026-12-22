/*
 * Copyright OpenSearch Contributors
 * SPDX-License-Identifier: Apache-2.0
 */

import { join, resolve } from 'path';
import { tmpdir } from 'os';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'fs';
import { CopySource, copyYarnLock } from './copy_source_task';
import { Build, Config } from '../lib';
import { ToolingLog } from '@osd/dev-utils';

const repoRoot = resolve(`${__dirname}/__fixtures__/opensearch-dashboards-dev`);
const disposableRoot = join(repoRoot, 'build');
const buildRoot = join(repoRoot, 'build/opensearch-dashboards-dev');

describe('copy source task', () => {
  beforeEach(() => {
    mkdirSync(buildRoot, { recursive: true });
  });

  afterEach(() => {
    rmSync(disposableRoot, { force: true, recursive: true });
  });

  it('transform relative paths while copying yarn.lock', async () => {
    await copyYarnLock(repoRoot, buildRoot);
    expect(readFileSync(join(buildRoot, 'yarn.lock'), 'utf8')).toMatchSnapshot();
  });
});

describe('CopySource', () => {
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
